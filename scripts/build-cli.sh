#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

swift build -c release --product libre-screen-time
mkdir -p build
cp .build/release/libre-screen-time build/libre-screen-time
chmod +x build/libre-screen-time
echo "built: $ROOT/build/libre-screen-time"
