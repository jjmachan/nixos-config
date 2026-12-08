# Seerr (formerly Jellyseerr) — the request/discovery UI in front of
# Jellyfin + Sonarr/Radarr. 26.05 renamed services.jellyseerr to services.seerr.
#
# Runs as the module's DynamicUser (no media-file access needed — it only talks
# to service APIs). configDir is left at the default, which stays at the old
# /var/lib/jellyseerr/config because system.stateVersion is below 26.05.
{ config, pkgs, lib, ... }:

{
  services.seerr.enable = true; # port 5055, tailnet-only via firewall + serve

  # Listen on loopback only. Everything reaches Seerr through a proxy on this
  # box (tailscale serve, cloudflared), and `tailscale serve --https=5055`
  # makes tailscaled itself listen on <tailnet ip>:5055. With Seerr on every
  # address the two fight over the port: whenever tailscaled starts first
  # (any switch that restarts both, such as a release upgrade), Seerr exits
  # with EADDRINUSE and restarts until systemd gives up on it.
  systemd.services.seerr.environment.HOST = "127.0.0.1";
}
