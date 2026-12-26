#!/usr/bin/env bash
# Damaged WebSocket input against the real Lua (docs/simulation.md G2). The
# input is made on the GPU by the owner's gpu-toolkit, which is not part of
# this repository; without it this check cannot run, and says so.
#   tools/gpu/framefuzz.sh [STREAMS] [ROWS] [SEED]
set -euo pipefail
cd "$(dirname "$0")/../.."
kit="${GPU_TOOLKIT:-$HOME/projects/gpu-toolkit}"
if [ ! -x "$kit/.venv/bin/python" ]; then
	echo "framefuzz: skipped, no gpu-toolkit at $kit" >&2
	exit 0
fi
out="$PWD/build/framefuzz"
rm -rf "$out"
(cd "$kit" && .venv/bin/python -m gpu_toolkit.framefuzz --out "$out" --streams "${1:-524288}" --values "${2:-200000}" \
	--seed "${3:-1}" --parts 8)
LUA_EXTRA="$(luarocks --lua-version 5.1 path --lr-path)"
export LUA_EXTRA
seq 0 7 | xargs -P 8 -I{} luajit tests/gpu/framefuzz.lua "$out" {}
rm -rf "$out"
