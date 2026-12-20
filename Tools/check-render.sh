#!/bin/zsh
# Standalone tests only. Do not enable malloc diagnostics in the app.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
flags=(-std=c++17 -fobjc-arc -framework CoreAudio -framework Accelerate -framework Foundation)
clang++ -O2 "${flags[@]}" Tools/RenderStress.mm -o .build/heap-check
.build/heap-check
clang++ -O1 -g -fsanitize=thread "${flags[@]}" Tools/RenderStress.mm -o .build/thread-check
.build/thread-check
clang++ -O2 "${flags[@]}" Tools/RenderBench.mm -o .build/bench11
.build/bench11
.build/bench11 --limiter
.build/bench11 --stress
