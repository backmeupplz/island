set -euo pipefail

app_id=org.purplenoodlesoop.island
tunnel_id=org.purplenoodlesoop.island.tunnel.system
profiles="${ISLAND_PROFILES:-${XDG_CONFIG_HOME:-$HOME/.config}/island/macos}"
app_profile="${ISLAND_APP_PROFILE:-$profiles/app.provisionprofile}"
tunnel_profile="${ISLAND_TUNNEL_PROFILE:-$profiles/tunnel.provisionprofile}"
team="${ISLAND_DEVELOPMENT_TEAM:-}"
notary="${ISLAND_NOTARY_PROFILE:-}"

profile_value() {
  /usr/bin/security cms -D -i "$1" 2>/dev/null | /usr/bin/plutil -extract "$2" raw -o - - 2>/dev/null
}

profile_has() {
  /usr/bin/security cms -D -i "$1" 2>/dev/null | /usr/bin/plutil -extract "$2" xml1 -o - - 2>/dev/null | grep -q "<string>$3</string>"
}

check_profile() {
  local path="$1" bundle="$2" what="$3" wanted="$4"
  if [ ! -f "$path" ]; then
    missing+=("the Developer ID provisioning profile for $what ($bundle) at $path")
    return
  fi
  if ! /usr/bin/security cms -D -i "$path" >/dev/null 2>&1; then
    missing+=("a readable provisioning profile at $path: it does not decode")
    return
  fi
  if [ "$(profile_value "$path" Entitlements.com\\.apple\\.application-identifier)" != "$team.$bundle" ]; then
    missing+=("a profile for $team.$bundle at $path: it is for $(profile_value "$path" Entitlements.com\\.apple\\.application-identifier)")
  fi
  if [ "$(profile_value "$path" ProvisionsAllDevices)" != "true" ]; then
    missing+=("a Developer ID profile at $path: it is a development profile limited to listed Macs")
  fi
  local expires
  expires="$(profile_value "$path" ExpirationDate)"
  if [ -n "$expires" ] && [ "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \> "$expires" ]; then
    missing+=("a current profile at $path: it expired on $expires")
  fi
  if ! profile_has "$path" Entitlements.com\\.apple\\.developer\\.networking\\.networkextension packet-tunnel-provider-systemextension; then
    missing+=("the Network Extensions capability on $bundle in the profile at $path: it lacks packet-tunnel-provider-systemextension")
  fi
  if [ "$wanted" = install ] && [ "$(profile_value "$path" Entitlements.com\\.apple\\.developer\\.system-extension\\.install)" != "true" ]; then
    missing+=("the System Extension capability on $bundle in the profile at $path: it lacks com.apple.developer.system-extension.install")
  fi
}

check() {
  missing=()
  if ! /usr/bin/xcodebuild -version >/dev/null 2>&1; then
    missing+=("Xcode: /usr/bin/xcodebuild does not answer; install Xcode and point xcode-select at it")
  fi
  if [ -z "$team" ]; then
    missing+=("ISLAND_DEVELOPMENT_TEAM: set it to your ten-character Apple team ID")
  else
    if ! /usr/bin/security find-identity -v -p codesigning | grep -q "\"Developer ID Application: .* ($team)\""; then
      missing+=("a \"Developer ID Application\" certificate for team $team in the login keychain")
    fi
    check_profile "$app_profile" "$app_id" "the app" install
    check_profile "$tunnel_profile" "$tunnel_id" "the tunnel" tunnel
  fi
  if [ -z "$notary" ]; then
    missing+=("ISLAND_NOTARY_PROFILE: set it to the name given to xcrun notarytool store-credentials")
  elif ! /usr/bin/xcrun notarytool history --keychain-profile "$notary" >/dev/null 2>&1; then
    missing+=("notarization credentials: xcrun notarytool cannot use the keychain profile \"$notary\"")
  fi
  if [ "${#missing[@]}" -gt 0 ]; then
    printf '%s\n' "macos-release stops before building. Missing:" >&2
    printf '  - %s\n' "${missing[@]}" >&2
    printf '%s\n' "The README's macOS release section lists the one-time steps." >&2
    exit 1
  fi
}

identity() {
  /usr/bin/security find-identity -v -p codesigning | grep "\"Developer ID Application: .* ($team)\"" | head -1 | awk '{print $2}'
}

entitlements() {
  local source="$1" bundle="$2" out="$3"
  sed -e "s/\$(AppIdentifierPrefix)/$team./g" \
    -e "s/\$(TeamIdentifierPrefix)/$team./g" \
    -e "s|<string>packet-tunnel-provider</string>|<string>packet-tunnel-provider-systemextension</string>|" \
    "$source" >"$out"
  /usr/bin/plutil -insert com\\.apple\\.application-identifier -string "$team.$bundle" "$out"
  /usr/bin/plutil -insert com\\.apple\\.developer\\.team-identifier -string "$team" "$out"
  /usr/bin/plutil -remove com\\.apple\\.security\\.cs\\.allow-jit "$out" 2>/dev/null || true
  if grep -qF -e "\$(" "$out"; then
    printf '%s\n' "macos-release: $source has a build setting it cannot fill" >&2
    exit 1
  fi
}

notarize() {
  local file="$1" result
  printf '%s\n' "macos-release: notarizing $(basename "$file")" >&2
  result="$(/usr/bin/xcrun notarytool submit "$file" --keychain-profile "$notary" --wait --output-format plist)"
  if [ "$(printf '%s' "$result" | /usr/bin/plutil -extract status raw -o - -)" != "Accepted" ]; then
    printf '%s\n' "macos-release: Apple did not accept $(basename "$file"):" >&2
    /usr/bin/xcrun notarytool log "$(printf '%s' "$result" | /usr/bin/plutil -extract id raw -o - -)" --keychain-profile "$notary" >&2 || true
    exit 1
  fi
}

package() {
  local built="$1" work="$2" out="$3" sign
  sign="$(identity)"
  rm -rf "$work"
  mkdir -p "$work/disk"
  local app="$work/disk/island.app"
  /usr/bin/ditto "$built" "$app"
  local tunnel="$app/Contents/Library/SystemExtensions/$tunnel_id.systemextension"
  if [ ! -d "$tunnel" ]; then
    printf '%s\n' "macos-release: the build has no $tunnel_id.systemextension" >&2
    exit 1
  fi
  local macos
  macos="$(git rev-parse --show-toplevel)/mobile/macos"
  entitlements "$macos/Runner/Release.entitlements" "$app_id" "$work/app.entitlements"
  entitlements "$macos/IslandTunnel/IslandTunnel.entitlements" "$tunnel_id" "$work/tunnel.entitlements"
  cp "$app_profile" "$app/Contents/embedded.provisionprofile"
  cp "$tunnel_profile" "$tunnel/Contents/embedded.provisionprofile"
  local signed=(/usr/bin/codesign --force --timestamp --options runtime --sign "$sign")
  find "$app/Contents/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 |
    while IFS= read -r -d '' nested; do
      "${signed[@]}" "$nested"
    done
  "${signed[@]}" --entitlements "$work/tunnel.entitlements" "$tunnel"
  "${signed[@]}" --entitlements "$work/app.entitlements" "$app"
  /usr/bin/codesign --verify --strict --deep --verbose=2 "$app"
  /usr/bin/ditto -c -k --keepParent "$app" "$work/island.zip"
  notarize "$work/island.zip"
  /usr/bin/xcrun stapler staple "$app"
  ln -s /Applications "$work/disk/Applications"
  rm -f "$out"
  /usr/bin/hdiutil create -volname island -srcfolder "$work/disk" -fs HFS+ -format UDZO -ov "$out" >/dev/null
  /usr/bin/codesign --force --timestamp --sign "$sign" "$out"
  notarize "$out"
  /usr/bin/xcrun stapler staple "$out"
  /usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=2 "$out"
  /usr/sbin/spctl --assess --type execute --verbose=2 "$app"
  printf '%s\n' "$out"
}

case "${1:-}" in
  check) check ;;
  package) package "$2" "$3" "$4" ;;
  *)
    printf '%s\n' "usage: macos-release.sh check | package <app> <work> <dmg>" >&2
    exit 2
    ;;
esac
