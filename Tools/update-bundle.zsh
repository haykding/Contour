# Source in the project root. Never fall back to a stale stable Contour.app.
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
[[ "$version" =~ '^[0-9]+(\.[0-9]+){2}$' ]] || exit 2
app="Contour $version.app"
plist="$app/Contents/Info.plist"
[[ -f "$plist" && ! -L "$app" ]] || { echo "Build $app first" >&2; exit 2; }
for field in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString ContourChannel CFBundleExecutable; do
    expected=$(plutil -extract "$field" raw Info.plist)
    actual=$(plutil -extract "$field" raw "$plist")
    [[ -n "$expected" && "$actual" == "$expected" ]] || { echo "Wrong $field in $app" >&2; exit 2; }
done
