#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
sdk=.build/Sparkle-2.11.0
archive="$sdk.tar.xz"
mkdir -p .build
checksum=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
if [[ ! -f "$archive" ]] || ! echo "$checksum  $archive" | shasum -a 256 -c -; then
    temp=$(mktemp "$archive.XXXXXXXX")
    trap 'rm -f "$temp"' EXIT
    curl -fLsS --retry 3 --proto '=https' --proto-redir '=https' \
        https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$temp"
    echo "$checksum  $temp" | shasum -a 256 -c -
    mv "$temp" "$archive"
fi
if [[ ! -f "$sdk/.ready" ]]; then
    mkdir -p "$sdk"
    tar xf "$archive" -C "$sdk"
    touch "$sdk/.ready"
fi
codesign --verify --deep --strict "$sdk/Sparkle.framework"
