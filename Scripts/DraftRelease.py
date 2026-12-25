"""Stage a verified GitHub draft. Never publish, replace a tag or update a release."""

import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from xml.etree import ElementTree

INFO_PLIST = Path(__file__).resolve().parents[1] / "Resources/Info.plist"


def gh(*args):
    return subprocess.check_output(["gh", *args], text=True).strip()


def check_target(repo, sha, version):
    if os.environ["GITHUB_REF"] != "refs/heads/main" or os.environ["GITHUB_EVENT_NAME"] != "workflow_dispatch":
        raise SystemExit("Release requests must run manually from main.")
    info = plistlib.loads(INFO_PLIST.read_bytes())
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or version != info["CFBundleShortVersionString"]:
        raise SystemExit("The requested version must match Info.plist.")
    head = gh("api", f"repos/{repo}/git/ref/heads/main", "--jq", ".object.sha")
    if head != sha or subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != sha:
        raise SystemExit("The checked-out commit must still be the tip of main. Start a new run.")
    tag = f"v{version}"
    releases = gh("api", f"repos/{repo}/releases?per_page=100", "--paginate", "--jq",
                  '.[] | [.tag_name, (.draft or .prerelease)] | @tsv')
    existing = dict((line.partition("\t")[0], line.partition("\t")[2]) for line in releases.splitlines())
    tags = gh("api", f"repos/{repo}/git/matching-refs/tags/{tag}", "--jq", ".[].ref")
    if tag in existing or f"refs/tags/{tag}" in tags.splitlines():
        raise SystemExit(f"A tag or release already exists for {tag}. No changes made.")
    # Sparkle orders app updates by build number, even if the displayed version changed.
    stable = [t for t, skipped in existing.items()
              if skipped == "false" and re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", t)]
    if stable:
        last = max(stable, key=lambda t: tuple(map(int, t[1:].split("."))))
        raw = gh("api", f"repos/{repo}/contents/Resources/Info.plist?ref={last}",
                 "-H", "Accept: application/vnd.github.raw+json")
        previous = plistlib.loads(raw.encode())
        if int(info["CFBundleVersion"]) <= int(previous["CFBundleVersion"]):
            raise SystemExit(f"Increment CFBundleVersion beyond the build published in {last}.")


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_feed(feed, dmg, version):
    # The signing step verifies both signatures. Catch any stale feed or
    # mismatched download accidentally copied into the draft directory.
    ns = {"su": "http://www.andymatuschak.org/xml-namespaces/sparkle"}
    raw = feed.read_bytes()
    try:
        root = ElementTree.fromstring(raw)
    except ElementTree.ParseError:
        raise SystemExit("Invalid update feed.") from None
    items = root.findall("channel/item")
    if len(items) != 1 or b"<!-- sparkle-signatures:" not in raw:
        raise SystemExit("The signed update feed must describe one release.")
    item = items[0]
    info = plistlib.loads(INFO_PLIST.read_bytes())
    enclosure = item.find("enclosure")
    url = f"https://github.com/sakalsiz/markupmatic/releases/download/v{version}/{dmg.name}"
    if (root.findtext("channel/su:bundleIdentifier", namespaces=ns) != info["CFBundleIdentifier"]
            or item.findtext("su:version", namespaces=ns) != info["CFBundleVersion"]
            or item.findtext("su:shortVersionString", namespaces=ns) != version
            or enclosure is None or enclosure.get("url") != url
            or enclosure.get("length") != str(dmg.stat().st_size)
            or not enclosure.get("{" + ns["su"] + "}edSignature")):
        raise SystemExit("The update feed does not match the disk image.")


def files_for(version):
    directory = Path(".build/dist") / version
    packages = [directory / f"MarkupMatic-{version}-arm64.{suffix}" for suffix in ("dmg", "zip")]
    manifest = directory / "SHA256SUMS.txt"
    feed = directory / "appcast.xml"
    files = [*packages, feed, manifest]
    if any(f.is_symlink() or not f.is_file() or not f.stat().st_size for f in files):
        raise SystemExit("Missing or invalid release files.")
    expected = "".join(f"{sha256(p)}  {p.name}\n" for p in files[:-1])
    if manifest.read_text() != expected:
        raise SystemExit("Checksum manifest does not match the packages and update feed.")
    check_feed(feed, packages[0], version)
    return files


def create_draft(repo, sha, version):
    tag = f"v{version}"
    files = files_for(version)
    digests = {p.name: "sha256:" + sha256(p) for p in files}
    notes = (
        "For Apple silicon Macs running macOS 14 or later.\n\n"
        "Open the DMG and drag MarkupMatic to Applications, or unzip the ZIP and "
        "move the app there. Both downloads are signed and notarized.\n\n"
        "For future releases, choose MarkupMatic → Check for Updates or enable "
        "automatic updates in Settings. The Mac App Store manages its own updates.\n\n"
        "To verify a download, save SHA256SUMS.txt alongside it and run "
        "`shasum -a 256 -c --ignore-missing SHA256SUMS.txt`."
    )
    gh("release", "create", tag, *(str(p) for p in files), "--repo", repo, "--target", sha,
       "--draft", "--title", f"MarkupMatic {version}", "--notes", notes)
    # Unpublished releases can have a temporary URL and no git tag. Find by tag_name.
    rows = gh("api", f"repos/{repo}/releases?per_page=100", "--paginate", "--jq",
              f'.[] | select(.tag_name == "{tag}") | .id').splitlines()
    if len(rows) != 1:
        raise SystemExit("Cannot uniquely identify the new draft. Inspect Releases before retrying.")
    result = json.loads(gh("api", f"repos/{repo}/releases/{rows[0]}"))
    assets = result["assets"]
    if (not result["draft"] or result["target_commitish"] != sha or result["tag_name"] != tag
            or len(assets) != len(files) or any(a["state"] != "uploaded" for a in assets)
            or {a["name"]: a["digest"] for a in assets} != digests):
        raise SystemExit("Draft metadata or upload digests differ. Review the draft before publishing.")
    print(f"Verified all four assets for the unpublished {tag} draft.")
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        summary.write(f"### Verified draft for {tag}\n\nCommit `{sha}`\n\n"
                      f"[Review the unpublished release](https://github.com/{repo}/releases)\n")


if __name__ == "__main__":
    if sys.argv[1:] not in (["check"], ["create"]):
        raise SystemExit("Use DraftRelease.py check or create.")
    target = (os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"], os.environ["VERSION"])
    check_target(*target)
    if sys.argv[1] == "create":
        create_draft(*target)
