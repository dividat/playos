let
  bootstrap = (import <nixpkgs> {});
in
{
  ###### Configuration that is passed into the build system #######

  # Certificate used for verification of update bundles
  updateCert ? (bootstrap.lib.warn "Using dummy update certificate. Build artifacts can only be used for local development." ./pki/dummy/cert.pem)

  # url from where updates should be fetched
, updateUrl ? "http://localhost:9000/"
, deployUrl ? "s3://dist-test.dividat.ch/releases/playos/test/"

  # url where kiosk points
, kioskUrl ? "https://play.dividat.com"
, watchdogUrls ? [ "https://play.dividat.com" ]

, versionOverride ? null

, applicationPath ? ./application.nix

  ##### Args to control which build artifacts to produce #####
, buildDocs ? false
, buildVm ? false
, buildInstaller ? false
, buildBundle ? false
, buildDisk ? false
, buildReleaseDisk ? false
, buildLive ? false
, buildTest ? false

, quickBuild ? (builtins.getEnv "QUICK_BUILD") == "1"
}:

let

  application = import applicationPath
    // bootstrap.lib.optionalAttrs (versionOverride != null)
        { version = versionOverride; };

  squashfsCompressionOpts =
    if quickBuild then
      bootstrap.lib.warn "QUICK BUILD MODE enabled!"
        "lz4"
    else
       null;

  pkgs = import ./pkgs (with application; {
    applicationOverlays = application.overlays;
  });

  # lib.makeScope returns consistent set of packages that depend on each other
  mkComponents = { application, extraModules ? [ ], diskBuildEnabled ? buildDisk, squashfsCompressionOpts }:
  (with pkgs; lib.makeScope newScope (self: with self; {

    inherit updateUrl deployUrl kioskUrl watchdogUrls squashfsCompressionOpts;
    inherit (application) version safeProductName fullProductName;

    greeting = lib.attrsets.attrByPath [ "greeting" ] (label: label) application;

    # core PlayOS module (base + application)
    playosModule = {
      imports = [
        (import ./base {
          inherit pkgs kioskUrl playos-controller greeting;
          inherit safeProductName fullProductName version;
        })
        application.module
      ];
      # lock down pkgs to prevent overrides in e.g. tests
      _module.args.pkgs = lib.mkForce pkgs;
    };

    # Controller
    playos-controller = import ./controller {
      pkgs = pkgs;
      version = version;
      bundleName = safeProductName;
      updateUrl = updateUrl;
      kioskUrl = kioskUrl;
    };

    # Documentations
    docs = callPackage ./docs {};

    # Certificate used for verification of update bundles
    updateCert = copyPathToStore updateCert;

    # System image as used in full installation
    systemImage = callPackage ./system-image {
        extraModules = extraModules;
    };

    # Wrapper to create the system image archive
    createSystemImageTar = callPackage ./system-image/create-system-image-tar.nix {};

    # Live system
    live = callPackage ./live { application = application; };

    # PlayOS skeleton components
    skeleton = callPackage ./skeleton {};
    inherit (skeleton) installer rescueSystem;

    # Script to deploy updates
    deploy-update = callPackage ./deployment/deploy-update {
      application = application;
      live = if buildLive then live.isoImage else "";
      installer = if buildInstaller then installer.isoImage else "";
    };

    # RAUC bundle
    unsignedRaucBundle = callPackage ./rauc-bundle {};

    # NixOS system toplevel with test machinery
    # used for run-in-vm (without --disk) and testing/integration
    testingToplevel = callPackage ./testing/system { };

    # Disk image containing pre-installed system
    disk =
      if diskBuildEnabled then
        callPackage ./testing/disk {
          inherit rescueSystem;
          inherit (installer) install-playos;
        }
      else
        null;

    # Script for spinning up VMs
    run-in-vm = callPackage ./testing/run-in-vm {};

    # End-to-end tests that depend on on `disk`
    tests = (if ! diskBuildEnabled then
                throw "disk is required for running end-to-end tests"
            else
                callPackage ./testing/end-to-end {});
  }));

  components = mkComponents {
    inherit application;
    inherit squashfsCompressionOpts;
  };

  testComponents = mkComponents {
    diskBuildEnabled = true;
    application = application // { version = "${application.version}-TEST"; };
    squashfsCompressionOpts = "lz4";
    extraModules = [ ./testing/end-to-end/profile.nix ];
  };

  releaseValidationComponents = mkComponents {
    inherit application;
    inherit squashfsCompressionOpts;
    extraModules = [ ./testing/system/passwordless-root.nix ];
  };

  releaseDisk = pkgs.callPackage ./testing/disk/release.nix {
    install-playos = releaseValidationComponents.installer.install-playos;
  };
in

with pkgs; stdenv.mkDerivation {
  name = "${components.safeProductName}-${components.version}";

  buildInputs = [
    rauc
    (python3.withPackages(ps: with ps; [pyparted]))
    components.installer.install-playos
  ];

  buildCommand = ''
    mkdir -p $out

    ln_checked() {
      if [[ ! -e "$1" ]]; then
        echo "Build error: target file does not exist: $1" >&2
        exit 1
      fi
      ln -s "$1" "$2"
    }
  ''
  + lib.optionalString buildDocs ''
    ln_checked ${components.docs} $out/docs
  ''
  + lib.optionalString buildVm ''
    mkdir -p $out/bin
    cp ${components.run-in-vm} $out/bin/run-in-vm
    chmod +x $out/bin/run-in-vm
  ''
  + lib.optionalString buildLive ''
    ln_checked ${components.live.isoImage}/iso/${components.live.isoImage.isoName} $out/${components.safeProductName}-live-${components.version}.iso
  ''
  + lib.optionalString buildDisk ''
    ln_checked ${components.disk} $out/${components.safeProductName}-disk-${components.version}.img
  ''
  + lib.optionalString buildReleaseDisk ''
    ln_checked ${releaseDisk} $out/${components.safeProductName}-release-disk-${components.version}.img
  ''
  # Installer ISO image
  + lib.optionalString buildInstaller ''
    ln_checked ${components.installer.isoImage}/iso/${components.installer.isoImage.isoName} $out/${components.safeProductName}-installer-${components.version}.iso
  ''
  # RAUC bundle
  + lib.optionalString buildBundle ''
    ln_checked ${components.unsignedRaucBundle} $out/${components.safeProductName}-${components.version}-UNSIGNED.raucb
    cp ${components.deploy-update} $out/bin/deploy-update
    chmod +x $out/bin/deploy-update
  ''
  # Tests
  + lib.optionalString buildTest ''
    mkdir -p $out/tests
    ln_checked ${testComponents.tests.interactive} $out/tests/interactive
    ln_checked ${testComponents.tests.tests} $out/tests/tests
  '';

  passthru.tests = testComponents.tests.run;

  passthru.components = components;
  passthru.releaseValidation = { components = releaseValidationComponents; };
}
