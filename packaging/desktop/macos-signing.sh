#!/usr/bin/env bash
# Make the Developer ID identity and the notarization key available to `tauri build` on a
# macOS release runner. Release packages are always signed and notarized: a missing secret
# fails the build instead of falling back to an ad-hoc signature.
#
# Needs (environment desktop-release): APPLE_CERTIFICATE (base64 .p12 with the Developer ID
# Application certificate and its private key), APPLE_CERTIFICATE_PASSWORD,
# APPLE_SIGNING_IDENTITY, APPLE_API_KEY (key id), APPLE_API_ISSUER, APPLE_API_PRIVATE_KEY
# (the .p8 text). Writes APPLE_API_KEY_PATH to $GITHUB_ENV; the build step passes
# APPLE_SIGNING_IDENTITY, APPLE_API_KEY, APPLE_API_ISSUER and APPLE_API_KEY_PATH to Tauri,
# which signs the app (the bundled host included) and notarizes and staples it.
set -euo pipefail

for name in APPLE_CERTIFICATE APPLE_CERTIFICATE_PASSWORD APPLE_SIGNING_IDENTITY APPLE_API_KEY APPLE_API_ISSUER APPLE_API_PRIVATE_KEY; do
  if [ -z "${!name:-}" ]; then echo "::error::$name is not set; macOS packages are only built signed and notarized."; exit 1; fi
done

work="$RUNNER_TEMP/macos-signing"
mkdir -p "$work"
chmod 700 "$work"
keychain="$work/signing.keychain-db"
password="$(openssl rand -hex 24)"

security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"

printf '%s' "$APPLE_CERTIFICATE" | base64 --decode > "$work/certificate.p12"
security import "$work/certificate.p12" -k "$keychain" -P "$APPLE_CERTIFICATE_PASSWORD" -f pkcs12 -T /usr/bin/codesign -T /usr/bin/security
rm -f "$work/certificate.p12"

# The .p12 carries the leaf only. Apple's Developer ID G2 intermediate completes the chain;
# an intermediate grants nothing by itself, and the identity check below fails unless the
# whole chain reaches a root the system trusts.
curl -fsSL --retry 3 https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer -o "$work/DeveloperIDG2CA.cer"
security import "$work/DeveloperIDG2CA.cer" -k "$keychain"

security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" > /dev/null
existing=$(security list-keychains -d user | tr -d '"')
# shellcheck disable=SC2086
security list-keychains -d user -s "$keychain" $existing

# A valid identity (-v) means the certificate, its key and a trusted chain are all there.
if ! security find-identity -v -p codesigning "$keychain" | grep -qF "\"$APPLE_SIGNING_IDENTITY\""; then
  security find-identity -v -p codesigning "$keychain"
  echo "::error::The signing identity is not valid in the build keychain."
  exit 1
fi

printf '%s\n' "$APPLE_API_PRIVATE_KEY" > "$work/AuthKey.p8"
chmod 600 "$work/AuthKey.p8"
echo "APPLE_API_KEY_PATH=$work/AuthKey.p8" >> "$GITHUB_ENV"
echo "Signing identity ready: $APPLE_SIGNING_IDENTITY"
