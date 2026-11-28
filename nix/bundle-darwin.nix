{
  config,
  lib,
  pkgs,
  ...
}:
let
  server = config.flake.packages.island;
  system = pkgs.stdenv.hostPlatform.system;

  bundle =
    pkgs.runCommand "island-darwin-bundle"
      {
        nativeBuildInputs = [
          pkgs.darwin.cctools
          pkgs.darwin.sigtool
          pkgs.gnutar
          pkgs.xz
        ];
        meta.mainProgram = "island";
      }
      ''
        set -euo pipefail
        root=$PWD/payload
        mkdir -p "$root/bin" "$root/lib" "$out/bin"
        cp ${server}/bin/island "$root/bin/island"
        chmod u+w "$root/bin/island"
        declare -A seen=()
        queue=("$root/bin/island")
        while [ "''${#queue[@]}" -gt 0 ]; do
          object=''${queue[0]}
          queue=("''${queue[@]:1}")
          listing=$(otool -L "$object")
          for dependency in $(printf '%s\n' "$listing" | tail -n +2 | awk '{print $1}'); do
            case $dependency in
            /usr/lib/* | /System/* | @loader_path/* | @executable_path/*) continue ;;
            /nix/store/*) ;;
            *)
              echo "$object needs $dependency, which the bundle cannot carry" >&2
              exit 1
              ;;
            esac
            name=$(basename "$dependency")
            if [ "$object" = "$root/bin/island" ]; then
              install_name_tool -change "$dependency" "@executable_path/../lib/$name" "$object"
            else
              install_name_tool -change "$dependency" "@loader_path/$name" "$object"
            fi
            if [ -z "''${seen[$name]:-}" ]; then
              seen[$name]=1
              cp -L "$dependency" "$root/lib/$name"
              chmod u+w "$root/lib/$name"
              install_name_tool -id "@loader_path/$name" "$root/lib/$name"
              queue+=("$root/lib/$name")
            fi
          done
        done
        for object in "$root"/bin/* "$root"/lib/*; do
          codesign --force --sign - "$object"
        done
        tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -C "$root" -cf - . | xz -9 -T1 > payload.tar.xz
        hash=$(sha256sum payload.tar.xz | cut -c1-32)
        fill() {
          substitute ${./bundle-darwin-launcher.sh} launcher \
            --subst-var-by hash "$hash" \
            --subst-var-by program island \
            --subst-var-by offset "$1"
        }
        fill 0000000000
        offset=$(printf '%010d' $(($(stat -c %s launcher) + 1)))
        fill "$offset"
        cat launcher payload.tar.xz > "$out/bin/island"
        chmod 755 "$out/bin/island"
        ls "$root/lib" > "$out/libraries"
      '';

  release = pkgs.runCommandLocal "island-release-${system}" { } ''
    mkdir -p "$out"
    cp ${bundle}/bin/island "$out/island-${system}"
    cd "$out"
    sha256sum * > SHA256SUMS
  '';
in
{
  flake.packages = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    island-bundle = bundle;
    inherit release;
  };
}
