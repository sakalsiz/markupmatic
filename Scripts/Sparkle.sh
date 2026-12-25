#!/bin/bash
# Shared by the unsigned build and the clean signing runner. Never use a
# framework or signing tool supplied by the workflow's candidate artifact.
set -euo pipefail

sparkle_version=2.11.1
sparkle_sha256=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
sparkle_archive=".build/updater/Sparkle-$sparkle_version.tar.xz"
sparkle_executables=(Sparkle Autoupdate Updater.app/Contents/MacOS/Updater)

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
  local source_dir="$sdk/Sparkle.framework/Versions/B" item
  local sign=(--force --options runtime --sign "$identity")
  if [[ $identity != - ]]; then sign+=(--timestamp); fi
  mkdir -p "$target"
  ln -s B "$framework/Versions/Current"
  # Copy only the resources and regular installer, without sandbox XPC services.
  ditto --norsrc "$source_dir/Resources" "$target/Resources"
  ditto --norsrc "$source_dir/Updater.app" "$target/Updater.app"
  # Some hosts retain both slices with ditto --arch. Extract arm64 explicitly
  # from the pinned universal binaries before signing the nested code.
  for item in "${sparkle_executables[@]}"; do
    lipo "$source_dir/$item" -thin arm64 -output "$target/$item"
  done
  for item in Resources Autoupdate Updater.app Sparkle; do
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
  local binary="$bundle/Contents/MacOS/MarkupMatic"
  local item archs
  codesign --verify --strict --deep "$bundle/Contents/Frameworks/Sparkle.framework"
  cmp "$bundle/Contents/Resources/Sparkle-LICENSE" "$sdk/LICENSE"
  if ! otool -L "$binary" | grep -F '@rpath/Sparkle.framework/Versions/B/Sparkle' >/dev/null; then
    echo "The GitHub executable is missing its Sparkle dependency." >&2
    return 1
  fi
  if ! otool -l "$binary" | grep -F 'path @executable_path/../Frameworks (offset ' >/dev/null; then
    echo "The GitHub executable cannot locate the embedded framework at runtime." >&2
    return 1
  fi
  if [[ -e "$target/XPCServices" ]]; then
    echo "Unexpected XPC services in the direct download." >&2
    return 1
  fi
  for item in "${sparkle_executables[@]}"; do
    archs=$(lipo -archs "$target/$item")
    if [[ ! -x "$target/$item" || $archs != arm64 ]]; then
      echo "Expected an arm64-only executable for $item. Found $archs." >&2
      return 1
    fi
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  fetch_sparkle
fi
