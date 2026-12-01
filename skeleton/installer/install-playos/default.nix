{ pkgs

, systemImage
, rescueSystem
, grubCfg
, systemMetadata
}:
with pkgs;
let
  createSystemImageTar = callPackage ../../../system-image/create-system-image-tar.nix {
    inherit systemImage;
  };

  python = python3.withPackages(ps: with ps; [pyparted]);
in
stdenv.mkDerivation {
  name = "install-playos-${systemMetadata.version}";

  src = replaceVars ./install-playos.py {
    grubCfg = "${grubCfg}";
    createSystemImageTar = lib.getExe createSystemImageTar;
    inherit rescueSystem;
    inherit (systemMetadata) version kioskUrl updateUrl;
    inherit python;
  };

  buildInputs = [
    makeWrapper
    python
  ];

  buildCommand = ''
    mkdir -p $out/bin
    cp $src $out/bin/install-playos
    chmod +x $out/bin/install-playos

    patchShebangs $out/bin/install-playos
    # Add required tools to path
    wrapProgram $out/bin/install-playos \
      --prefix PATH ":" ${util-linux}/bin \
      --prefix PATH ":" ${e2fsprogs}/bin \
      --prefix PATH ":" ${dosfstools}/bin \
      --prefix PATH ":" ${grub2_efi}/bin \
      --prefix PATH ":" ${pv}/bin \
      --set-default MKE2FS_CONFIG ${../../../base/compatibility/mke2fs.conf}

  '';
}
