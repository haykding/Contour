#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.4
mkdir -p .build
cp Info.plist .build/Contour.plist
if [[ -n "${CONTOUR_FEED:-}${CONTOUR_PUBLIC_KEY:-}" ]]; then
    swift Tools/VerifyUpdate.swift config "${CONTOUR_FEED:-}" "${CONTOUR_PUBLIC_KEY:-}"
    plutil -insert SUFeedURL -string "$CONTOUR_FEED" .build/Contour.plist
    plutil -insert SUPublicEDKey -string "$CONTOUR_PUBLIC_KEY" .build/Contour.plist
fi
zsh Tools/sparkle.sh
sdk=.build/Sparkle-2.11.0
clang++ -std=c++17 -fobjc-arc -O2 -c Audio.mm -o .build/Audio.o
swiftc -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" -O -parse-as-library -import-objc-header Audio.h Contour.swift Calibration.swift CalibrationEditor.swift Visualization.swift PresetIO.swift Utility.swift Updates.swift Headphones.swift -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks .build/Audio.o -framework Accelerate -framework CoreAudio -lc++ -o .build/Contour
mkdir -p Contour.app/Contents/{MacOS,Resources,Frameworks}
ditto "$sdk/Sparkle.framework" Contour.app/Contents/Frameworks/Sparkle.framework
cp Assets/Contour.icns Assets/HD660S2.csv Assets/Harman2018.csv Assets/Calibration.json Assets/Headphones.json Assets/Responses.bin Assets/AutoEq-LICENSE.txt Contour.app/Contents/Resources/
cp "$sdk/LICENSE" Contour.app/Contents/Resources/Sparkle-LICENSE.txt
cp .build/Contour.plist Contour.app/Contents/Info.plist
cp .build/Contour Contour.app/Contents/MacOS/
codesign --force --sign - Contour.app
Contour.app/Contents/MacOS/Contour --test
