#!/bin/bash
# Shared by the unsigned build and the clean signing runner. Never use a
# framework or signing tool supplied by the workflow's candidate artifact.
set -euo pipefail

sparkle_version=2.11.1
sparkle_sha256=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
sparkle_archive=".build/updater/Sparkle-$sparkle_version.tar.xz"

fetch_sparkle() {
  mkdir -p .build/updater
  if [[ ! -f $sparkle_archive ]]; then
    curl --fail --silent --show-error --location --proto '=https' --retry 3 \
      "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle_version/Sparkle-$sparkle_version.tar.xz" \
      --output "$sparkle_archive.partial"
    mv "$sparkle_archive.partial" "$sparkle_archive"
  fi
  verify_archive
}

verify_archive() {
  printf '%s  %s\n' "$sparkle_sha256" "$sparkle_archive" | shasum -a 256 -c -
}

extract_sparkle() {
  verify_archive
  mkdir -p "$1"
  tar -xf "$sparkle_archive" -C "$1" ./Sparkle.framework ./LICENSE ./bin/sign_update ./bin/generate_keys
  codesign --verify --strict --deep "$1/Sparkle.framework"
  codesign --verify --strict "$1/bin/sign_update"
  codesign --verify --strict "$1/bin/generate_keys"
}

embed_sparkle() {
  local sdk=$1 bundle=$2 identity=$3
  local framework="$bundle/Contents/Frameworks/Sparkle.framework"
  local target="$framework/Versions/B"
  local sign=(--force --options runtime --sign "$identity")
  if [[ $identity != - ]]; then sign+=(--timestamp); fi
  mkdir -p "$target"
  ln -s B "$framework/Versions/Current"
  # The direct app isn't sandboxed. It uses the regular installer, with no XPC
  # services, SDK headers or Intel binaries in the delivered framework.
  for item in Resources Autoupdate Updater.app Sparkle; do
    ditto --arch arm64 --norsrc "$sdk/Sparkle.framework/Versions/B/$item" "$target/$item"
    ln -s "Versions/Current/$item" "$framework/$item"
  done
  install -m 644 "$sdk/LICENSE" "$bundle/Contents/Resources/Sparkle-LICENSE"
  codesign "${sign[@]}" "$target/Autoupdate"
  codesign "${sign[@]}" "$target/Updater.app"
  codesign "${sign[@]}" "$framework"
}

verify_sparkle() {
  local bundle=$1 sdk=$2
  local target="$bundle/Contents/Frameworks/Sparkle.framework/Versions/B"
  codesign --verify --strict --deep "$bundle/Contents/Frameworks/Sparkle.framework"
  cmp "$bundle/Contents/Resources/Sparkle-LICENSE" "$sdk/LICENSE"
  otool -L "$bundle/Contents/MacOS/MarkupMatic" | grep -F '@rpath/Sparkle.framework/Versions/B/Sparkle' >/dev/null
  [[ ! -e "$target/XPCServices" ]]
  for item in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
    [[ $(lipo -archs "$target/$item") == arm64 ]]
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  fetch_sparkle
fi
