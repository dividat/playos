# Boot splash (Plymouth) and Xorg startup background configuration.
{ lib, pkgs, ... }:
let
  # Shared 16:9 logo dimensions for Plymouth and Xorg background
  logoSize = "384x216";

  playosPlymouthTheme = pkgs.runCommand "playos-plymouth-theme" {
    nativeBuildInputs = [ pkgs.imagemagick ];
  } ''
    themeDir="$out/share/plymouth/themes/playos"
    mkdir -p "$themeDir"

    cp ${pkgs.plymouth}/share/plymouth/themes/spinner/{bullet,capslock,entry,keyboard,keymap-render,lock}.png "$themeDir/"

    magick ${../docs/logo-spinner-white.gif} -coalesce -resize ${logoSize} -scene 1 "$themeDir/throbber-%04d.png"

    cat > "$themeDir/playos.plymouth" <<EOF
    [Plymouth Theme]
    Name=PlayOS
    Description=PlayOS white background splash with animated logo
    ModuleName=two-step

    [two-step]
    ImageDir=$themeDir
    HorizontalAlignment=.5
    VerticalAlignment=.5
    Transition=none
    TransitionDuration=0.0
    BackgroundStartColor=0xffffff
    BackgroundEndColor=0xffffff

    [boot-up]
    UseEndAnimation=false

    [shutdown]
    UseEndAnimation=false

    [reboot]
    UseEndAnimation=false
    EOF
  '';

  playosXorgBackground = pkgs.runCommand "playos-xorg-background.png" {
    nativeBuildInputs = [ pkgs.imagemagick ];
  } ''
    magick ${../docs/logo-big.png} -resize ${logoSize} -background white -gravity center -extent 1920x1080 "$out"
  '';
in
{
  # Suppress NixOS stage-1 messages before Plymouth starts
  boot.initrd.verbose = false;

  boot.plymouth = {
    enable = true;
    theme = "playos";
    themePackages = [ playosPlymouthTheme ];
  };

  # TODO: these params currently only affect the live ISO!
  # Reduce kernel log verbosity in console before Plymouth starts
  boot.consoleLogLevel = lib.mkDefault 3;
  boot.kernelParams = [
    # supress most kernel boot messages
    "quiet"
    # only log udev errors
    "udev.log_level=3"
    "rd.udev.log_level=3"
    # only show units fails
    "systemd.show_status=auto"
    # hide VT cursor
    "vt.global_cursor_default=0"
  ];

  # Let LightDM hand off from Plymouth directly
  # (same as gdm.nix in nixos, avoids console flash)
  systemd.services.display-manager = {
    after = [ "plymouth-start.service" ];
    conflicts = [ "plymouth-quit.service" ];
  };
  systemd.services.plymouth-quit.wantedBy = lib.mkForce [ ];

  # Preserve the Plymouth framebuffer when Xorg starts instead of clearing to black.
  services.xserver.displayManager.xserverArgs = [ "-background" "none" ];

  # Show white background as early as possible when Xorg comes up
  services.xserver.displayManager.setupCommands = ''
    ${pkgs.xorg.xsetroot}/bin/xsetroot -solid white
  '';

  # Show logo once the session starts and setupCommands have been run
  # (needs to run after xrandr!)
  services.xserver.displayManager.sessionCommands = ''
    ${pkgs.feh}/bin/feh --no-fehbg --bg-max --image-bg white ${playosXorgBackground}
  '';
}
