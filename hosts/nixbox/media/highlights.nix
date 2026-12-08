# KOReader highlights pipeline — self-hosted Readwise-alike.
#
# Flow:
#   Kobo (KOReader + jjmachan/syncthing.koplugin fork)
#     --(Syncthing "kobo-shelf", receive-only here)--> /srv/media/books/kobo-shelf
#       --(highlights-ingest: parse .sdr/metadata.*.lua sidecars)--> SQLite
#         --(render)--> one Markdown page per book in `outputDir`, inside
#           the vault copy that Obsidian Sync carries to the phone and Mac
#
# Design notes:
#   * kobo-shelf is receive-only: the server never writes back to the device.
#   * The ingest script (highlights-ingest.py) is stdlib-only Python with a
#     vendored Lua-literal parser — nothing on the device is executed, and the
#     service needs plain python3, no package set.
#   * Books removed from the device keep their notes: ingest only ever updates
#     books whose sidecar is present; markdown files are never deleted.
#   * `outputDir` sits inside `vaultDir`, this box's copy of the Obsidian
#     vault. The copy holds only the Highlights folder; why is in
#     docs/adr/0002. Obsidian's own headless client keeps it in sync.
#
# Manual setup (once, after deploy):
#   1. Kobo: install the jjmachan/syncthing.koplugin fork (+ syncthing ARM
#      binary) into KOReader; share the books folder (send-only) as "kobo-shelf".
#   2. Server Syncthing GUI (tailnet, :8384): accept the Kobo device + folder,
#      pointing it at /srv/media/books/kobo-shelf.
{ config, pkgs, lib, ... }:

let
  # --- Sleep sync (docs/adr/0001, CONTEXT.md) -------------------------------
  # Books go down:    Library --> flat folder of links --(send-only here)--> the Shelf
  # Highlights go up: Kobo --(receive-only here)--> highlightsDir --> ingest
  # The Kobo can never change the Library, and this box never writes
  # highlights back to the Kobo.
  libraryDir = "/srv/media/books/calibre-library"; # created by books.nix
  # What the Kobo actually receives: one folder, one hard link per book.
  # Calibre keeps every book in Author/Title (id)/, which on the Kobo shows as
  # 238 author folders with no covers. KOReader's library view (the Swiss Grid
  # in ~/workspace/personal/kobo-reader) wants the books side by side.
  # A hard link is a second name for the same file: no extra disk space, and
  # it must sit on the same filesystem as the Library.
  flatDir = "/srv/media/books/kobo-library";
  highlightsDir = "/srv/media/books/kobo-highlights"; # KOReader's hashdocsettings
  logDir = "/srv/media/books/kobo-log"; # one line per sync, written on the Kobo

  # The older share: the Kobo's whole Books folder, sidecars next to the books.
  # Kept until the hand-copied books on the Kobo are retired.
  shelfDir = "/srv/media/books/kobo-shelf";

  # --- The Export (docs/adr/0002, CONTEXT.md) --------------------------------
  # This box's copy of the Obsidian vault. Private to jjmachan (0700): besides
  # Highlights it receives the loose notes at the top of the vault, which the
  # client cannot leave out.
  obsidianDir = "/srv/obsidian";
  vaultDir = "${obsidianDir}/vault";
  outputDir = "${vaultDir}/Highlights/Books";
  # Made by hand once the first sync has been checked. Until it exists the
  # sync service does not start: a client that syncs both ways must not run
  # before its list of left-out folders has been set and seen to work.
  syncReady = "${obsidianDir}/sync-ready";
  # Own state dir: books.nix's .state is root-owned, and sqlite needs to create
  # the db plus journal/WAL files as the service user.
  stateDir = "/srv/media/books/.state/highlights";
  dbPath = "${stateDir}/highlights.db";
in
{
  systemd.tmpfiles.rules = [
    "d ${shelfDir}  2775 jjmachan media - -"
    "d ${obsidianDir} 0700 jjmachan users - -"
    "d ${vaultDir}    0700 jjmachan users - -"
    "d ${stateDir}  0775 jjmachan media - -"
    "d ${highlightsDir} 2775 jjmachan media - -"
    "d ${logDir}        2775 jjmachan media - -"
    "d ${flatDir}       2775 jjmachan media - -"
    # Syncthing's marker for the folder. Without it Syncthing stops the folder
    # ("folder marker missing") rather than treat an empty or unmounted
    # directory as "every book was deleted".
    "d ${flatDir}/.stfolder 2775 jjmachan media - -"
  ];

  # Keep flatDir in step with the Library: a link for every book, none for
  # books that are gone. Runs as the owner of the Library's files (only the
  # owner may hard-link a file).
  systemd.services.kobo-library-links = {
    description = "Flat folder of hard links to the Library's books, for the Kobo";
    serviceConfig = {
      Type = "oneshot";
      User = "jjmachan";
      Group = "media";
      UMask = "0002";
    };
    path = [ pkgs.coreutils pkgs.findutils pkgs.gnused ];
    script = ''
      set -eu
      shopt -s nullglob
      LIB=${libraryDir}
      OUT=${flatDir}

      mapfile -d "" sources < <(find "$LIB" -mindepth 3 -maxdepth 3 -type f -name '*.epub' -print0 | sort -z)
      # An empty list means the Library is missing or unreadable, not that
      # every book was deleted. Removing the links would wipe the Kobo's Shelf.
      if [ "''${#sources[@]}" -eq 0 ]; then
        echo "no books found under $LIB, leaving $OUT alone" >&2
        exit 1
      fi

      # Two books can share a file name; those get their Calibre id appended.
      declare -A uses want
      for src in "''${sources[@]}"; do
        name=$(basename "$src")
        uses["$name"]=$(( ''${uses["$name"]:-0} + 1 ))
      done

      linked=0
      for src in "''${sources[@]}"; do
        name=$(basename "$src")
        if [ "''${uses["$name"]}" -gt 1 ]; then
          id=$(basename "$(dirname "$src")" | sed -n 's/.*(\([0-9]*\))$/\1/p')
          name="''${name%.epub} ($id).epub"
        fi
        want["$name"]=1
        # -ef: both names point at the same file. False for a missing link and
        # for a book whose file Calibre has replaced.
        if ! [ "$OUT/$name" -ef "$src" ]; then
          ln -f -- "$src" "$OUT/$name"
          linked=$((linked + 1))
        fi
      done

      removed=0
      for f in "$OUT"/*.epub; do
        if [ -z "''${want["$(basename "$f")"]:-}" ]; then
          rm -f -- "$f"
          removed=$((removed + 1))
        fi
      done
      echo "books: ''${#sources[@]}, links made: $linked, links removed: $removed"
    '';
  };

  # Run when Calibre's database changes (an import or an edit), and on a timer
  # as a backstop.
  systemd.paths.kobo-library-links = {
    wantedBy = [ "multi-user.target" ];
    pathConfig = {
      PathChanged = [ "${libraryDir}/metadata.db" "${libraryDir}/metadata.db-wal" ];
      Unit = "kobo-library-links.service";
    };
  };
  systemd.timers.kobo-library-links = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "3m";
      OnUnitActiveSec = "10m";
      Unit = "kobo-library-links.service";
    };
  };

  # Server side of the device sync. The kobo device and its share MUST be
  # declared here: override* = false only stops the module from deleting
  # runtime-added entries — declared folders are still re-applied on every
  # rebuild, so a folder without a `devices` list gets its share wiped (this
  # silently broke phone book-sync once; see the pixel note in books.nix).
  # The Kobo's identity (cert/key/config) was pre-generated and lives on the
  # device at .adds/koreader/settings/syncthing/.
  services.syncthing.settings.devices.kobo.id =
    "LBTPZPY-FFD2HHP-37MK4JI-R5VZATZ-BKDNP2K-T375LHF-EJRSG7T-JNNW7AO";
  services.syncthing.settings.folders."kobo-shelf" = {
    path = shelfDir;
    label = "Kobo Shelf";
    type = "receiveonly";
    devices = [ "kobo" ];
  };

  # Sleep sync folders. The folder IDs (the attribute names) must match the
  # ones the Kobo's plugin uses, in sleepsync_config.lua.
  services.syncthing.settings.folders."kobo-library" = {
    path = flatDir;
    label = "Kobo Library";
    type = "sendonly"; # Syncthing never changes or removes a book here
    devices = [ "kobo" ];
  };
  services.syncthing.settings.folders."kobo-highlights" = {
    path = highlightsDir;
    label = "Kobo Highlights";
    type = "receiveonly";
    devices = [ "kobo" ];
  };
  services.syncthing.settings.folders."kobo-log" = {
    path = logDir;
    label = "Kobo Sync Log";
    type = "receiveonly";
    devices = [ "kobo" ];
  };

  systemd.services.highlights-ingest = {
    description = "Parse KOReader .sdr sidecars into SQLite + Markdown notes";
    serviceConfig = {
      Type = "oneshot";
      User = "jjmachan";
      Group = "media";
      UMask = "0002";
    };
    script = ''
      ${pkgs.python3}/bin/python3 ${./highlights-ingest.py} \
        --shelf ${shelfDir} \
        --shelf ${highlightsDir} \
        --db ${dbPath} \
        --out ${lib.escapeShellArg outputDir}
    '';
  };

  # Obsidian Sync for the vault copy, with Obsidian's own headless client
  # (`ob`). It watches vaultDir and sends each page the ingest writes; it also
  # brings down whatever changes elsewhere in the folders this box holds.
  #
  # Set up by hand, once (the login and the vault's encryption password are
  # typed by jjmachan and stored under ~/.config/obsidian-headless):
  #   ob login
  #   ob sync-setup --vault <name> --path ${vaultDir} --device-name nixbox
  #   ob sync-config --path ${vaultDir} --excluded-folders <every other top folder>
  #   touch ${syncReady}
  environment.systemPackages = [ pkgs.obsidian-headless ];

  systemd.services.obsidian-sync = {
    description = "Obsidian Sync for the vault copy that holds Highlights";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    unitConfig.ConditionPathExists = syncReady;
    serviceConfig = {
      User = "jjmachan";
      ExecStart = "${pkgs.obsidian-headless}/bin/ob sync --path ${vaultDir} --continuous";
      Restart = "on-failure";
      RestartSec = "30s";
    };
  };

  # The Kobo can't join the tailnet, so unlike the phone (which syncs over
  # tailscale0, see books.nix) it needs Syncthing reachable on the LAN. The box
  # sits behind home NAT with only the Cloudflare tunnel exposed publicly, so
  # opening these on all interfaces is effectively LAN-only. 21027/UDP is local
  # discovery — how the Kobo finds the server without global discovery servers.
  networking.firewall.allowedTCPPorts = [ 22000 ];
  networking.firewall.allowedUDPPorts = [ 22000 21027 ];

  # A Sleep sync lands whenever the Kobo is put to sleep, and the reader opens
  # Obsidian soon after. A run that finds nothing new costs a directory scan,
  # so run often.
  systemd.timers.highlights-ingest = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2m";
      OnUnitActiveSec = "2m";
      Unit = "highlights-ingest.service";
    };
  };
}
