{ pkgs, ... }:
let
  nix = "${pkgs.nix}/bin/nix";
  gh = "${pkgs.gh}/bin/gh";
  jq = "${pkgs.jq}/bin/jq";
in
{
  tasks.seed-cache = {
    description = "Import a store path exported to a draft release, check its NAR hash, push and pin it in the island-vpn cache, so its size limit never evicts it, and delete the draft";
    body = ''
      set -euo pipefail
      tag=''${1:?seed-cache needs the draft release tag}
      asset=''${2:?seed-cache needs the asset name}
      path=''${3:?seed-cache needs the store path}
      expected=''${4:?seed-cache needs the expected NAR hash}
      : "''${CACHIX_AUTH_TOKEN:?seed-cache pushes with CACHIX_AUTH_TOKEN}"
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      ${gh} release download "$tag" --pattern "$asset" --dir "$work"
      ${pkgs.nix}/bin/nix-store --import < "$work/$asset" > /dev/null
      actual=$(${nix} path-info --json "$path" | ${jq} -r '[.. | objects | .narHash? // empty][0]')
      actual=$(${nix} hash convert --hash-algo sha256 --to sri "$actual")
      expected=$(${nix} hash convert --hash-algo sha256 --to sri "$expected")
      if [ "$actual" != "$expected" ]; then
        printf '%s\n' "$path has NAR hash $actual, not $expected" >&2
        exit 1
      fi
      ${pkgs.cachix}/bin/cachix push island-vpn "$path"
      ${pkgs.cachix}/bin/cachix pin island-vpn "$(${pkgs.coreutils}/bin/basename "$path" | ${pkgs.coreutils}/bin/cut -d- -f2-)" "$path" --keep-revisions 1
      ${gh} release delete "$tag" --yes
    '';
  };
}
