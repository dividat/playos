{ applicationOverlays ? [] }:

let

  nixpkgs = builtins.fetchTarball {
    # nixos-26.11 2026-12-16
    url = "https://github.com/NixOS/nixpkgs/archive/58ac2f0e900fb9d4929b18f4e4c5864aeabeb978.tar.gz";
    sha256 = "0ak3ljpbbpr1k4wik4v9ippkn66am1wxyvmpn1g6jsmparxs933i";
  };

  overlay =
    self: super: {

      importFromNixos = path: import (nixpkgs + "/nixos/" + path);

      # use RAUC from skeleton
      rauc = (import ../skeleton/pkgs).rauc;

      ocamlPackages = super.ocamlPackages.overrideScope (self: super: {
        semver = self.callPackage ./ocaml-modules/semver {};
        obus = self.callPackage ./ocaml-modules/obus {};
        opium = self.callPackage ./ocaml-modules/opium {};
        opium_kernel = self.callPackage ./ocaml-modules/opium_kernel {};
        ppx_protocol_conv = self.callPackage ./ocaml-modules/ppx_protocol_conv {};
        ppx_protocol_conv_jsonm = self.callPackage
            ./ocaml-modules/ppx_protocol_conv_jsonm {};
      });

      connman = (import ./connman) super;

      python3Packages = super.python3Packages.overrideScope (self: super: {
        playos-proxy-utils = self.callPackage ../proxy-utils {};
        playos-test-helpers = self.callPackage ../testing/helpers {};
      });

      qt6 = super.qt6.overrideScope (qtself: qtsuper: {
        qtvirtualkeyboard = (import ./qtvirtualkeyboard) { pkgs = super; qt6 = qtsuper; };
      });

      focus-shift = self.callPackage ./focus-shift.nix {};

      playos-diagnostics = self.callPackage ./playos-diagnostics {};

      telegraf = (import ./telegraf.nix) super;
    };
in

import nixpkgs {
  overlays = [ overlay ] ++ applicationOverlays;
}
