#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${TIME_TO_CRAFT_IMAGE:-time-to-craft-test}"

cd "$ROOT_DIR"

TARGETS=("$@")
if [ "${#TARGETS[@]}" -eq 0 ]; then
  TARGETS=("TimeToCraft.lua")
fi

if command -v luacheck >/dev/null 2>&1 && [ "${TIME_TO_CRAFT_USE_DOCKER:-0}" != "1" ]; then
  exec luacheck --config .luacheckrc "${TARGETS[@]}"
fi

exec docker run --rm \
  -v "$ROOT_DIR:/workspace" \
  -w /workspace \
  "$IMAGE" \
  luacheck --config .luacheckrc "${TARGETS[@]}"
