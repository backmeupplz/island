{ lib, pkgs, ... }:
let
  wireguard-nt = pkgs.fetchzip {
    url = "https://download.wireguard.com/wireguard-nt/wireguard-nt-1.1.zip";
    hash = "sha256-vW61CctruJJlqzU4m6dMKBVBehaLD+sF8SElgP3ceuk=";
  };

  helper = pkgs.buildGoModule {
    pname = "island-windows-helper";
    version = "0.3.2";
    src = ../mobile/packages/island_tunnel/windows/helper;
    vendorHash = "sha256-iOMCVTH7IDxDepjePRp6dlQBOSytaMQOUGDhVFuUmbA=";

    env.CGO_ENABLED = 0;
    preBuild = "export GOOS=windows GOARCH=amd64";
    ldflags = [
      "-s"
      "-w"
    ];

    checkPhase = ''
      runHook preCheck
      go vet ./...
      env -u GOOS -u GOARCH go test ./...
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      install -Dm755 "$GOPATH/bin/windows_amd64/island-helper.exe" -t "$out"
      install -Dm644 ${wireguard-nt}/bin/amd64/wireguard.dll -t "$out"
      install -Dm644 ${wireguard-nt}/LICENSE.txt "$out/wireguard-LICENSE.txt"
      runHook postInstall
    '';
  };
in
{
  flake.output.packages.windows-helper = helper;
  flake.output.checks.windows-helper-check = helper;
}
