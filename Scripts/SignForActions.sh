#!/bin/bash
# Only the manually approved release step supplies these environment secrets.
set +x
set -euo pipefail
umask 077
[[ ${GITHUB_EVENT_NAME:-} == workflow_dispatch && ${GITHUB_REF:-} == refs/heads/main &&
   ${RUNNER_ENVIRONMENT:-} == github-hosted ]] || { echo "Expected a hosted release job on main." >&2; exit 1; }
: "${RUNNER_TEMP:?}" "${SIGNING_P12_BASE64:?}" "${SIGNING_P12_PASSWORD:?}"
: "${NOTARY_KEY_BASE64:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"
dir=$(mktemp -d "$RUNNER_TEMP/signing.XXXXXXXX")
keychain="$dir/release.keychain-db"
log="$dir/private.log"
previous=()
while IFS= read -r path; do
  previous+=("$path")
done < <(security list-keychains -d user | sed -E 's/^[[:space:]]*"//;s/"$//')
[[ ${#previous[@]} -gt 0 ]] || exit 1

cleanup() {
  local result=$?
  trap - EXIT
  if [[ -e $keychain ]]; then
    security list-keychains -d user -s "${previous[@]}" >>"$log" 2>&1 || result=1
    security delete-keychain "$keychain" >>"$log" 2>&1 || result=1
  fi
  rm -rf "$dir"
  exit "$result"
}
trap cleanup EXIT

# Apple tools may print the signing identity or account metadata on failure.
# Keep their diagnostics on this ephemeral runner and report only the failed stage.
stage="creating the temporary signing keychain"
trap 'echo "::error::Failed while $stage. Private diagnostics were withheld." >&2' ERR
password=$(openssl rand -hex 32)
printf '%s' "$SIGNING_P12_BASE64" | base64 -D > "$dir/identity.p12"
printf '%s' "$NOTARY_KEY_BASE64" | base64 -D > "$dir/notary.p8"
unset SIGNING_P12_BASE64 NOTARY_KEY_BASE64
security create-keychain -p "$password" "$keychain" >"$log" 2>&1
security set-keychain-settings -lut 21600 "$keychain" >>"$log" 2>&1
security unlock-keychain -p "$password" "$keychain" >>"$log" 2>&1
security list-keychains -d user -s "$keychain" >>"$log" 2>&1

stage="importing the Developer ID identity and intermediate"
security import "$dir/identity.p12" -k "$keychain" -P "$SIGNING_P12_PASSWORD" \
  -T /usr/bin/codesign -f pkcs12 >>"$log" 2>&1
unset SIGNING_P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >>"$log" 2>&1
unset password
DEVELOPER_ID=$(security find-identity -v -p codesigning "$keychain" 2>>"$log" |
  awk -F'"' '/"Developer ID Application: / { print $2; n++ } END { exit(n != 1) }')
export DEVELOPER_ID
export NOTARY_KEYCHAIN="$keychain" NOTARY_PROFILE=release

stage="validating Apple notarization credentials"
xcrun notarytool store-credentials "$NOTARY_PROFILE" --keychain "$keychain" \
  --key "$dir/notary.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --validate >>"$log" 2>&1
unset NOTARY_KEY_ID NOTARY_ISSUER_ID
rm -f "$dir/identity.p12" "$dir/notary.p8"

umask 022
export RELEASE_PROGRESS_FD=3
stage="signing, notarizing or verifying the release"
echo "Signing the tested build and waiting for Apple."
# Package.sh writes only fixed, nonidentifying progress messages to descriptor 3.
bash Scripts/Package.sh notarize "$RUNNER_TEMP/candidate/MarkupMatic.app" 3>&1 >>"$log" 2>&1
echo "Notarization, staple validation and Gatekeeper checks passed."
