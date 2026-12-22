{
  pkgs,
  lib,
  config,
  ...
}:
let
  xcode = import ./xcode.nix { inherit pkgs lib config; };
  inherit (xcode) xcodebuild;
  release = "${pkgs.bash}/bin/bash ${./macos-release.sh}";

  setup = task: ''
    if [ -z "''${ISLAND_DEVELOPMENT_TEAM:-}" ]; then
      printf '%s\n' '${task} signs with your Apple developer team: set ISLAND_DEVELOPMENT_TEAM to its ten-character team ID.' >&2
      exit 1
    fi
    export ISLAND_DEVELOPMENT_TEAM
    ${xcode.setup {
      inherit task;
      platform = "macos";
      products = "Release";
    }}
  '';

  development = ''
    ${setup "macos-app"}
    ${xcode.build {
      platform = "macos";
      destination = "macOS";
      signing = "-allowProvisioningUpdates";
    }}
  '';

  distribution = ''
    ${setup "macos-release"}
    archive="$PWD/build/macos/island.xcarchive"
    intermediates="$PWD/build/macos/Build/Intermediates.noindex/ArchiveIntermediates"
    if [ -d "$intermediates" ]; then
      chmod -R u+w "$intermediates"
    fi
    rm -rf "$archive" "$intermediates"
    ${xcodebuild} archive \
      -workspace macos/Runner.xcworkspace \
      -scheme Runner \
      -configuration Release \
      -derivedDataPath build/macos \
      -destination generic/platform=macOS \
      -archivePath "$archive" \
      -allowProvisioningUpdates \
      -quiet \
      COMPILER_INDEX_STORE_ENABLE=NO
    ${release} "$archive" "$PWD/build/macos/release" "$PWD/build/macos/island-macos.dmg"
  '';
in
{
  tasks.macos-app = {
    description = "Build the island app for macOS with its network extension, signed for development on this team's Macs; with mobile/assets/deployment.json it is pinned to that island, without it it joins any island from an invitation";
    body = xcode.onAMac "macos-app" development;
  };

  tasks.macos-release = {
    description = "Build island-macos.dmg for anyone: Developer ID signed with the hardened runtime, notarized and stapled";
    body = xcode.onAMac "macos-release" distribution;
  };
}
