#!/bin/zsh
set -eu
cd "${0:A:h}/../.."
root="$PWD/.build/routing113"
mkdir -p "$root"/{tmp,home,cache}
export HOME="$root/home" CFFIXED_USER_HOME="$root/home" TMPDIR="$root/tmp"
export CLANG_MODULE_CACHE_PATH="$root/cache"
swiftc -warnings-as-errors -O -module-name ContourRouting113 Routing.swift Offline/Routing/Checks.swift -o "$root/check"
"$root/check"
clang++ -std=c++17 -fobjc-arc -Wall -Werror -fsanitize=address,undefined -fno-sanitize-recover=all \
    Offline/Routing/BridgeChecks.mm -framework Foundation -o "$root/bridge-check"
"$root/bridge-check"
