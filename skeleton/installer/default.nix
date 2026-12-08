{ pkgs, grubCfg, rescueSystem, systemMetadata, createSystemImageTar, squashfsCompressionOpts }:
let
  # Installation script
  install-playos = pkgs.callPackage ./install-playos {
    inherit grubCfg rescueSystem;
    inherit createSystemImageTar systemMetadata;
  };

  configuration = (import ./configuration.nix) {
    inherit install-playos squashfsCompressionOpts;
    inherit systemMetadata;
  };
in
{

  inherit install-playos;

  isoImage = (pkgs.nixos {
    configuration = {
      imports = [ configuration ];
    };
    system = "x86_64-linux";
  }).config.system.build.isoImage;
}
