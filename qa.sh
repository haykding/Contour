#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.4
zsh Tools/sparkle.sh
sdk=.build/Sparkle-2.11.0
mkdir -p .build/QA.app/Contents/Frameworks
ditto "$sdk/Sparkle.framework" .build/QA.app/Contents/Frameworks/Sparkle.framework
mkdir -p .build/QA.app/Contents/{Resources,MacOS}
cp Assets/{StudioHeadset.png,Contour.icns,HD660S2.csv,Harman2018.csv,Calibration.json,Headphones.json,Responses.bin,AutoEq-LICENSE.txt} .build/QA.app/Contents/Resources/
cp Info.plist .build/QA.app/Contents/
plutil -replace CFBundleIdentifier -string local.contour.offlineqa.studio113 .build/QA.app/Contents/Info.plist
plutil -replace CFBundleName -string "Contour Offline QA" .build/QA.app/Contents/Info.plist
clang++ -std=c++17 -O2 -Wall -Wextra -fobjc-arc -DCONTOUR_QA -c Audio.mm -o .build/qa.o
swiftc -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" -g -O -j 4 -D QA -Xcc -DCONTOUR_QA -parse-as-library -import-objc-header Audio.h Advanced.swift Backup.swift Calibration.swift CalibrationEditor.swift Contour.swift Devices.swift Everyday.swift Headphones.swift History.swift Listening.swift MeasurementOverlay.swift Precision.swift PresetIO.swift PresetStorage.swift Recovery.swift Routing.swift AppRouting.swift Updates.swift Utility.swift Visualization.swift Studio.swift StudioDials.swift StudioGraph.swift StudioParametric.swift StudioEditing.swift StudioGenerator.swift StudioFlat.swift StudioProfiles.swift StudioLibrary.swift StudioPresets.swift StudioDevices.swift StudioLab.swift StudioPath.swift HardwareExport.swift StudioHardwareExport.swift Analyzer.swift -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks QATests.swift StudioQA.swift .build/qa.o -framework Accelerate -framework CoreAudio -lc++ -o .build/QA.app/Contents/MacOS/Contour
.build/QA.app/Contents/MacOS/Contour --qa --listening
.build/QA.app/Contents/MacOS/Contour --qa --studio --timing
.build/QA.app/Contents/MacOS/Contour --qa --stage3
.build/QA.app/Contents/MacOS/Contour --qa --stage4
.build/QA.app/Contents/MacOS/Contour --qa --adoption
.build/QA.app/Contents/MacOS/Contour --qa --listening --hybrid
.build/QA.app/Contents/MacOS/Contour --qa --recovery
.build/QA.app/Contents/MacOS/Contour --qa --integration
if [[ "${1:-}" == --imports ]]; then
    plutil -replace CFBundleIdentifier -string local.contour.importqa.studio113 .build/QA.app/Contents/Info.plist
    exec .build/QA.app/Contents/MacOS/Contour --qa "$@"
fi
.build/QA.app/Contents/MacOS/Contour --qa
.build/QA.app/Contents/MacOS/Contour --qa --devices
.build/QA.app/Contents/MacOS/Contour --qa --bench
.build/QA.app/Contents/MacOS/Contour --qa --accessibility
.build/QA.app/Contents/MacOS/Contour --qa --everyday
.build/QA.app/Contents/MacOS/Contour --qa --drag
.build/QA.app/Contents/MacOS/Contour --qa --inline
.build/QA.app/Contents/MacOS/Contour --qa --inspect
.build/QA.app/Contents/MacOS/Contour --qa --graph
.build/QA.app/Contents/MacOS/Contour --qa --match-ab
.build/QA.app/Contents/MacOS/Contour --qa --levels
clang++ -std=c++17 -fobjc-arc -fsanitize=address,undefined -fno-sanitize-recover=all -O1 RenderTests.mm -framework Foundation -framework Accelerate -framework CoreAudio -o .build/sanitized
.build/sanitized

case "${CONTOUR_STANDARDS:-off}" in
    core) python3 Tools/standards.py ;;
    ebu) python3 Tools/standards.py --ebu ;;
    off) ;;
    *) echo "CONTOUR_STANDARDS must be off, core or ebu" >&2; exit 2 ;;
esac
