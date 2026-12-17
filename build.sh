#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="../Phillip Launcher.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" .build/ModuleCache
test -f .build/runtime.tar.gz || bash runtime.sh
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
clang -arch x86_64 -mmacosx-version-min=15.0 -O2 -IUnlocked/include -dynamiclib Unlocked/bridge.c -o .build/libonnxruntime.so
codesign --force --sign - .build/libonnxruntime.so
cp unlocked.py .build/libonnxruntime.so Unlocked/ONNX-LICENSE "$contents/Resources/"
swift Icon.swift
swiftc -target arm64-apple-macos14.0 -swift-version 5 Artwork.swift Updates.swift Engine.swift Downloads.swift Launcher.swift -o ".build/Phillip.build"
mv -f ".build/Phillip.build" "$contents/MacOS/Phillip"
cp Info.plist "$contents/"
cp play.py costumes.py costumes.json catalog.py index.json Slippi-AI-LICENSE .build/runtime.tar.gz Phillip.icns FoxMark.svg "$contents/Resources/"
ditto Portraits "$contents/Resources/Portraits"
ditto Ranks "$contents/Resources/Ranks"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
