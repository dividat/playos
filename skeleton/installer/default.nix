# Build PlayOS installer image (ISO and netboot)
{ pkgs, grubCfg, rescueSystem, systemMetadata, createSystemImageTar, squashfsCompressionOpts }:
let
  # Installation script
  install-playos = pkgs.callPackage ./install-playos {
    inherit grubCfg rescueSystem;
    inherit createSystemImageTar systemMetadata;
  };

  configuration = (import ./configuration.nix) {
    inherit install-playos;
    inherit systemMetadata;
  };

  safeProductName = "${systemMetadata.safeProductName}-installer";
  version = systemMetadata.version;
in
{

  inherit install-playos;

  isoImage = (pkgs.nixos {
    configuration = { lib, modulesPath, ... }: {
      imports = [
        configuration
        "${modulesPath}/installer/cd-dvd/iso-image.nix"
      ];

      isoImage = {
        isoName = "${safeProductName}-${version}.iso";
        volumeID = lib.substring 0 11 "PLAYOS_ISO";
        makeEfiBootable = true;
        makeUsbBootable = true;
      } // lib.optionalAttrs (squashfsCompressionOpts != null) {
        squashfsCompression = squashfsCompressionOpts;
      };

      # Add Memtest86+ to the CD.
      boot.loader.grub.memtest86.enable = true;
    };
    system = "x86_64-linux";
  }).config.system.build.isoImage;

  netboot = import ../../lib/mk-netboot.nix {
    inherit pkgs squashfsCompressionOpts;
    name = "${safeProductName}-netboot-${version}";
    modules = [ configuration ];
  };
}
