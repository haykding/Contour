#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/.build/export111"
mkdir -p "$work"
export TMPDIR="$work/" CLANG_MODULE_CACHE_PATH="$work/modules" MACOSX_DEPLOYMENT_TARGET=14.4
sdk="$PWD/.build/Sparkle-2.11.0"
[[ -f "$sdk/.ready" ]] || zsh Tools/sparkle.sh
app="$work/ExportQA.app/Contents"
mkdir -p "$app/MacOS"
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string local.contour.preview110.export111.qa "$app/Info.plist"
clang++ -std=c++17 -O2 -fobjc-arc -DCONTOUR_QA -c Audio.mm -o "$work/export.o"
# Use the app source manifest with a dedicated QA entry and no playback startup.
sources=$(sed -n 's/.*-import-objc-header Audio.h \(.*\) -F .*/\1/p' build.sh)
setopt shwordsplit
swiftc -target "$(uname -m)-apple-macosx14.4" -Onone -whole-module-optimization -num-threads 3 -D QA -Xcc -DCONTOUR_QA -parse-as-library \
    -import-objc-header Audio.h $sources Tools/HardwareExportQA.swift \
    -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker "$sdk" "$work/export.o" \
    -framework Accelerate -framework CoreAudio -lc++ -o "$app/MacOS/Contour"
"$app/MacOS/Contour" --qa | tee "$work/results.log"
