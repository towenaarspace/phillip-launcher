#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="../Phillip Launcher.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" .build/ModuleCache
test -f .build/runtime.tar.gz || bash runtime.sh
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
swift Icon.swift
swiftc -target arm64-apple-macos14.0 -swift-version 5 Artwork.swift Updates.swift Engine.swift Downloads.swift Launcher.swift -o ".build/Phillip.build"
mv -f ".build/Phillip.build" "$contents/MacOS/Phillip"
cp Info.plist "$contents/"
cp play.py costumes.py costumes.json catalog.py index.json Slippi-AI-LICENSE .build/runtime.tar.gz Phillip.icns FoxMark.svg "$contents/Resources/"
ditto Portraits "$contents/Resources/Portraits"
ditto Ranks "$contents/Resources/Ranks"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
