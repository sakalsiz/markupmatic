#!/bin/bash
# Local Mac App Store packaging. This target never uploads or publishes.
set -euo pipefail
umask 022
: "${APP_STORE_PROFILE:?Set APP_STORE_PROFILE to your local Mac App Store Connect provisioning profile}"
[[ -f $APP_STORE_PROFILE ]] || { echo "Missing provisioning profile." >&2; exit 1; }
: "${APP_STORE_TEAM_ID:?Set APP_STORE_TEAM_ID to your Apple developer team in the local shell}"
[[ $APP_STORE_TEAM_ID =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid team ID." >&2; exit 1; }

# Select one valid identity of each kind for the requested team.
identity() {
  security find-identity -v "$@" | awk -F'"' -v team="$APP_STORE_TEAM_ID" -v kind="$kind" '
    $2 ~ kind && index($2, "(" team ")") { print $2; count++ }
    END { if (count != 1) exit 1 }'
}
appIdentity=$(kind='^(Apple Distribution|3rd Party Mac Developer Application):' identity -p codesigning) ||
  { echo "Expected one valid Apple Distribution identity." >&2; exit 1; }
installerIdentity=$(kind='^(3rd Party Mac Developer Installer|Mac Installer Distribution):' identity) ||
  { echo "Expected one valid Mac Installer Distribution identity." >&2; exit 1; }

version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
build=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $build =~ ^[0-9]+$ && $minimum =~ ^[0-9]+\.[0-9]+$ ]]
work=$(mktemp -d .build/store.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
out=".build/appstore/$version/$build"
name="MarkupMatic-$version-$build-arm64"
app="$work/MarkupMatic.app"
pkg="$work/$name.pkg"
sdk=$(xcrun --sdk macosx --show-sdk-path)
sdkVersion=$(xcrun --sdk macosx --show-sdk-version)

# Use the installed macOS SDK and preserve a matching dSYM for symbolication.
(
  # -g can produce intermediate Swift module files in the current directory.
  sourceDir="$PWD/Sources/MarkupMatic"
  cd "$work"
  xcrun swiftc -parse-as-library -module-name MarkupMatic -swift-version 5 -O -g -D MARKUPMATIC_APP_STORE \
    -whole-module-optimization -sdk "$sdk" -target "arm64-apple-macos$minimum" \
    "$sourceDir"/*.swift -o MarkupMatic
)
[[ -d $work/MarkupMatic.dSYM ]] || xcrun dsymutil "$work/MarkupMatic" -o "$work/MarkupMatic.dSYM"
make bundle APP="$app" EXECUTABLE="$work/MarkupMatic"
bin="$app/Contents/MacOS/MarkupMatic"
xcrun strip -S -x "$bin"
chmod 755 "$bin"
[[ $(lipo -archs "$bin") == arm64 ]]
if [[ -d "$app/Contents/Frameworks/Sparkle.framework" ]] || otool -L "$bin" | grep -q 'Sparkle.framework'; then
  echo "Unexpected direct updater in the Mac App Store build." >&2
  exit 1
fi
if LC_ALL=C grep -aqF '/Users/' "$bin"; then echo "Unexpected local path." >&2; exit 1; fi

# Compile the same icon artwork as the direct download into a Mac asset catalog.
catalog="$work/Assets.xcassets"
mkdir "$catalog"
cp -R .build/AppIcon.iconset "$catalog/AppIcon.appiconset"
python3 - "$catalog" <<'PY'
from pathlib import Path
import json, sys
root = Path(sys.argv[1])
info = {"version": 1, "author": "xcode"}
(root / "Contents.json").write_text(json.dumps({"info": info}))
images = []
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        dimension = f"{size}x{size}"
        filename = "icon_" + dimension + ("@2x" if scale == 2 else "") + ".png"
        images.append(dict(idiom="mac", size=dimension, scale=f"{scale}x", filename=filename))
(root / "AppIcon.appiconset/Contents.json").write_text(json.dumps(dict(images=images, info=info)))
PY
xcrun actool "$catalog" --compile "$app/Contents/Resources" --platform macosx \
  --target-device mac --minimum-deployment-target "$minimum" --app-icon AppIcon \
  --output-partial-info-plist "$work/icons.plist" --output-format human-readable-text
python3 - "$app/Contents/Info.plist" "$work/icons.plist" "$sdkVersion" <<'PY'
import plistlib, subprocess, sys
from pathlib import Path
info, partial = [Path(arg) for arg in sys.argv[1:3]]
values = plistlib.loads(info.read_bytes())
values.update(plistlib.loads(partial.read_bytes()))
values.update(CFBundleSupportedPlatforms=["MacOSX"], DTPlatformName="macosx",
              DTSDKName="macosx" + sys.argv[3], DTPlatformVersion=sys.argv[3])
info.write_bytes(plistlib.dumps(values))
PY
plutil -lint "$app/Contents/Info.plist" "$app/Contents/Resources/PrivacyInfo.xcprivacy"
test -s "$app/Contents/Resources/AppIcon.icns"
test -s "$app/Contents/Resources/Assets.car"

# Read the distribution profile only in this isolated, local build. Keep its
# identifiers out of source control and include only the entitlements we use.
profile="$app/Contents/embedded.provisionprofile"
install -m 644 "$APP_STORE_PROFILE" "$profile"
security cms -D -i "$profile" -o "$work/profile.plist"
python3 - "$work/profile.plist" "$work/entitlements.plist" "$appIdentity" <<'PY'
import datetime, hashlib, os, plistlib, subprocess, sys
from pathlib import Path

profile = plistlib.loads(Path(sys.argv[1]).read_bytes())
info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
team = os.environ["APP_STORE_TEAM_ID"]
identifier = team + "." + info["CFBundleIdentifier"]
allowed = profile["Entitlements"]
if ("OSX" not in profile["Platform"] or profile["TeamIdentifier"] != [team]
        or allowed.get("com.apple.application-identifier") != identifier
        or allowed.get("com.apple.developer.team-identifier") != team
        or "ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices")
        or allowed.get("com.apple.security.get-task-allow") or allowed.get("get-task-allow")
        or profile["ExpirationDate"].replace(tzinfo=datetime.timezone.utc)
        <= datetime.datetime.now(datetime.timezone.utc)):
    raise SystemExit("Expected an unexpired Mac App Store profile for this team and app.")
identities = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"], text=True)
fingerprints = [hashlib.sha1(cert).hexdigest().upper() for cert in profile["DeveloperCertificates"]]
if not any(fp in line and f'"{sys.argv[3]}"' in line
           for fp in fingerprints for line in identities.splitlines()):
    raise SystemExit("The profile does not authorize this signing identity.")
entitlements = plistlib.loads(Path("Resources/AppStore.entitlements").read_bytes())
entitlements["com.apple.application-identifier"] = identifier
entitlements["com.apple.developer.team-identifier"] = team
Path(sys.argv[2]).write_bytes(plistlib.dumps(entitlements))
PY
codesign --force --sign "$appIdentity" --options runtime --timestamp \
  --entitlements "$work/entitlements.plist" --generate-entitlement-der "$app"
codesign --verify --strict "$app"
codesign -d --entitlements - --xml "$app" 2>/dev/null > "$work/signed.plist"
python3 - "$work/signed.plist" "$work/entitlements.plist" <<'PY'
import sys, plistlib
from pathlib import Path
if plistlib.loads(Path(sys.argv[1]).read_bytes()) != plistlib.loads(Path(sys.argv[2]).read_bytes()):
    raise SystemExit("Signed entitlements do not match the sandbox configuration.")
PY

productbuild --component "$app" /Applications --sign "$installerIdentity" "$pkg" > "$work/productbuild.log"
pkgutil --check-signature "$pkg" > "$work/installer.log"
grep -F "$installerIdentity" "$work/installer.log" >/dev/null
pkgutil --expand-full "$pkg" "$work/expanded"
payload=$(find "$work/expanded" -name MarkupMatic.app -type d -prune -print)
codesign --verify --strict "$payload"
cmp "$bin" "$payload/Contents/MacOS/MarkupMatic"
cmp "$profile" "$payload/Contents/embedded.provisionprofile"
uuid=$(xcrun dwarfdump --uuid "$bin" | awk '{print $2}')
[[ -n $uuid && $uuid == "$(xcrun dwarfdump --uuid "$work/MarkupMatic.dSYM" | awk '{print $2}')" ]]
cmp Resources/PrivacyInfo.xcprivacy "$payload/Contents/Resources/PrivacyInfo.xcprivacy"
umask 077
mkdir -p "$out"
ditto -c -k --keepParent "$work/MarkupMatic.dSYM" "$out/$name.dSYM.zip"
mv "$pkg" "$out/"
(cd "$out" && shasum -a 256 "$name.pkg" "$name.dSYM.zip" > SHA256SUMS.txt)
echo "Verified sandboxed installer and symbols in $out"
