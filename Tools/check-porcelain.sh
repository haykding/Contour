#!/bin/zsh
# Run from the source checkout. Accept an optional built .app for packaging checks.
set -eu
if (( $# > 1 )); then
    echo "Usage: zsh Tools/check-porcelain.sh [path/to/Contour.app]" >&2
    exit 2
fi
app=${1:-}
if [[ -n "$app" && "$app" != /* ]]; then app="$PWD/$app"; fi
cd "$(dirname "$0")/.."
fail() { echo "Porcelain 01B check failed for $1" >&2; exit 1; }
# Pin the approved artwork independently of both the source and copied resource.
expected=b4a6cf33110554362e87e5ef45d65e2cf5d19b05b712c544be67a466fb38b565
actual=$(shasum -a 256 Assets/Contour.icns)
[[ "${actual%% *}" == "$expected" ]] || fail Assets/Contour.icns
check_plist() {
    [[ "$(plutil -extract CFBundleIconFile raw -o - "$1")" == Contour.icns ]] || fail "$1"
}
check_plist Info.plist
for view in Studio.swift StudioLab.swift; do
    if [[ -f "$view" ]]; then
        grep -Fq 'ContourMark(' "$view" || fail "$view"
    fi
done
if [[ -n "$app" ]]; then
    check_plist "$app/Contents/Info.plist"
    cmp -s Assets/Contour.icns "$app/Contents/Resources/Contour.icns" || fail "$app"
fi
echo "PASS: Groove 01B Porcelain ${app:-source}"
