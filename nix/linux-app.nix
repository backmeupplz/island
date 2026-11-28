{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.fileset) toSource unions;

  example = ../mobile/assets/deployment.example.json;

  given = builtins.getEnv "ISLAND_DEPLOYMENT";
  deployment = if given == "" then example else /. + given;

  source = toSource {
    root = ../mobile;
    fileset = unions [
      ../mobile/pubspec.yaml
      ../mobile/pubspec.lock
      ../mobile/analysis_options.yaml
      ../mobile/lib
      ../mobile/assets/bip39
      ../mobile/assets/fonts
      ../mobile/linux
      ../mobile/packages/island_tunnel/pubspec.yaml
      ../mobile/packages/island_tunnel/lib
      ../mobile/packages/island_tunnel/linux
    ];
  };

  app = pkgs.flutter.buildFlutterApplication {
    pname = "island";
    version = "0.1.0";
    src = source;
    pubspecLock = lib.importJSON ../mobile/pubspec.lock.json;
    buildInputs = [ pkgs.libsecret ];
    postPatch = ''
      mkdir -p lib/gen assets
      cp -r ${config.flake.packages.proto-dart}/. lib/gen/
      chmod -R u+w lib/gen
      cp ${deployment} assets/deployment.json
    '';
    postInstall = ''
      install -Dm644 linux/island.png "$out/share/icons/hicolor/256x256/apps/org.purplenoodlesoop.island.png"
    '';
    meta.mainProgram = "island";
  };

  lockSource = toSource {
    root = ../mobile;
    fileset = unions [
      ../mobile/pubspec.lock
      ../mobile/pubspec.lock.json
    ];
  };
in
{
  flake.packages = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    linux-app = app;
  };

  flake.output.checks = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    pubspec-lock-check =
      pkgs.runCommandLocal "pubspec-lock-check"
        {
          nativeBuildInputs = [
            pkgs.yq
            pkgs.jq
          ];
        }
        ''
          cd ${lockSource}
          diff <(yq -S . pubspec.lock) <(jq -S . pubspec.lock.json)
          touch $out
        '';
  };

  tasks.linux-app = {
    description = "Build the island app for Linux as one file with its helper; mobile/assets/deployment.json names the edge";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      if [ ! -s mobile/assets/deployment.json ]; then
        echo "mobile/assets/deployment.json is missing: the edge's address and certificate." >&2
        exit 1
      fi
      built=$(ISLAND_DEPLOYMENT="$PWD/mobile/assets/deployment.json" nix build --impure --no-link --print-out-paths .#linux-app-bundle)
      mkdir -p mobile/build/linux
      install -m 755 "$built/bin/island-linux" mobile/build/linux/island-linux-${pkgs.stdenv.hostPlatform.system}
      printf '%s\n' "$PWD/mobile/build/linux/island-linux-${pkgs.stdenv.hostPlatform.system}"
    '';
  };

  tasks.pubspec-lock = {
    description = "Write mobile/pubspec.lock.json, the lock the Linux build reads, from mobile/pubspec.lock";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)/mobile"
      ${pkgs.yq}/bin/yq . pubspec.lock > pubspec.lock.json
    '';
  };
}
