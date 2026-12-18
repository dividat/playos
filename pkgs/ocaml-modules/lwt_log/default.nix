{
  lib,
  fetchFromGitHub,
  buildDunePackage,
  lwt,
}:

buildDunePackage (finalAttrs: {
  pname = "lwt_log";
  version = "1.1.3";

  src = fetchFromGitHub {
    owner = "aantron";
    repo = "lwt_log";
    tag = finalAttrs.version;
    hash = "sha256-LeX7YTFRSceUR6LZBIB2FF7j6CUOOjPNmOfOePbue2Q=";
  };

  propagatedBuildInputs = [ lwt ];

  meta = {
    description = "Lwt logging library (deprecated)";
    homepage = "https://github.com/aantron/lwt_log";
    license = lib.licenses.lgpl21;
    maintainers = [ lib.maintainers.vbgl ];
  };
})
