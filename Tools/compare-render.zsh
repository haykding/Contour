#!/bin/zsh
# Run in a Git checkout. The reference is the combined 110107 preview.
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build
work=$(mktemp -d .build/diff.XXXXXXXX)
git archive c955a58 Audio.mm '*.h' Fit.inc | tar -xf - -C "$work"
for name in reference candidate; do
    include="$work"
    if [[ "$name" == candidate ]]; then include=.; fi
    clang++ -O2 -std=c++17 -fobjc-arc -I"$include" Tools/CompareRender.mm -framework Accelerate -framework Foundation -framework CoreAudio -o "$work/$name"
    "$work/$name" > "$work/$name.raw"
    [[ $(stat -f %z "$work/$name.raw") == 3440640 ]]
done
cmp "$work/reference.raw" "$work/candidate.raw"
shasum -a 256 "$work"/*.raw
echo 'PASS 430080 stereo frames, 3 rates, 20/32 bands, bypass, meter toggles and blind switches'
