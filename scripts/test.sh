#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${TIME_TO_CRAFT_IMAGE:-time-to-craft-test}"

if command -v lua5.1 >/dev/null 2>&1 && [ "${TIME_TO_CRAFT_USE_DOCKER:-0}" != "1" ]; then
  cd "$ROOT_DIR"
  exec lua5.1 tests/test_secret_values.lua "$@"
fi

exec docker run --rm \
  -v "$ROOT_DIR:/workspace" \
  -w /workspace \
  "$IMAGE" \
  lua5.1 tests/test_secret_values.lua "$@"
