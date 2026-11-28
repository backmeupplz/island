{
  config,
  lib,
  peculiar-rpc,
  pkgs,
  ...
}:
let
  haskellPackages = import "${peculiar-rpc}/nix/haskell-packages.nix" { inherit lib pkgs; };
  inherit (pkgs.haskell.lib.compose) overrideCabal;

  messageLimit = overrideCabal (drv: {
    postPatch = (drv.postPatch or "") + ''
      substituteInPlace src/Peculiar/Rpc/Native.hs --replace-fail "decoder Nothing" "decoder (Just 262144)"
      substituteInPlace src/Peculiar/Rpc/Tls.hs --replace-fail "TLS.supportedVersions = [TLS.TLS13, TLS.TLS12]" "TLS.supportedVersions = [TLS.TLS13]"
    '';
  });

  rpc = peculiar-rpc.packages.${pkgs.stdenv.hostPlatform.system};

  island = import ./island-packages.nix {
    inherit lib haskellPackages;
    inherit (pkgs) openssl runCommandLocal;
    rpc = messageLimit rpc.peculiar-rpc;
    protoHs = config.flake.packages.proto-hs;
  };

  cli = pkgs.runCommandLocal "island-cli" { meta.mainProgram = "island"; } ''
    mkdir -p "$out/bin"
    cp ${island.server}/bin/island "$out/bin/island"
  '';
in
{
  flake.packages = {
    island-core = island.core;
    island-proto = island.proto;
    island = island.server;
    island-cli = cli;
    default = island.server;
  };
}
