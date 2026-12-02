#!/usr/bin/env bash
set -euo pipefail
# Place this script in <Godot project>/server/ and run from anywhere.
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
exec "$GODOT_BIN" --headless --path "$PROJECT_DIR" -- --server
