# Syncthing on this box.
#
# What is shared comes from the reading system (github:jjmachan/reading, set
# up in reading.nix): the phone drops book files into the Archive, and the
# Kobo receives books and sends highlights. This file is only the service
# itself: who it runs as, where its settings live, and how its web page is
# reached.
{ config, pkgs, lib, ... }:

{
  # Runs as jjmachan:media so files land group-writable for the rest of the
  # books pipeline. Pair a new device through the web page on first use.
  services.syncthing = {
    enable = true;
    user = "jjmachan";
    group = "media";
    dataDir = "/srv/media/books";
    configDir = "/srv/media/books/.syncthing";
    # GUI defaults to 127.0.0.1 only; bind all interfaces so it's reachable over the
    # tailnet (the firewall below still restricts 8384 to tailscale0).
    guiAddress = "0.0.0.0:8384";
    overrideDevices = false; # don't clobber GUI-added devices on rebuild
    overrideFolders = false; # don't clobber GUI-added folders on rebuild
  };
  systemd.services.syncthing.serviceConfig.UMask = "0002";

  # Syncthing GUI (8384) + sync/discovery reachable only over the tailnet. Global
  # discovery + relays (outbound) still let the phone sync when off-tailnet.
  networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ 8384 22000 ];
  networking.firewall.interfaces."tailscale0".allowedUDPPorts = [ 22000 21027 ];
}
