#!/bin/zsh
# No installation, live audio, real profiles, keychain or publication.
set -eu
cd "${0:A:h}/.."
mkdir -p .build
run=$(mktemp -d "$PWD/.build/audit.XXXXXXXX")
echo "Report: $run/summary.md"
mkdir -p "$run"/{home,tmp,.build/standards,logs}
cp *.swift *.mm *.h Fit.inc *.sh Info.plist "$run/"
cp -R Tools Assets "$run/"
for asset in .build/Sparkle-2.11.0.tar.xz .build/standards/ebu.zip; do
    if [[ -f "$asset" ]]; then cp "$asset" "$run/$asset"; fi
done
export HOME="$run/home" CFFIXED_USER_HOME="$run/home" TMPDIR="$run/tmp/"
unset CONTOUR_FEED CONTOUR_PUBLIC_KEY CONTOUR_KEY_FILE
cd "$run"
print '# Offline QA' > summary.md
shasum -a 256 *.swift *.mm *.h Fit.inc *.sh Info.plist Tools/*.{py,sh,zsh,mm,swift} > sources.sha256
swiftc --version >> summary.md
function run_check {
    local label=$1 result=0
    shift
    "$@" > "logs/$label.log" 2>&1 || result=$?
    if (( result )); then
        if [[ ( $label == timing || $label == timing-original ) && $result == 2 ]] && grep -q '^HOLD for native' logs/timing.log; then
            print -- "- HOLD [$label](logs/$label.log)" >> summary.md
            return 2
        fi
        print -- "- FAIL [$label](logs/$label.log)" >> summary.md
        tail -18 "logs/$label.log"
        return 1
    fi
    print -- "- PASS [$label](logs/$label.log)" >> summary.md
}
run_check build zsh build.sh
run_check regression zsh test.sh
sources=($(sed -n 's/^swiftc .*Audio.h \(.*\) -F .*/\1/p' build.sh))
qa_sources=($(sed -n 's/^swiftc .*Audio.h \(.*\) -F .*/\1/p' qa.sh))
[[ "${sources[*]}" == "${qa_sources[*]}" && $#sources -gt 0 ]] || { print 'Manifest mismatch' >> summary.md; exit 1; }
run_check concurrency swiftc -typecheck -strict-concurrency=complete -warnings-as-errors -target "$(uname -m)-apple-macosx14.4" -parse-as-library -import-objc-header Audio.h $sources -F .build/Sparkle-2.11.0
run_check ui zsh qa.sh
run_check path zsh Tools/check-path.zsh
run_check generator zsh Tools/check-studio-monitor.zsh
run_check updates python3 -u Tools/test-updates.py
run_check export zsh Tools/HardwareExportQA.sh
run_check analyzer zsh Tools/test-analyzer.sh
run_check profiles zsh Tools/Profile112/check.sh
run_check truepeak python3 -u Tools/check-true-peak.py
if [[ -f .build/standards/ebu.zip ]]; then
    run_check standards python3 -u Tools/standards.py --ebu
else
    run_check standards python3 -u Tools/standards.py
    print -- '- SKIP EBU archive missing' >> summary.md
fi
run_check render zsh Tools/check-render.sh
run_check meters .build/bench11 --true-peak --meters
# Original waits remain a gate. Run both modes even when the first is on hold.
timing_status=0
for mode in timing timing-original; do
    flags=()
    if [[ $mode == timing-original ]]; then flags=(--original); fi
    run_check "$mode" python3 -u Tools/timing-qa.py logs/render.log "${flags[@]}" || {
        code=$?
        if (( code == 1 || timing_status == 0 )); then timing_status=$code; fi
    }
done
exit "$timing_status"
