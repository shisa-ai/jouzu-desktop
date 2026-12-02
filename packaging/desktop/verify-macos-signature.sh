#!/usr/bin/env bash
# Usage: verify-macos-signature.sh <app or dmg>...
# Every app a release ships, and the app inside every dmg: signed by the Developer ID
# identity (bundled host included), with the hardened runtime, notarized with the ticket
# stapled, and accepted by Gatekeeper.
set -euo pipefail
: "${APPLE_SIGNING_IDENTITY:?APPLE_SIGNING_IDENTITY is not set}"

verify_app() {
  local app="$1" details
  echo "Verifying $app"
  codesign --verify --deep --strict --verbose=2 "$app" || { echo "::error::$app has an invalid signature"; exit 1; }
  details=$(codesign -dv --verbose=4 "$app" 2>&1)
  echo "$details" | grep -E '^(Authority|TeamIdentifier|Runtime Version|CodeDirectory)' || true
  echo "$details" | grep -qxF "Authority=$APPLE_SIGNING_IDENTITY" || { echo "::error::$app is not signed by $APPLE_SIGNING_IDENTITY"; exit 1; }
  echo "$details" | grep -q '^CodeDirectory .*flags=.*(runtime)' || { echo "::error::$app is not signed with the hardened runtime notarization needs"; exit 1; }
  xcrun stapler validate "$app" || { echo "::error::$app has no stapled notarization ticket"; exit 1; }
  local assessment
  assessment=$(spctl --assess --type execute --verbose=4 "$app" 2>&1) || { echo "$assessment"; echo "::error::Gatekeeper rejects $app"; exit 1; }
  echo "$assessment"
  echo "$assessment" | grep -q 'source=Notarized Developer ID' || { echo "::error::Gatekeeper does not accept $app as notarized"; exit 1; }
}

for target in "$@"; do
  case "$target" in
    *.app) verify_app "$target" ;;
    *.dmg)
      mount=$(mktemp -d)
      hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$target" > /dev/null
      trap 'hdiutil detach "$mount" > /dev/null || true' EXIT
      apps=( "$mount"/*.app )
      if [ "${#apps[@]}" -ne 1 ] || [ ! -d "${apps[0]}" ]; then echo "::error::Expected one app in $target"; exit 1; fi
      verify_app "${apps[0]}"
      hdiutil detach "$mount" > /dev/null
      trap - EXIT
      ;;
    *) echo "::error::Not an app or dmg: $target"; exit 1 ;;
  esac
done
