{
  description = "A private WireGuard network with a coordinator of our own";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    core-flake = {
      url = "github:purplenoodlesoop/core-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ai-haskell-linter = {
      url = "github:purplenoodlesoop/ai_haskell_linter";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    peculiar-rpc = {
      url = "github:peculiar-systems/peculiar-rpc/privileged-source-port";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.core-flake.follows = "core-flake";
      inputs.ai-haskell-linter.follows = "ai-haskell-linter";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      ai-haskell-linter,
      core-flake,
      peculiar-rpc,
      ...
    }:
    core-flake.lib.evalFlake {
      specialArgs = {
        inherit
          ai-haskell-linter
          nixpkgs
          peculiar-rpc
          self
          ;
      };

      perSystem.imports = [
        core-flake.nixosModules.tasks
        ./nix/proto.nix
        ./nix/haskell.nix
        ./nix/bundle.nix
        ./nix/bundle-darwin.nix
        ./nix/bundle-vm-test.nix
        ./nix/lint.nix
        ./nix/fmt.nix
        ./nix/vm-test.nix
        ./nix/lan-vm-test.nix
        ./nix/tunneld-vm-test.nix
        ./nix/ssh-vm-test.nix
        ./nix/android.nix
        ./nix/macos.nix
        ./nix/release.nix
        ./nix/seed-cache.nix
        ./nix/linux-app.nix
      ];

      topLevel.nixosModules = rec {
        island = import ./nixos/module.nix self;
        default = island;
      };
    };
}
