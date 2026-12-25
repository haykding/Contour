#!/bin/zsh
# Paired offline callback comparison against Classic Test 13.
set -eu
set -o pipefail
cd "$(dirname "$0")/.."
if (( $# > 1 )) || [[ $# == 1 && $1 != --trace && $1 != --paced ]]; then
    echo "Usage: $0 [--trace | --paced]" >&2
    exit 2
fi
mkdir -p .build
dir=$(mktemp -d .build/listening.XXXXXXXX)
mkdir "$dir/base" "$dir/before"
git archive 3ddd66d Audio.mm Audio.h '*.h' Fit.inc | tar -x -C "$dir/base"
git archive 2a6a9df Audio.mm Audio.h '*.h' Fit.inc | tar -x -C "$dir/before"
for name in base normal before blind; do
    flags=(-I.)
    if [[ $name == base ]]; then flags=(-I"$dir/base"); fi
    if [[ $name == before ]]; then flags=(-I"$dir/before" -DBLIND); fi
    if [[ $name == blind ]]; then flags+=(-DBLIND); fi
    clang++ -O2 -std=c++17 -fobjc-arc "${flags[@]}" Tools/ListeningBench.mm \
        -framework Accelerate -framework Foundation -framework CoreAudio -o "$dir/bench-$name"
done
for name in base normal before blind blind before normal base; do
    echo "$name"
    "$dir/bench-$name" "$@"
done
