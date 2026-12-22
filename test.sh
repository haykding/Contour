#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p .build
clang++ -std=c++17 -fobjc-arc -O2 RenderTests.mm -framework Foundation -framework Accelerate -framework CoreAudio -o .build/render-tests
.build/render-tests
Contour.app/Contents/MacOS/Contour --test
codesign --verify --deep --strict Contour.app
plutil -lint Contour.app/Contents/Info.plist
cp Info.plist .build/expected.plist
if [[ -n "${CONTOUR_FEED:-}" ]]; then
    plutil -insert SUFeedURL -string "$CONTOUR_FEED" .build/expected.plist
    plutil -insert SUPublicEDKey -string "$CONTOUR_PUBLIC_KEY" .build/expected.plist
fi
cmp .build/expected.plist Contour.app/Contents/Info.plist
cmp Assets/HD660S2.csv Contour.app/Contents/Resources/HD660S2.csv
cmp Assets/Contour.icns Contour.app/Contents/Resources/Contour.icns
cmp Assets/Harman2018.csv Contour.app/Contents/Resources/Harman2018.csv
for file in Calibration.json Headphones.json Responses.bin AutoEq-LICENSE.txt; do cmp "Assets/$file" "Contour.app/Contents/Resources/$file"; done
