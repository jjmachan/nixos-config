# The reading system on this box: books come in from the phone and are
# imported into the Library, go down to the Kobo, and highlights come up and
# become pages in the Obsidian vault.
#
# The module, the program that builds the pages, the glossary and the decision
# records all live in github:jjmachan/reading (start at its nixbox/module.nix).
# This file only says what is particular to this machine. A change over there
# reaches this box in two steps: push it, then `just update reading` and
# switch here.
{ inputs, ... }:

{
  imports = [ inputs.reading.nixosModules.default ];

  services.reading = {
    enable = true;
    user = "jjmachan";
    group = "media";
    booksDir = "/srv/media/books";
    # The Kobo's identity (cert/key/config) was pre-generated and lives on the
    # device at .adds/koreader/settings/syncthing/.
    kobo.deviceId = "LBTPZPY-FFD2HHP-37MK4JI-R5VZATZ-BKDNP2K-T375LHF-EJRSG7T-JNNW7AO";
    # The Kobo can't join the tailnet, so unlike the phone (which syncs over
    # tailscale0, see syncthing.nix) it needs Syncthing reachable on the LAN. The
    # box sits behind home NAT with only the Cloudflare tunnel exposed
    # publicly, so opening these on all interfaces is effectively LAN-only.
    openFirewall = true;

    # The books side: Calibre-Web (in a container), the bridge that feeds it
    # from the Archive, the covers job, and the phone's share.
    library = {
      enable = true;
      # jjmachan and media as numbers: the container writes files as these.
      uid = 1001;
      gid = 986;
      # The Hardcover API token for cover and metadata lookups. Kept out of
      # git: made by hand on the box, readable by root only.
      environmentFile = "/var/lib/cwa/hardcover.env";
      phone = {
        name = "pixel";
        deviceId = "NSWPCVH-KSFNVXH-LYL6SAY-ZEMESUG-YEQQZUD-D255PMI-5HOZ644-BFZOOQN";
      };
    };
  };

  # Calibre-Web runs under docker, which this box already uses. It answers on
  # 127.0.0.1:8083 only; tunnel.nix publishes it at books.jjmachan.in.
  virtualisation.oci-containers.backend = "docker";
}
