# Tiny wrapper that produces a tar archive of the PlayOS system image used
# for booting via GRUB.
#
# It consists of:
# - the nix store closure
# - initrd, kernel and init boot entrypoints
#
# This is very similar to <nixpkgs>/lib/make-system-tarball.sh, but simpler
# (hard-coded extra files) and allows to use it as a stream without storing the
# generated archive in /nix/store. This enables flexible re-use, while ensuring
# we always generate identical archive contents.
{ lib, writeShellApplication, runCommand, closureInfo, gnutar, systemImage }:

let
  systemClosureInfo = closureInfo { rootPaths = [ systemImage ]; };

  bootEntrypoints = [
    "initrd" # Stage-1 initial ramdisk loaded by GRUB
    "kernel" # Linux kernel image loaded by GRUB
    "init"   # Stage-2 init script
  ];

  files = runCommand "system-tar-files" { } ''
    {
      cat "${systemClosureInfo}/store-paths"
      echo "-C ${systemImage}"
      printf '%s\n' ${lib.escapeShellArgs bootEntrypoints}
    } > "$out"
  '';
in
writeShellApplication {
  name = "create-system-image-tar";
  runtimeInputs = [ gnutar ];
  text = ''
    exec tar \
      --sort=name \
      --mtime='@1' \
      --owner=0 --group=0 --numeric-owner \
      -T "${files}" \
      -c \
      "$@"
  '';
}
