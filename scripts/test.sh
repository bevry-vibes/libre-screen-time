#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

cleanup() {
	rm -rf "$ROOT/build/Libre Screen Time.app"
}
trap cleanup EXIT

swift test
"$ROOT/scripts/build-cli.sh"
"$ROOT/scripts/build-macos.sh"
"$ROOT/scripts/build-ios.sh"
"$ROOT/scripts/build-ios.sh" --device
