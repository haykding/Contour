#!/bin/zsh
# Build only. No launch, audio session, installation or production update feed.
set -eu
cd "${0:A:h}/.."
mkdir -p .build
dest=$(mktemp -d "$PWD/.build/callback.XXXXXXXX")
print "Diagnostic directory: $dest"
mkdir -p "$dest"/{Tools,.build,home,traces}
cp *.swift *.mm *.h Fit.inc build.sh Info.plist "$dest/"
cp Tools/{sparkle.sh,check-porcelain.sh} "$dest/Tools/"
ditto Assets "$dest/Assets"
if [[ -f .build/Sparkle-2.11.0.tar.xz ]];then cp .build/Sparkle-2.11.0.tar.xz "$dest/.build/";fi
cd "$dest"
unset CONTOUR_FEED CONTOUR_PUBLIC_KEY CONTOUR_KEY_FILE
export HOME="$dest/home" CFFIXED_USER_HOME="$dest/home"
plutil -replace CFBundleIdentifier -string local.haykding.Contour.CallbackTrace Info.plist
plutil -replace CFBundleName -string 'Contour Callback Trace' Info.plist
sed -i '' -e 's/local.haykding.Contour.Preview110/local.haykding.Contour.CallbackTrace/g' \
    -e 's/Contour Studio 110113 Internal/Contour Callback Trace Internal/g' Contour.swift PresetStorage.swift
sed -i '' -e 's/^clang++ /clang++ -DCONTOUR_CALLBACK_TRACE /' \
    -e 's/^swiftc /swiftc -D CONTOUR_CALLBACK_TRACE -Xcc -DCONTOUR_CALLBACK_TRACE /' build.sh
zsh build.sh
mv "Contour 1.11.0.app" "Contour Callback Trace.app"
codesign --verify --deep --strict "Contour Callback Trace.app"
nm "Contour Callback Trace.app/Contents/MacOS/Contour" | grep -q _drainCallbackTrace
cat > launch.zsh <<'RUN'
#!/bin/zsh
set -eu
cd "${0:A:h}"
export HOME="$PWD/home" CFFIXED_USER_HOME="$PWD/home" CONTOUR_TRACE_DIR="$PWD/traces"
exec "Contour Callback Trace.app/Contents/MacOS/Contour"
RUN
print "Ready for manual testing in $dest"
