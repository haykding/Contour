#!/bin/zsh
set -eu
destination=${1:-"$HOME/Applications"}
destination=${destination:a}
app="$destination/Contour 1.10.0.app"
if [[ -e "$app" || -L "$app" ]]; then
    echo "Quit Contour and move the existing $app aside before installing." >&2
    exit 1
fi
cd "$(dirname "$0")"
/bin/zsh ./build.sh
/bin/zsh ./test.sh
mkdir -p "$destination"
mkdir "$app"
/usr/bin/ditto "Contour 1.10.0.app" "$app"
/usr/bin/codesign --verify --strict "$app"
echo "Installed $app"
