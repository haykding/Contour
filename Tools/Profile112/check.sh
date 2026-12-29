#!/bin/zsh
set -eu
cd "$(dirname "$0")/../.."
root="$PWD/.build/profile112"
mkdir -p "$root"/{tmp,cache,home}
export TMPDIR="$root/tmp/" HOME="$root/home" CFFIXED_USER_HOME="$root/home" CLANG_MODULE_CACHE_PATH="$root/cache" MACOSX_DEPLOYMENT_TARGET=14.4
app="$root/Profiles.app/Contents"
mkdir -p "$app"/{MacOS,Resources}
cp Assets/{StudioHeadset.png,Contour.icns,HD660S2.csv,Harman2018.csv,Calibration.json,Headphones.json,Responses.bin,AutoEq-LICENSE.txt} "$app/Resources/"
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string local.contour.studio113.profiles.qa "$app/Info.plist"
# Use the QA route fixtures. Never bootstrap Sparkle or start an updater.
cat >"$root/Offline.swift" <<'SWIFT'
import SwiftUI
struct Updates { static let shared=Updates(); func start() {} }
struct UpdateControls:View { let model:Model; var body:some View {EmptyView()} }
SWIFT
clang++ -std=c++17 -O2 -fobjc-arc -DCONTOUR_QA -c Audio.mm -o "$root/qa.o"
sources=($(sed -n 's/^swiftc .*Audio.h \(.*\) Updates.swift \(.*\) -F .*/\1 \2/p' qa.sh))
swiftc -target "$(uname -m)-apple-macosx14.4" -Onone -whole-module-optimization -num-threads 3 -D QA -Xcc -DCONTOUR_QA -parse-as-library -import-objc-header Audio.h \
    "${sources[@]}" StudioQA.swift "$root/Offline.swift" Tools/Profile112/Checks.swift "$root/qa.o" -framework Accelerate -framework CoreAudio -lc++ -o "$app/MacOS/Contour"
"$app/MacOS/Contour" --qa
"$app/MacOS/Contour" --qa --stage4
clang++ -std=c++17 -O2 -fobjc-arc -DCONTOUR_QA Tools/Profile112/Switch.mm -framework Foundation -framework Accelerate -framework CoreAudio -o "$root/switch"
"$root/switch"
