{
  config,
  lib,
  pkgs,
  ...
}:
let
  hp = pkgs.haskellPackages;
  inherit (lib.fileset) toSource unions;

  protoSource = toSource {
    root = ../proto;
    fileset = ../proto;
  };

  protoFiles = "island/v1/island.proto";

  proto-hs =
    pkgs.runCommand "island-proto-hs"
      {
        nativeBuildInputs = [
          pkgs.protobuf
          hp.proto-lens-protoc
        ];
      }
      ''
        mkdir -p "$out"
        protoc \
          --plugin=protoc-gen-haskell=${hp.proto-lens-protoc}/bin/proto-lens-protoc \
          --haskell_out="$out" \
          -I ${protoSource} \
          ${protoFiles}
      '';

  proto-dart =
    pkgs.runCommand "island-proto-dart"
      {
        nativeBuildInputs = [
          pkgs.protobuf
          pkgs.protoc-gen-dart
        ];
      }
      ''
        mkdir -p "$out"
        protoc --dart_out=grpc:"$out" -I ${protoSource} ${protoFiles}
      '';

  bufSource = toSource {
    root = ../.;
    fileset = unions [
      ../buf.yaml
      ../proto
    ];
  };
in
{
  flake.packages = { inherit proto-hs proto-dart; };

  flake.output.checks.proto-check =
    pkgs.runCommandLocal "proto-check" { nativeBuildInputs = [ pkgs.buf ]; }
      ''
        cd ${bufSource}
        export HOME="$TMPDIR"
        buf lint
        buf format --diff --exit-code
        touch $out
      '';

  tasks.codegen = {
    description = "Materialise the generated protobuf code into the tree for editors";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      rm -rf backend/proto/gen
      mkdir -p backend/proto/gen
      cp -r ${config.flake.packages.proto-hs}/Proto backend/proto/gen/
      chmod -R u+w backend/proto/gen
      rm -rf mobile/lib/gen
      mkdir -p mobile/lib/gen
      cp -r ${config.flake.packages.proto-dart}/. mobile/lib/gen/
      chmod -R u+w mobile/lib/gen
    '';
  };
}
