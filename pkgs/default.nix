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
        # Need to stick to cmdliner because opium is incompatible with v2
        cmdliner = super.cmdliner.override {
          version = "1.3.0";
          # src is derived from version, see
          # https://github.com/NixOS/nixpkgs/blob/1a164748c5d5451df848db85587cb879247d700a/pkgs/development/ocaml-modules/cmdliner/default.nix#L14-L21
          #__intentionallyOverridingVersion = true;
        };
	# We don't use js_of_ocaml and it would require cmdline v2
	logs = super.logs.override { jsooSupport = false; };
        semver = self.callPackage ./ocaml-modules/semver {};
        lwt_log = self.callPackage ./ocaml-modules/lwt_log {};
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
