# Build a NixOS netboot image (bzImage, initrd, netboot.ipxe) for PXE booting.
{ pkgs
, name
, modules
, squashfsCompressionOpts ? null
, system ? "x86_64-linux"
}:
let
  nixos = import "${pkgs.path}/nixos";
  sys = nixos {
    inherit system;
    configuration = { lib, modulesPath, ... }: {
      imports = modules ++ [
        "${modulesPath}/installer/netboot/netboot.nix"
      ];

      netboot = lib.optionalAttrs (squashfsCompressionOpts != null) {
        squashfsCompression = squashfsCompressionOpts;
      };

      # Avoid Linux's default 50%-of-RAM tmpfs cap when unpacking the large
      # netboot initrd (which contains nix-store.squashfs).
      boot.kernelParams = [ "rootfstype=ramfs" ];
    };
  };
in
pkgs.symlinkJoin {
  inherit name;
  paths = with sys.config.system.build; [
    netbootRamdisk
    kernel
    netbootIpxeScript
  ];
}
