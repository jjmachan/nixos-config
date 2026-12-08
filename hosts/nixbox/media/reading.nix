# The reading system on this box: books go down to the Kobo, highlights come
# up and become pages in the Obsidian vault.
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
    # The Library (calibre-library) is made inside this folder by books.nix.
    booksDir = "/srv/media/books";
    # The Kobo's identity (cert/key/config) was pre-generated and lives on the
    # device at .adds/koreader/settings/syncthing/.
    kobo.deviceId = "LBTPZPY-FFD2HHP-37MK4JI-R5VZATZ-BKDNP2K-T375LHF-EJRSG7T-JNNW7AO";
    # The Kobo can't join the tailnet, so unlike the phone (which syncs over
    # tailscale0, see books.nix) it needs Syncthing reachable on the LAN. The
    # box sits behind home NAT with only the Cloudflare tunnel exposed
    # publicly, so opening these on all interfaces is effectively LAN-only.
    openFirewall = true;
  };
}
