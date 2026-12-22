{ config, pkgs, ... }:
{
  flake.output.checks.follower-check = pkgs.buildGoModule {
    name = "follower-check";
    src = pkgs.lib.fileset.toSource {
      root = ../mobile/ios/WireGuardGo;
      fileset = pkgs.lib.fileset.unions [
        ../mobile/ios/WireGuardGo/go.mod
        ../mobile/ios/WireGuardGo/go.sum
        (pkgs.lib.fileset.fileFilter (file: file.hasExt "go") ../mobile/ios/WireGuardGo/follow)
      ];
    };
    postPatch = ''
      rm -rf follow/pb
      cp -r ${config.flake.packages.proto-go} follow/pb
    '';
    vendorHash = "sha256-miWqRyy+PVEGmwDAELq+srSjJNDSrCTl3p7T35u9RBU=";
    env.CGO_ENABLED = 0;
    subPackages = [ "follow" ];
    installPhase = "touch $out";
  };
}
