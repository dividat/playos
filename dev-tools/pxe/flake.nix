{
  description = "PlayOS PXE boot server for testing on real hardware";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachSystem [ "x86_64-linux" ] (system:
      let
        pkgs = import nixpkgs { inherit system; };
        runtimePackages = with pkgs; [
          coreutils
          dnsmasq
          gawk
          gnugrep
          ipcalc
          iproute2
          python3
        ];
        runPxe = pkgs.writeShellApplication {
          name = "run-pxe";
          runtimeInputs = runtimePackages;
          runtimeEnv = {
            IPXE_PKG_DIR = "${pkgs.ipxe}";
          };
          text = builtins.readFile ./run-pxe;
        };
      in {
        packages.default = runPxe;

        apps.default = {
          type = "app";
          program = "${runPxe}/bin/run-pxe";
        };

        devShells.default = pkgs.mkShell {
          packages = runtimePackages;
          # force shellcheck via writeShellApplication
          SHELLCHECK_COMPLETED = "${runPxe}";
          IPXE_PKG_DIR = "${pkgs.ipxe}";
        };

        checks = {
          checkedRunPxe = runPxe;
        };
      }
    );
}
