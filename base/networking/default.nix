{config, pkgs, lib, hostName, ... }:
with builtins;
with lib;
let
    wifiIfs = config.networking.wireless.interfaces;
    # see nixos wpa_supplicant.nix module
    wpaSupplicantServices =
      if wifiIfs == [] then [ "wpa_supplicant.service" ]
      else map (i: "wpa_supplicant-${i}.service") wifiIfs;
in
{
  # Enable non-free firmware
  hardware.enableRedistributableFirmware = true;

  # Disable leaked/guessed eMudhra certs; should be able to remove after updating to 26.05 or newer
  # This corresponds to the upstream fix in NixOS 26.05 (https://github.com/NixOS/nixpkgs/pull/576401)
  # https://github.com/NixOS/nixpkgs/issues/576485
  security.pki.caCertificateBlacklist = [
    # CVE-2026-111943
    "Comodo AAA Services root"
    # https://hg-edge.mozilla.org/projects/nss/rev/26d38a0c3fb81e7fb2acedbaf4c42dd21dce0517
    "emSign ECC Root CA - G3"
    # https://hg-edge.mozilla.org/projects/nss/rev/8159223c48ceeb1273a1915bca95a517294ab0e0
    "emSign Root CA - C1"
    "emSign ECC Root CA - C3"
  ];

  # Tools for basic network troubleshooting
  # We purposefully omit more powerful tools such as tcpdump and nmap, which
  # sysadmins may not want to be present in their networks.
  environment.systemPackages = with pkgs; [
    ethtool # for inspecting Ethernet interface status
    bind.dnsutils # dig and nslookup for DNS
    traceroute # for connectivity
  ];

  systemd.targets.network.wantedBy = [ "multi-user.target" ];

  # Set up networking with ConnMan
  # We need to work around various issues in the interplay of connman and
  # wpa_supplicant for this to work.
  services.connman = {
    enable = true;
    enableVPN = false;
    networkInterfaceBlacklist = [ "vmnet" "vboxnet" "virbr" "ifb" "ve" "zt" ];
    extraConfig = ''
      [General]
      AllowHostnameUpdates=false
      AllowDomainnameUpdates=false

      # Allow simultaneous connection to ethernet and wifi
      SingleConnectedTechnology=false

      # Always use WiFi and Ethernet in parallel
      AlwaysConnectedTechnologies=ethernet,wifi
      DefaultAutoConnectTechnologies=ethernet,wifi
      # Use Ethernet without active user prompt (plugging cable is the prompt)
      DefaultFavoriteTechnologies=ethernet

      # Online check is disabled as one-shot mode seems unhelpful for us and
      # only causes needless chattiness.
      EnableOnlineCheck=false
    '';
  };

  # connman runs a local caching DNS proxy and manages /etc/resolv.conf
  networking.resolvconf.enable = false;

  # Disable WiFi card power-saving for robustness, assuming stationary use
  # 1. udev rule for driver-agnostic configuration of any wireless interface (wl*)
  services.udev.extraRules = ''
    ACTION=="add", KERNEL=="wl*", SUBSYSTEM=="net", RUN+="${pkgs.iw}/bin/iw dev $name set power_save off"
  '';
  # 2. Supported devices use recent Intel WiFi cards, explicitly set 'active' scheme
  boot.extraModprobeConfig = ''
    options iwlwifi power_save=0
    # 1-active, 2-balanced, 3-low power, default: 2 (int)
    options iwlmvm power_scheme=1
  '';

  networking = {
    hostName = hostName;

    wireless = {
      enable = true;

      # Stabilize WIFI connection scanning by keeping any scanned WIFI for at
      # least 1 minute. This intends to fix “Service not found” error when
      # connecting to a network by id.
      extraConfig = ''
        # BSS expiration age in seconds. A BSS will be removed from the local cache
        # if it is not in use and has not been seen for this time. Default is 180.
        bss_expiration_age=60

        # BSS expiration after number of scans. A BSS will be removed from the local
        # cache if it is not seen in this number of scans.
        # Default is 2.
        bss_expiration_scan_count=1000
      '';
    };
  };
  # Issue 1: Make sure connman starts after wpa_supplicant
  systemd.services."connman".after = wpaSupplicantServices;

  # connman provides /etc/resolv.conf (via its built-in DNS proxy).
  # Use the standard nss-lookup.target synchronization point so services
  # that depend on name resolution can order themselves with After=.
  systemd.services."connman".wants = [ "nss-lookup.target" ];
  systemd.services."connman".before = [ "nss-lookup.target" ];

  # avahi-daemon needs /etc/resolv.conf to be available before it starts
  systemd.services."avahi-daemon".after = [ "nss-lookup.target" ];
  # Issue 2: Restart wpa_supplicant (and thereby connman) after rfkill unblock of wlan
  #          This addresses the problem of wpa_supplicant with connman not seeing any
  #          networks if wlan was initially soft blocked. (https://web.archive.org/web/20191211094135/https://01.org/jira/browse/CM-670)
  services.udev.packages = [ pkgs.rfkill_udev ];
  environment.etc."rfkill.hook".source = pkgs.writeShellScript "rfkill.hook" ''
    # States: 1 - normal, 0 - soft-blocked, 2 - hardware-blocked
    if [ "$RFKILL_STATE" == 1 ]; then
      # Wait an instant. Immediate restart gets wpa_supplicant stuck in the same way.
      sleep 5

      ${config.systemd.package}/bin/systemctl try-restart \
        ${toString wpaSupplicantServices}
    fi
  '';

  # Make connman folder persistent
  playos.storage.persistentFolders."/var/lib/connman" = {
    mode = "0700";
    user = "root";
    group = "root";
  };
}
