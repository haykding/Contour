#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p .build
clang++ -std=c++17 -fobjc-arc Tools/LiveOwnerTests.mm -framework CoreAudio -framework Foundation -o .build/owner-test
.build/owner-test
clang++ -std=c++17 -fobjc-arc -O2 RenderTests.mm -framework Foundation -framework Accelerate -framework CoreAudio -o .build/render-tests
.build/render-tests
"Contour 1.10.0.app"/Contents/MacOS/Contour --test
zsh Tools/check-porcelain.sh "Contour 1.10.0.app"
codesign --verify --deep --strict "Contour 1.10.0.app"
plutil -lint "Contour 1.10.0.app"/Contents/Info.plist
cp Info.plist .build/expected.plist
if [[ -n "${CONTOUR_FEED:-}" ]]; then
    plutil -insert SUFeedURL -string "$CONTOUR_FEED" .build/expected.plist
    plutil -insert SUPublicEDKey -string "$CONTOUR_PUBLIC_KEY" .build/expected.plist
fi
cmp .build/expected.plist "Contour 1.10.0.app"/Contents/Info.plist
cmp Assets/HD660S2.csv "Contour 1.10.0.app"/Contents/Resources/HD660S2.csv
cmp Assets/Contour.icns "Contour 1.10.0.app"/Contents/Resources/Contour.icns
cmp Assets/Harman2018.csv "Contour 1.10.0.app"/Contents/Resources/Harman2018.csv
for file in Calibration.json Headphones.json Responses.bin AutoEq-LICENSE.txt; do cmp "Assets/$file" "Contour 1.10.0.app/Contents/Resources/$file"; done
