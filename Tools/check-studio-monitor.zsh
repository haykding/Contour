#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
for mode in optimized sanitized; do
  flags=(-O2)
  if [[ $mode == sanitized ]]; then flags=(-O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all); fi
  clang++ -mmacosx-version-min=14.4 "${flags[@]}" -std=c++17 -fobjc-arc -DCONTOUR_QA Tools/StudioMonitorTests.mm -framework CoreAudio -framework Foundation -framework Accelerate -o ".build/monitor-$mode"
  ".build/monitor-$mode"
done
