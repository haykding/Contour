#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.4
mkdir -p .build Contour.app/Contents/{MacOS,Resources}
clang++ -std=c++17 -fobjc-arc -O2 -c Audio.mm -o .build/Audio.o
swiftc -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" -O -parse-as-library -import-objc-header Audio.h Contour.swift Calibration.swift CalibrationEditor.swift Visualization.swift PresetIO.swift Utility.swift Headphones.swift .build/Audio.o -framework Accelerate -framework CoreAudio -lc++ -o .build/Contour
cp Assets/Contour.icns Assets/HD660S2.csv Assets/Harman2018.csv Assets/Calibration.json Assets/Headphones.json Assets/Responses.bin Assets/AutoEq-LICENSE.txt Contour.app/Contents/Resources/
cp Info.plist Contour.app/Contents/
cp .build/Contour Contour.app/Contents/MacOS/
codesign --force --sign - Contour.app
Contour.app/Contents/MacOS/Contour --test
