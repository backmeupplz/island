{
  ai-haskell-linter,
  lib,
  pkgs,
  ...
}:
let
  inherit (ai-haskell-linter.packages.${pkgs.stdenv.hostPlatform.system}) fourmolu fourmolu-config;
  inherit (pkgs) git nixfmt;
  inherit (lib.fileset) toSource unions;

  root = ../.;

  directories = [
    "backend/core/src"
    "backend/core/test"
    "backend/server/src"
    "backend/server/app"
  ];

  nixFiles = "flake.nix nix/*.nix nixos/*.nix";

  formatHaskell =
    mode:
    "LANG=C.UTF-8 ${fourmolu}/bin/fourmolu --config ${fourmolu-config} --mode ${mode} ${lib.concatStringsSep " " directories}";

  formatNix = arguments: "${nixfmt}/bin/nixfmt ${arguments} ${nixFiles}";

  source = toSource {
    inherit root;
    fileset = unions (
      [
        (root + "/flake.nix")
        (root + "/nix")
        (root + "/nixos")
        (root + "/backend/core/island-core.cabal")
        (root + "/backend/server/island-server.cabal")
      ]
      ++ map (directory: root + "/${directory}") directories
    );
  };
in
{
  flake.output.checks.fmt-check = pkgs.runCommandLocal "fmt-check" { } ''
    cd ${source}
    ${formatHaskell "check"}
    ${formatNix "--check"}
    touch $out
  '';

  tasks.fmt = {
    description = "Format the Haskell and the Nix in place";
    body = ''
      set -euo pipefail
      cd "$(${git}/bin/git rev-parse --show-toplevel)"
      ${formatHaskell "inplace"}
      ${formatNix ""}
    '';
  };
}
