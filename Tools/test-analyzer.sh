#!/bin/zsh
# Isolated fixture app. The QA build substitutes all device calls and uses
# UUID-scoped preferences. Do not launch without --qa.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/116
export TMPDIR="$PWD/.build/116/" CLANG_MODULE_CACHE_PATH="$PWD/.build/116/modules"
export SWIFT_MODULECACHE_PATH="$CLANG_MODULE_CACHE_PATH" MACOSX_DEPLOYMENT_TARGET=14.4
clang++ -std=c++17 -fobjc-arc -O2 Tools/AnalyzerTests.mm -framework Foundation -framework Accelerate -framework CoreAudio -o .build/116/numeric
.build/116/numeric
zsh Tools/sparkle.sh
sdk=.build/Sparkle-2.11.0
app=.build/Analyzer116.app/Contents
mkdir -p "$app"/{Resources,Frameworks,MacOS}
ditto "$sdk/Sparkle.framework" "$app/Frameworks/Sparkle.framework"
cp Assets/{StudioHeadset.png,Contour.icns,HD660S2.csv,Harman2018.csv,Calibration.json,Headphones.json,Responses.bin,AutoEq-LICENSE.txt} "$app/Resources/"
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string local.contour.preview110.analyzer116.fixture "$app/Info.plist"
plutil -replace CFBundleName -string "Contour Analyzer Fixture" "$app/Info.plist"
clang++ -std=c++17 -O2 -Wall -Wextra -fobjc-arc -DCONTOUR_QA -c Audio.mm -o .build/116/qa.o
# Use the app's explicit production source list, with a dedicated QA entry.
sources=($(sed -n 's/^swiftc .*Audio.h \(.*\) -F .*/\1/p' build.sh))
[[ " $sources " == *" Analyzer.swift "* ]]
swiftc -target "$(uname -m)-apple-macosx14.4" -Onone -whole-module-optimization -D QA -Xcc -DCONTOUR_QA -parse-as-library -import-objc-header Audio.h \
    $sources -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    Tools/AnalyzerQA.swift .build/116/qa.o -framework Accelerate -framework CoreAudio -lc++ -o "$app/MacOS/Contour"
"$app/MacOS/Contour" --qa
