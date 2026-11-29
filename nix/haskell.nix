{
  config,
  lib,
  peculiar-rpc,
  pkgs,
  ...
}:
let
  haskellPackages = import "${peculiar-rpc}/nix/haskell-packages.nix" { inherit lib pkgs; };
  inherit (pkgs.haskell.lib.compose) overrideCabal justStaticExecutables;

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

  # What machines run: the programs alone, with the Haskell libraries linked
  # in. The server derivation as built also installs its library and keeps
  # GHC and every library output in its runtime closure, gigabytes that each
  # machine running island would otherwise download and keep.
  programs =
    if pkgs.stdenv.hostPlatform.isDarwin then island.server else justStaticExecutables island.server;

  cli = pkgs.runCommandLocal "island-cli" { meta.mainProgram = "island"; } ''
    mkdir -p "$out/bin"
    cp ${programs}/bin/island "$out/bin/island"
  '';
in
{
  flake.packages = {
    island-core = island.core;
    island-proto = island.proto;
    island = programs;
    island-cli = cli;
    default = programs;
  };
}
