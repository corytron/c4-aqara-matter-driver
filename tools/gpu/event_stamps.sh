#!/usr/bin/env bash
# Telling live events from stored ones (docs/simulation.md G4), with the owner's
# gpu-toolkit, which is not part of this repository.
#   tools/gpu/event_stamps.sh check [N]   replay N new histories through the real Lua, keep nothing
#   tools/gpu/event_stamps.sh write       choose new histories for tests/fixtures/ (after a changed rule)
set -euo pipefail
cd "$(dirname "$0")/../.."
kit="${GPU_TOOLKIT:-$HOME/projects/gpu-toolkit}"
if [ ! -x "$kit/.venv/bin/python" ]; then
	echo "event stamps: skipped, no gpu-toolkit at $kit" >&2
	exit 0
fi
stampsim() { (cd "$kit" && .venv/bin/python -m gpu_toolkit.stampsim "$@"); }
case "${1:-check}" in
	check)
		mkdir -p build
		stampsim --emit "$PWD/build/event_stamps.jsonl" --every --keep "${2:-60}" --seed "${SEED:-7}"
		EVENT_STAMPS=build/event_stamps.jsonl busted -o TAP tests/spec/stamps_spec.lua > build/event_stamps.tap || {
			grep -A12 -m3 "^not ok" build/event_stamps.tap
			exit 1
		}
		echo "$(grep -c "^ok" build/event_stamps.tap) checks passed"
		rm -f build/event_stamps.jsonl build/event_stamps.tap
		;;
	write)
		stampsim --emit "$PWD/tests/fixtures/event_stamps.jsonl"
		;;
	*)
		sed -n '2,6p' "$0" >&2
		exit 2
		;;
esac
