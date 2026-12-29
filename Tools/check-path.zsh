#!/bin/zsh
# Exercise actual render boundaries in memory. Never opens an audio device.
set -eu
cd "${0:A:h}/.."
mkdir -p .build
for mode in optimized sanitized; do
    flags=(-O2)
    if [[ $mode == sanitized ]]; then
        flags=(-O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all)
    fi
    clang++ -mmacosx-version-min=14.4 "${flags[@]}" -std=c++17 -fobjc-arc Tools/PathMeters.mm \
        -framework CoreAudio -framework Foundation -framework Accelerate -o ".build/path-$mode"
    ".build/path-$mode"
done
