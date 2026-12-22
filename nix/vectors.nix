{ pkgs, protocol, ... }:
let
  inherit (pkgs.lib.fileset) toSource unions;

  tests =
    fileset:
    toSource {
      root = ../.;
      inherit fileset;
    };

  # The iOS follower is held to the vectors on its own, so a gap in it shows
  # even when another suite holds the vector. It never enrols, seals, reads a
  # recovery phrase or carries a network in an invitation.
  followed = "del(.keys.enrolledEdge, .sealing, .recoveryPhrase, .networkDescriptor.digest, .networkDescriptor.invitation)";
in
{
  flake.output.checks.vectors-check =
    pkgs.runCommandLocal "vectors-check" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        missing=0
        held() {
          while IFS= read -r value; do
            if ! grep -rqF -- "$value" "$2"; then
              echo "$1 holds the protocol's vector: $value" >&2
              missing=1
            fi
          done < <(jq -r "$3"' | [paths(type == "string") as $path | select($path[-1] != "about") | getpath($path)] | .[] | select(length >= 16)' ${protocol.lib.vectors})
        }
        held "no test" ${
          tests (unions [
            ../backend/core/test
            ../backend/server/test
            ../mobile/test
          ])
        } .
        held "no test of the iOS follower" ${
          tests (
            pkgs.lib.fileset.fileFilter (
              file: pkgs.lib.hasSuffix "_test.go" file.name
            ) ../mobile/ios/WireGuardGo/follow
          )
        } '${followed}'
        [ "$missing" = 0 ]
        touch $out
      '';
}
