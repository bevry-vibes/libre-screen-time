#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

swift test
"$ROOT/scripts/build-cli.sh"
"$ROOT/scripts/build-macos.sh"
"$ROOT/scripts/build-ios.sh"
"$ROOT/scripts/build-ios.sh" --device
