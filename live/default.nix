# Build PlayOS live image (ISO and netboot)
{ pkgs, lib, playosModule, application, squashfsCompressionOpts }:
let
  nixos = pkgs.importFromNixos "";
  configuration = import ./configuration.nix { inherit lib playosModule; };
in
{
  isoImage = (nixos {
    configuration = { ... }: {
      imports = [
        configuration

        (pkgs.importFromNixos "modules/installer/cd-dvd/iso-image.nix")
      ];

      config = {
        # ISO image customization
        image.baseName = lib.mkForce "${application.safeProductName}-live-${application.version}";
        isoImage = {
          makeEfiBootable = true;
          makeUsbBootable = true;
          appendToMenuLabel = " Live System";
        } // lib.optionalAttrs (squashfsCompressionOpts != null) {
          squashfsCompression = squashfsCompressionOpts;
        };
      };
    };
    system = "x86_64-linux";
  }).config.system.build.isoImage;

  netboot = import ../lib/mk-netboot.nix {
    inherit pkgs squashfsCompressionOpts;
    name = "${application.safeProductName}-live-netboot-${application.version}";
    modules = [ configuration ];
  };
}
