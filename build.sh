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
swiftc -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" -O -j 4 -parse-as-library -import-objc-header Audio.h Advanced.swift Backup.swift Calibration.swift CalibrationEditor.swift Contour.swift Devices.swift Everyday.swift Headphones.swift History.swift Listening.swift MeasurementOverlay.swift Precision.swift PresetIO.swift PresetStorage.swift Recovery.swift Routing.swift AppRouting.swift Updates.swift Utility.swift Visualization.swift Studio.swift StudioDials.swift StudioGraph.swift StudioParametric.swift StudioEditing.swift StudioGenerator.swift StudioFlat.swift StudioProfiles.swift StudioLibrary.swift StudioPresets.swift StudioDevices.swift StudioLab.swift StudioPath.swift HardwareExport.swift StudioHardwareExport.swift Analyzer.swift -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks .build/Audio.o -framework Accelerate -framework CoreAudio -lc++ -o .build/Contour
mkdir -p "Contour 1.11.0.app"/Contents/{MacOS,Resources,Frameworks}
ditto "$sdk/Sparkle.framework" "Contour 1.11.0.app"/Contents/Frameworks/Sparkle.framework
cp Assets/StudioHeadset.png Assets/Contour.icns Assets/HD660S2.csv Assets/Harman2018.csv Assets/Calibration.json Assets/Headphones.json Assets/Responses.bin Assets/AutoEq-LICENSE.txt "Contour 1.11.0.app"/Contents/Resources/
cp "$sdk/LICENSE" "Contour 1.11.0.app"/Contents/Resources/Sparkle-LICENSE.txt
cp .build/Contour.plist "Contour 1.11.0.app"/Contents/Info.plist
cp .build/Contour "Contour 1.11.0.app"/Contents/MacOS/
zsh Tools/check-porcelain.sh "Contour 1.11.0.app"
codesign --force --sign - "Contour 1.11.0.app"
"Contour 1.11.0.app"/Contents/MacOS/Contour --test
