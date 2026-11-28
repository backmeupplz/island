{ pkgs, ... }:
{
  tasks.release-sums = {
    description = "Write SHA256SUMS for every file in a release directory";
    body = ''
      set -euo pipefail
      directory=''${1:?release-sums needs the release directory}
      cd "$directory"
      rm -f SHA256SUMS
      ${pkgs.coreutils}/bin/sha256sum -- * > SHA256SUMS
      ${pkgs.coreutils}/bin/cat SHA256SUMS
    '';
  };
}
