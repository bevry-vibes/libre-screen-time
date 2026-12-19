#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

swift build -c release --product open-screentime
mkdir -p build
cp .build/release/open-screentime build/open-screentime
chmod +x build/open-screentime
echo "built: $ROOT/build/open-screentime"
