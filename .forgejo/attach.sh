# Attaches the files it is given to the Forgejo release of $TAG, which it makes
# when missing; for .forgejo/workflows/pi-release.yml, with a token in $TOKEN.
set -euo pipefail
api="$GITHUB_SERVER_URL/api/v1/repos/$GITHUB_REPOSITORY"
auth="Authorization: token $TOKEN"
id=$(curl -fsS -H "$auth" "$api/releases/tags/$TAG" | jq -r .id) || id=
if [ -z "$id" ]; then
  body=$(jq -n --arg tag "$TAG" '{tag_name: $tag, name: ("Private Island " + ($tag | ltrimstr("pi-")))}')
  id=$(curl -fsS -X POST -H "$auth" -H 'Content-Type: application/json' -d "$body" "$api/releases" | jq -r .id)
fi
# A re-run replaces what an earlier run attached under the same names.
assets=$(curl -fsS -H "$auth" "$api/releases/$id/assets")
for file in "$@"; do
  name=${file##*/}
  old_ids=$(printf '%s' "$assets" | jq -r --arg name "$name" '.[] | select(.name == $name) | .id')
  for old in $old_ids; do
    curl -fsS -X DELETE -H "$auth" "$api/releases/$id/assets/$old"
  done
  curl -fsS -X POST -H "$auth" -F "attachment=@$file" "$api/releases/$id/assets?name=$name" > /dev/null
done
