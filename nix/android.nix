{
  pkgs,
  lib,
  config,
  nixpkgs,
  ...
}:
let
  androidPkgs = import nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = {
      allowUnfree = true;
      android_sdk.accept_license = true;
    };
  };
  ndkVersion = "28.2.13676358";
  platformVersions = [
    "35"
    "36"
  ];
  cmakeVersion = "3.22.1";
  buildToolsVersion = "36.0.0";

  androidSdk =
    (androidPkgs.androidenv.composeAndroidPackages {
      inherit platformVersions;
      buildToolsVersions = [ buildToolsVersion ];
      includeNDK = true;
      ndkVersions = [ ndkVersion ];
      includeEmulator = false;
      includeSystemImages = false;
      includeCmake = true;
      cmakeVersions = [ cmakeVersion ];
    }).androidsdk;

  sdk = "${androidSdk}/libexec/android-sdk";
  jdk = pkgs.jdk17;

  libwgGo = pkgs.callPackage ./libwg-go.nix {
    ndk = "${sdk}/ndk/${ndkVersion}";
    packageName = "org.purplenoodlesoop.island";
    minSdk = 26;
  };
in
{

  tasks.apk = {
    description = "Build the island app's APK; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = ''
      set -euo pipefail
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)"
      ${lib.getExe config.flake.apps.codegen}

      export ANDROID_HOME='${sdk}'
      export ANDROID_SDK_ROOT="$ANDROID_HOME"
      export JAVA_HOME='${jdk}'
      export ISLAND_LIBWG_GO='${libwgGo}'
      GRADLE_USER_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}/island/gradle"
      export GRADLE_USER_HOME
      mkdir -p "$GRADLE_USER_HOME"
      cat > "$GRADLE_USER_HOME/gradle.properties" <<EOF
      android.aapt2FromMavenOverride=$ANDROID_HOME/build-tools/${buildToolsVersion}/aapt2
      org.gradle.java.home=$JAVA_HOME
      org.gradle.jvmargs=-Xmx2G -XX:MaxMetaspaceSize=1G -XX:ReservedCodeCacheSize=256m
      org.gradle.workers.max=2
      org.gradle.parallel=false
      org.gradle.daemon=false
      kotlin.compiler.execution.strategy=in-process
      EOF
      if [ -z "''${ISLAND_KEYSTORE:-}" ]; then
        echo "ISLAND_KEYSTORE is not set: signing with the debug key." >&2
      fi
      if [ -s mobile/assets/deployment.json ]; then
        echo "Pinning the island in mobile/assets/deployment.json." >&2
      else
        echo "No mobile/assets/deployment.json: building the public app, which joins from an invitation." >&2
      fi

      cd mobile
      ${pkgs.flutter}/bin/flutter build apk --release --split-per-abi --target-platform android-arm64

      apk="$PWD/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
      test -f "$apk"
      printf '%s\n' "$apk"
    '';
  };
}
