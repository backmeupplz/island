{
  pkgs,
  lib,
  config,
  ...
}:
let
  xcode = import ./xcode.nix { inherit pkgs lib config; };

  # The project's own release: nixpkgs compiles it with Swift, which no cache
  # holds and takes longer than the app.
  xcodegen = pkgs.fetchzip {
    url = "https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip";
    hash = "sha256-KhFFuZES3qPzQUbFhGPNmlVjmKqrQdXPr9UnG8GXk1k=";
  };
in
{
  tasks.ios-app = {
    description = "Build the island app for iPhone and iPad with its packet tunnel extension, signed for development with ISLAND_DEVELOPMENT_TEAM's team and unsigned without it; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = xcode.onAMac "ios-app" ''
      ${xcode.setup {
        task = "ios-app";
        platform = "ios";
        products = "Release-iphoneos";
        tools = [ xcodegen ];
        # xcodegen wants the package Flutter only writes later to be there.
        prepare = ''
          mkdir -p ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage
          (cd ios && xcodegen generate --quiet)
        '';
        flags = "--no-codesign";
      }}
      if [ -n "''${ISLAND_DEVELOPMENT_TEAM:-}" ]; then
        export ISLAND_DEVELOPMENT_TEAM
        signing=(-allowProvisioningUpdates)
      else
        printf '%s\n' 'ios-app: ISLAND_DEVELOPMENT_TEAM is not set, so the app is not signed and no device installs it' >&2
        signing=(CODE_SIGNING_ALLOWED=NO)
      fi
      ${xcode.build {
        platform = "ios";
        destination = "iOS";
        signing = ''"''${signing[@]}"'';
      }}
    '';
  };
}
