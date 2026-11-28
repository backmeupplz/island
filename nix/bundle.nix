{
  config,
  lib,
  pkgs,
  ...
}:
let
  server = config.flake.packages.island;
  system = pkgs.stdenv.hostPlatform.system;

  programs = [
    "island"
    "island-agent"
    "island-coordinator"
  ];

  bundle =
    program:
    pkgs.runCommand "${program}-bundle"
      {
        nativeBuildInputs = [
          pkgs.patchelf
          pkgs.xz
          pkgs.gnutar
        ];
        meta.mainProgram = program;
      }
      ''
        set -euo pipefail
        root=$PWD/payload
        mkdir -p "$root/bin" "$root/lib" "$out/bin"
        binary=${server}/bin/${program}
        cp "$binary" "$root/bin/${program}"
        interpreter=$(patchelf --print-interpreter "$binary")
        loader=$(basename "$interpreter")
        cp -L "$interpreter" "$root/lib/$loader"
        declare -A seen=(["$loader"]=1)
        queue=("$binary")
        while [ "''${#queue[@]}" -gt 0 ]; do
          object=''${queue[0]}
          queue=("''${queue[@]:1}")
          origin=$(dirname "$(readlink -f "$object")")
          rpath=$(patchelf --print-rpath "$object" 2>/dev/null || true)
          rpath=''${rpath//\$ORIGIN/$origin}
          for needed in $(patchelf --print-needed "$object"); do
            if [ -n "''${seen[$needed]:-}" ]; then continue; fi
            found=""
            for directory in ''${rpath//:/ } "$(dirname "$interpreter")"; do
              if [ -e "$directory/$needed" ]; then
                found=$directory/$needed
                break
              fi
            done
            if [ -z "$found" ]; then
              echo "$object needs $needed, which is in none of its search paths" >&2
              exit 1
            fi
            seen[$needed]=1
            cp -L "$found" "$root/lib/$needed"
            queue+=("$found")
          done
        done
        chmod -R u+w "$root"
        for object in "$root"/bin/* "$root"/lib/*; do
          if [ "$(basename "$object")" != "$loader" ]; then
            patchelf --remove-rpath "$object"
          fi
        done
        tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -C "$root" -cf - . | xz -9 -T1 > payload.tar.xz
        hash=$(sha256sum payload.tar.xz | cut -c1-32)
        fill() {
          substitute ${./bundle-launcher.sh} launcher \
            --subst-var-by hash "$hash" \
            --subst-var-by program ${program} \
            --subst-var-by loader "$loader" \
            --subst-var-by offset "$1"
        }
        fill 0000000000
        offset=$(printf '%010d' $(($(stat -c %s launcher) + 1)))
        fill "$offset"
        cat launcher payload.tar.xz > "$out/bin/${program}"
        chmod 755 "$out/bin/${program}"
        ls "$root/lib" > "$out/libraries"
      '';

  bundles = lib.genAttrs programs bundle;

  release = pkgs.runCommandLocal "island-release-${system}" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (
      program: ''cp ${bundles.${program}}/bin/${program} "$out/${program}-${system}"''
    ) programs}
    cd "$out"
    sha256sum * > SHA256SUMS
  '';
in
{
  flake.packages = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    island-bundle = bundles.island;
    island-agent-bundle = bundles.island-agent;
    island-coordinator-bundle = bundles.island-coordinator;
    inherit release;
  };
}
