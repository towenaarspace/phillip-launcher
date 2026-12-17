#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
p="${1:?Provide the Melee Unlocked 1.0.19 port source directory}"
clang++ -arch x86_64 -std=c++17 -O1 -IUnlocked/include -I"$p/third_party" -I"$p/runtime/host" -I"$p/runtime/hle" -I"$p/runtime/abi" -I"$p/runtime/ppc" Unlocked/probe.cpp "$p/runtime/hle/phillip_ai.cpp" -o .build/probe
root="$HOME/Library/Application Support/Phillip II"
PHILLIP_CACHE="$root/Models" "$root/Runtime-4344e9d-1/bin/python3.12" -IBu check_unlocked.py
