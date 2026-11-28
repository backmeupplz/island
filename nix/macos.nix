{
  pkgs,
  lib,
  config,
  ...
}:
let
  xcodebuild = "/usr/bin/xcodebuild";
  copySdk = "${pkgs.rsync}/bin/rsync --archive --copy-unsafe-links --chmod=Du+rwx,Fu+rw";
  needsAMac = ''
    set -euo pipefail
    printf '%s\n' 'macos-app needs a Mac: Xcode links and signs the bundle, and Xcode runs on macOS only.' >&2
    exit 1
  '';

  build = ''
    set -euo pipefail
    cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"

    if ! ${xcodebuild} -version >/dev/null 2>&1; then
      printf '%s\n' 'macos-app needs Xcode, and ${xcodebuild} does not answer: install Xcode and point xcode-select at it.' >&2
      exit 1
    fi
    if [ -z "''${ISLAND_DEVELOPMENT_TEAM:-}" ]; then
      printf '%s\n' 'macos-app signs with your Apple developer team: set ISLAND_DEVELOPMENT_TEAM to its ten-character team ID.' >&2
      exit 1
    fi
    export ISLAND_DEVELOPMENT_TEAM
    FLUTTER_ROOT="''${XDG_CACHE_HOME:-$HOME/.cache}/island/flutter/${baseNameOf pkgs.flutter.outPath}"
    export FLUTTER_ROOT
    if [ ! -d "$FLUTTER_ROOT" ]; then
      printf '%s\n' "macos-app: copying the Flutter SDK into $FLUTTER_ROOT" >&2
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
    export PATH=${pkgs.go}/bin:${pkgs.gnupatch}/bin:${pkgs.rsync}/bin:${pkgs.gnumake}/bin:$PATH
    ${pkgs.flutter}/bin/flutter build macos --release
    products="$PWD/build/macos/Build/Products/Release"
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
in
{
  tasks.macos-app = {
    description = "Build the island app for macOS with its VPN extension; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = if pkgs.stdenv.hostPlatform.isDarwin then build else needsAMac;
  };
}
