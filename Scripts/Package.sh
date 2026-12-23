#!/bin/bash
# Invoked by make package (offline preview) or make notarize (Developer ID).
set -euo pipefail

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
work=$(mktemp -d .build/package.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
app="$work/image/MarkupMatic.app"
dmg="$work/$name.dmg"
zip="$work/$name.zip"

# Keep the running app untouched. Always target Apple silicon, even on a cross-build.
args=(-c release --arch arm64 --product MarkupMatic --scratch-path .build/distribution)
swift build "${args[@]}"
bin=$(swift build "${args[@]}" --show-bin-path)
make bundle APP="$app" EXECUTABLE="$bin/MarkupMatic"
# SwiftPM's release binary still carries debug records with absolute build paths.
# Keep the original executable and dSYM for debugging, and strip only this copy.
xcrun strip -S -x "$app/Contents/MacOS/MarkupMatic"
ln -s /Applications "$work/image/Applications"

verify_app() {
  local binary="$1/Contents/MacOS/MarkupMatic"
  codesign --verify --strict --verbose "$1"
  [[ $(lipo -archs "$binary") == arm64 ]] || { echo "Expected arm64 only" >&2; exit 1; }
  if LC_ALL=C grep -aqF '/Users/' "$binary"; then
    echo "Unexpected local path in packaged executable" >&2
    exit 1
  fi
  cmp "$1/Contents/Info.plist" Resources/Info.plist
  cmp "$1/Contents/Resources/LICENSE" LICENSE
  cmp "$1/Contents/Resources/AppIcon.icns" .build/AppIcon.icns
}

if [[ $1 == notarize ]]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$app"
else
  echo "Local preview only. No Developer ID signature or Apple notarization."
  codesign --force --options runtime --sign - "$app"
fi
verify_app "$app"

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
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait \
    --output-format plist > "$report" || { cat "$report" >&2; exit 1; }
  plutil -p "$report"
  [[ $(plutil -extract status raw "$report") == Accepted ]] || exit 1
  for item in "$dmg" "$app"; do
    xcrun stapler staple "$item"
    xcrun stapler validate "$item"
  done
  syspolicy_check distribution "$app"
fi

# A ZIP cannot itself be stapled. Archive the app after applying its ticket.
hdiutil verify -quiet "$dmg"
ditto -c -k --norsrc --keepParent "$app" "$zip"
ditto -x -k "$zip" "$work/extracted"
verify_app "$work/extracted/MarkupMatic.app"
if [[ $1 == notarize ]]; then
  xcrun stapler validate "$work/extracted/MarkupMatic.app"
fi

# Inspect the actual read-only image without opening a Finder window.
(
  mount="$work/mounted"
  mkdir "$mount"
  hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg"
  trap 'hdiutil detach -quiet "$mount"' EXIT
  [[ $(readlink "$mount/Applications") == /Applications ]]
  verify_app "$mount/MarkupMatic.app"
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
echo "Packages ready in $output"
