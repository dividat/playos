{ replaceVars
, version, disk, testingToplevel
, bindfs, qemu, OVMF, python3, socat
}:
replaceVars ./run-in-vm.py {
  inherit version disk testingToplevel;
  inherit bindfs qemu python3 socat;
  ovmf = "${OVMF.fd}/FV/OVMF.fd";
}
