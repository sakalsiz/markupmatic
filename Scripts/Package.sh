#!/bin/bash
# Invoked by make package (local preview) or make notarize (Developer ID).
set -euo pipefail
source Scripts/Sparkle.sh

version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid app version" >&2; exit 1; }
case $1 in
  package)
    release="$version-preview"
    ;;
  notarize)
    release=$version
    : "${DEVELOPER_ID:?Set DEVELOPER_ID to the full Developer ID Application identity}"
    : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool Keychain profile name}"
    if [[ $DEVELOPER_ID != "Developer ID Application: "* ]] ||
       ! security find-identity -v -p codesigning | grep -F "\"$DEVELOPER_ID\"" >/dev/null; then
      echo "A matching Developer ID Application certificate and private key are required." >&2
      exit 1
    fi
    ;;
  *) echo "Use make package or make notarize" >&2; exit 2 ;;
esac

name="MarkupMatic-$release-arm64"
output=".build/dist/$release"
mkdir -p .build
work=$(mktemp -d .build/package.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
app="$work/image/MarkupMatic.app"
dmg="$work/$name.dmg"
zip="$work/$name.zip"
sdk="$PWD/$work/sdk"
extract_sparkle "$sdk"

verify_app() {
  local binary="$1/Contents/MacOS/MarkupMatic"
  codesign --verify --strict --verbose "$1"
  [[ $(lipo -archs "$binary") == arm64 ]] || { echo "Expected arm64 only" >&2; exit 1; }
  if LC_ALL=C grep -aqF '/Users/' "$binary"; then
    echo "Unexpected local path in packaged executable" >&2
    exit 1
  fi
  cmp "$1/Contents/Info.plist" "${2:-Resources/Info.plist}"
  verify_sparkle "$1" "$sdk"
  cmp "$1/Contents/Resources/LICENSE" LICENSE
  cmp "$1/Contents/Resources/PrivacyInfo.xcprivacy" Resources/PrivacyInfo.xcprivacy
  cmp "$1/Contents/Resources/AppIcon.icns" "$icon"
}

# A release runner receives the verified preview, without a Swift checkout.
# Reassemble an allowlist of files. Never execute code from the preview.
if [[ $# == 2 ]]; then
  icon="$2/Contents/Resources/AppIcon.icns"
  verify_app "$2"
  executable="$2/Contents/MacOS/MarkupMatic"
else
  icon=.build/AppIcon.icns
  args=(-c release --arch arm64 --product MarkupMatic --scratch-path .build/distribution
        -Xswiftc -DMARKUPMATIC_GITHUB -Xswiftc -F -Xswiftc "$sdk"
        -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
  swift build "${args[@]}"
  bin=$(swift build "${args[@]}" --show-bin-path)
  executable="$bin/MarkupMatic"
fi
make bundle APP="$app" EXECUTABLE="$executable" ICON="$icon"
if [[ $# != 2 ]]; then
  # Strip local debug paths only from the distribution copy.
  xcrun strip -S -x "$app/Contents/MacOS/MarkupMatic"
fi
ln -s /Applications "$work/image/Applications"

# In Actions, only these fixed progress messages go to the public job log.
progress() {
  if [[ ${RELEASE_PROGRESS_FD:-} == 3 ]]; then echo "$1" >&3; fi
}

info=Resources/Info.plist
if [[ $1 == notarize ]]; then
  info="$work/Info.plist"
  xcrun swift Scripts/UpdateFeed.swift configure "$info"
  install -m 644 "$info" "$app/Contents/Info.plist"
  embed_sparkle "$sdk" "$app" "$DEVELOPER_ID"
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$app"
else
  echo "Local preview only. No Developer ID signature or Apple notarization."
  embed_sparkle "$sdk" "$app" -
  codesign --force --options runtime --sign - "$app"
fi
verify_app "$app" "$info"
echo "Verified the app and embedded updater. Creating the disk image."

# Use the modern diskutil command where available, and support older macOS hosts.
if diskutil image create from --help 2>&1 | grep -F -- '--volumeName' >/dev/null; then
  diskutil image create from --format UDZO --volumeName MarkupMatic "$work/image" "$dmg"
else
  hdiutil create -format UDZO -volname MarkupMatic -srcfolder "$work/image" "$dmg"
fi

if [[ $1 == notarize ]]; then
  codesign --timestamp --sign "$DEVELOPER_ID" "$dmg"
  codesign --verify --strict "$dmg"
  # Apple creates tickets for both the disk image and the app inside it.
  report="$work/notary.plist"
  auth=(--keychain-profile "$NOTARY_PROFILE")
  if [[ -n ${NOTARY_KEYCHAIN:-} ]]; then auth+=(--keychain "$NOTARY_KEYCHAIN"); fi
  progress "Signatures verified. Submitting the DMG to Apple."
  xcrun notarytool submit "$dmg" "${auth[@]}" --wait \
    --output-format plist > "$report" || { cat "$report" >&2; exit 1; }
  plutil -p "$report"
  [[ $(plutil -extract status raw "$report") == Accepted ]] || exit 1
  progress "Apple accepted the build. Stapling both tickets."
  for item in "$dmg" "$app"; do
    xcrun stapler staple "$item"
    xcrun stapler validate "$item"
  done
  syspolicy_check distribution "$app"
  spctl --assess --type open --context context:primary-signature "$dmg"
fi

# A ZIP cannot itself be stapled. Archive the app after applying its ticket.
hdiutil verify -quiet "$dmg"
ditto -c -k --norsrc --keepParent "$app" "$zip"
ditto -x -k "$zip" "$work/extracted"
verify_app "$work/extracted/MarkupMatic.app" "$info"
if [[ $1 == notarize ]]; then
  xcrun stapler validate "$work/extracted/MarkupMatic.app"
  spctl --assess --type execute "$work/extracted/MarkupMatic.app"
fi

# Inspect the actual read-only image without opening a Finder window.
(
  mount="$work/mounted"
  mkdir "$mount"
  hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg"
  trap 'hdiutil detach -quiet "$mount"' EXIT
  [[ $(readlink "$mount/Applications") == /Applications ]]
  verify_app "$mount/MarkupMatic.app" "$info"
  if [[ $1 == notarize ]]; then spctl --assess --type execute "$mount/MarkupMatic.app"; fi
  cmp "$mount/MarkupMatic.app/Contents/MacOS/MarkupMatic" \
      "$work/extracted/MarkupMatic.app/Contents/MacOS/MarkupMatic"
)

(
  cd "$work"
  shasum -a 256 "$name.dmg" "$name.zip" > SHA256SUMS.txt
  shasum -a 256 -c SHA256SUMS.txt
)
mkdir -p "$output"
mv "$dmg" "$zip" "$work/SHA256SUMS.txt" "$output/"
if [[ $1 == notarize && $# == 1 ]]; then
  # Actions signs the feed in its own step, isolated from Apple credentials.
  xcrun swift Scripts/UpdateFeed.swift sign "$output" "$sdk/bin/sign_update"
fi
echo "Packages ready in $output"
