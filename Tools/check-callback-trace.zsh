#!/bin/zsh
set -eu
cd "${0:A:h}/.."
mkdir -p .build
dir=$(mktemp -d .build/check-trace.XXXXXXXX)
clang++ -std=c++17 -O2 -Wall -Wextra Tools/CallbackTraceTests.cpp -o "$dir/queue"
"$dir/queue"
clang++ -std=c++17 -O2 -fobjc-arc Tools/CallbackTraceFixture.mm -framework Accelerate -framework Foundation -framework CoreAudio -o "$dir/fixture"
"$dir/fixture" "$dir"
files=("$dir"/callback-*)
(( $#files == 1 ))
file=$files[1]
python3 Tools/callback-report.py "$file"
for change in 's/^dropped 0$/dropped 1/' '3d' '3s/ 64 2 3 / 64 2 0 /' '3s/^[0-9]* [0-9]* [0-9]*/1 100000000 2/';do
    sed "$change" "$file" > "$dir/bad"
    result=0
    python3 Tools/callback-report.py "$dir/bad" >/dev/null || result=$?
    (( result == 2 )) || exit 1
done
clang++ -O2 -std=c++17 -fobjc-arc -DCONTOUR_CALLBACK_TRACE Tools/RenderStress.mm -framework CoreAudio -framework Accelerate -framework Foundation -o "$dir/stress"
"$dir/stress"
echo 'PASS queue, writer, continuity, invalid timestamps, overflow and late completion'
