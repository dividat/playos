{pkgs, playosModule}:

let nixos = pkgs.importFromNixos ""; in

(nixos {
  configuration = {...}: {
  imports = [
    playosModule

    # Testing machinery
    ./testing.nix
  ];
  };
  system = "x86_64-linux";
}).config.system.build.toplevel
