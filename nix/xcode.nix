{
  pkgs,
  lib,
  config,
}:
let
  xcodebuild = "/usr/bin/xcodebuild";
  copySdk = "${pkgs.rsync}/bin/rsync --archive --copy-unsafe-links --chmod=Du+rwx,Fu+rw";
in
{
  inherit xcodebuild;

  onAMac =
    task: body:
    if pkgs.stdenv.hostPlatform.isDarwin then
      body
    else
      ''
        set -euo pipefail
        printf '%s\n' '${task} needs a Mac: Xcode links and signs the bundle, and Xcode runs on macOS only.' >&2
        exit 1
      '';

  setup =
    {
      task,
      platform,
      products,
      tools ? [ ],
      prepare ? "",
      flags ? "",
    }:
    ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      if ! ${xcodebuild} -version >/dev/null 2>&1; then
        printf '%s\n' '${task} needs Xcode, and ${xcodebuild} does not answer: install Xcode and point xcode-select at it.' >&2
        exit 1
      fi
      FLUTTER_ROOT="''${XDG_CACHE_HOME:-$HOME/.cache}/island/flutter/${baseNameOf pkgs.flutter.outPath}"
      export FLUTTER_ROOT
      if [ ! -d "$FLUTTER_ROOT" ]; then
        printf '%s\n' "${task}: copying the Flutter SDK into $FLUTTER_ROOT" >&2
        staging="$FLUTTER_ROOT.staging.$$"
        trap 'rm -rf "$staging"' EXIT
        rm -rf "$staging"
        mkdir -p "$staging"
        ${copySdk} '${pkgs.flutter}/' "$staging/"
        rm -f "$staging/bin/dart"
        ln -s cache/dart-sdk/bin/dart "$staging/bin/dart"
        if [ -d "$FLUTTER_ROOT" ]; then
          rm -rf "$staging"
        else
          mv "$staging" "$FLUTTER_ROOT"
        fi
      fi
      ${lib.getExe config.flake.apps.codegen}

      cd mobile
      export PATH=${
        lib.makeBinPath (
          [
            pkgs.go
            pkgs.gnupatch
            pkgs.rsync
            pkgs.gnumake
          ]
          ++ tools
        )
      }:$PATH
      ${prepare}
      ${pkgs.flutter}/bin/flutter build ${platform} --config-only --release ${flags} --build-number="$(date +%s)" \
        --dart-define=ISLAND_APP_NAME="''${ISLAND_APP_NAME:-island}"
      printf '%s\n' "ISLAND_APP_ID = ''${ISLAND_APP_ID:-org.purplenoodlesoop.island}" "ISLAND_APP_NAME = ''${ISLAND_APP_NAME:-island}" \
        > ${platform}/Flutter/ephemeral/Identity.xcconfig
      products="$PWD/build/${platform}/Build/Products/${products}"
      rm -rf "$products"/*.app
    '';

  build =
    {
      platform,
      destination,
      signing,
    }:
    ''
      ${xcodebuild} \
        -workspace ${platform}/Runner.xcworkspace \
        -scheme Runner \
        -configuration Release \
        -derivedDataPath build/${platform} \
        -destination generic/platform=${destination} \
        -quiet \
        ${signing} \
        OBJROOT="$PWD/build/${platform}/Build/Intermediates.noindex" \
        SYMROOT="$PWD/build/${platform}/Build/Products" \
        COMPILER_INDEX_STORE_ENABLE=NO
      shopt -s nullglob
      apps=("$products"/*.app)
      shopt -u nullglob
      if [ "''${#apps[@]}" -ne 1 ]; then
        printf '%s\n' "expected one .app under $products, found ''${#apps[@]}" >&2
        exit 1
      fi
      touch "''${apps[0]}"
      printf '%s\n' "''${apps[0]}"
    '';
}
