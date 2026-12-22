#!/bin/zsh
# Prepare an upload, then verify the hosted bytes before generating the feed.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=.build/Sparkle-2.11.0/bin
plist=Contour.app/Contents/Info.plist
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
feed=$(plutil -extract SUFeedURL raw "$plist")
public=$(plutil -extract SUPublicEDKey raw "$plist")
swift Tools/VerifyUpdate.swift config "$feed" "$public"
[[ "$version" =~ '^[0-9]+(\.[0-9]+){2}$' ]] || exit 2
lipo -verify_arch arm64 Contour.app/Contents/MacOS/Contour
out=".build/updates/$version"
name="Contour-$version-arm64"
prefix="https://github.com/haykding/Contour/releases/download/v$version/"
archive="$out/$name.zip"
key=(--account Contour)
if [[ -n "${CONTOUR_KEY_FILE:-}" ]]; then
    [[ "${CONTOUR_KEY_FILE:A}" != "$PWD"/* ]] || exit 2
    key=(--ed-key-file "$CONTOUR_KEY_FILE")
fi
case "${1:-}" in
    prepare)
        codesign --verify --deep --strict Contour.app
        mkdir -p .build/updates
        [[ ! -e "$out" ]] || { echo "Already prepared $out" >&2; exit 2; }
        temp=$(mktemp -d .build/updates/.prepare.XXXXXXXX)
        trap 'rm -rf "$temp"' EXIT
        archive="$temp/$name.zip"
        ditto -c -k --keepParent Contour.app "$archive"
        "$sdk/sign_update" "${key[@]}" -p "$archive" > "$archive.sig"
        "$sdk/sign_update" "${key[@]}" --verify "$archive" "$(cat "$archive.sig")"
        swift Tools/VerifyUpdate.swift "$public" "$(cat "$archive.sig")" "$archive"
        mv "$temp" "$out"
        shasum -a 256 "$out/$name.zip"
        ;;
    stage|verify|fixture)
        [[ -s "$2" ]] || exit 2
        # Only the isolated QA fixture can use loopback. Its feed stays separate.
        destination="$out/verified"
        if [[ "$1" == fixture ]]; then
            [[ "$3" =~ '^http://127\.0\.0\.1:[0-9]+/$' ]] || exit 2
            prefix="$3"
            destination="$out/fixture"
        fi
        temp=$(mktemp -d)
        trap 'rm -rf "$temp"' EXIT
        if [[ "$1" == stage ]]; then
            destination="$out/unverified"
            cp "$archive" "$temp/$name.zip"
        elif [[ "$1" == verify ]]; then
            curl -fLsS --proto '=https' --proto-redir '=https' "$prefix$name.zip" -o "$temp/$name.zip"
        else
            curl -fsS "$prefix$name.zip" -o "$temp/$name.zip"
        fi
        cmp "$archive" "$temp/$name.zip"
        "$sdk/sign_update" "${key[@]}" --verify "$temp/$name.zip" "$(cat "$archive.sig")"
        swift Tools/VerifyUpdate.swift "$public" "$(cat "$archive.sig")" "$temp/$name.zip"
        cp "$2" "$temp/$name.html"
        "$sdk/generate_appcast" "${key[@]}" --maximum-deltas 0 --embed-release-notes \
            --download-url-prefix "$prefix" -o "$temp/appcast.xml" "$temp"
        "$sdk/sign_update" "${key[@]}" --verify "$temp/appcast.xml"
        grep -Fq "$prefix$name.zip" "$temp/appcast.xml"
        grep -Fq "$(cat "$archive.sig")" "$temp/appcast.xml"
        mkdir "$destination"
        mv "$temp/appcast.xml" "$destination/"
        ;;
    *) echo 'Use prepare, stage NOTES.html or verify NOTES.html' >&2; exit 2 ;;
esac
