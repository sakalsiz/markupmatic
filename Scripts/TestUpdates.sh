#!/bin/bash
# Exercise the real signed-feed format on the ad hoc preview, without secrets.
set -euo pipefail
source Scripts/Sparkle.sh
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
work=$(mktemp -d .build/test-updates.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
extract_sparkle "$work/sdk"
for ext in dmg zip; do
  cp ".build/dist/$version-preview/MarkupMatic-$version-preview-arm64.$ext" \
    "$work/MarkupMatic-$version-arm64.$ext"
done
xcrun swift Scripts/UpdateFeed.swift test "$work" "$work/sdk/bin/sign_update"
(cd "$work" && shasum -a 256 -c SHA256SUMS.txt)

# Use the packaged arm64 framework, separate preferences and a loopback-only
# server that can serve just the test feed. Never contact GitHub for updates.
ditto -x -k "$work/MarkupMatic-$version-arm64.zip" "$work"
app="$work/MarkupMatic.app"
xcrun swiftc -parse-as-library -F "$work/sdk" -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  Scripts/UpdateProbe.swift -o "$app/Contents/MacOS/MarkupMatic"
python3 - "$work" <<'PY'
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import plistlib, subprocess, sys, threading

root = Path(sys.argv[1])
app = root / "MarkupMatic.app"
build = plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleVersion"]
feed = (root / "appcast.xml").read_bytes()

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/appcast.xml":
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/rss+xml")
        self.send_header("Content-Length", str(len(self.server.body)))
        self.end_headers()
        self.wfile.write(self.server.body)

with HTTPServer(("127.0.0.1", 0), Handler) as server:
    info = plistlib.loads((root / "Probe.plist").read_bytes())
    info["SUFeedURL"] = f"http://127.0.0.1:{server.server_port}/appcast.xml"
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", app], check=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for expected, body in [(build, feed), ("reject", feed.replace(b"MarkupMatic", b"AlteredFeed", 1))]:
        server.body = body
        subprocess.run([app / "Contents/MacOS/MarkupMatic", expected], check=True, timeout=20)
    server.shutdown()
PY
