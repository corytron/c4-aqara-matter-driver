#!/usr/bin/env bash
# How the bridge and its devices find each other (docs/simulation.md G3), with the owner's
# gpu-toolkit, which is not part of this repository.
#   tools/gpu/zone_histories.sh check [N]   replay N new histories through the real Lua, keep nothing
#   tools/gpu/zone_histories.sh write       choose new histories for tests/fixtures/ (after a changed rule)
set -euo pipefail
cd "$(dirname "$0")/../.."
kit="${GPU_TOOLKIT:-$HOME/projects/gpu-toolkit}"
if [ ! -x "$kit/.venv/bin/python" ]; then
	echo "zone histories: skipped, no gpu-toolkit at $kit" >&2
	exit 0
fi
zonesim() { (cd "$kit" && .venv/bin/python -m gpu_toolkit.zonesim "$@"); }
case "${1:-check}" in
	check)
		mkdir -p build
		zonesim --emit "$PWD/build/zone_histories.jsonl" --every --keep "${2:-400}" --seed "${SEED:-7}"
		ZONE_HISTORIES=build/zone_histories.jsonl busted -o TAP tests/spec/zone_spec.lua > build/zone_histories.tap || {
			grep -A12 -m3 "^not ok" build/zone_histories.tap
			exit 1
		}
		echo "$(grep -c "^ok" build/zone_histories.tap) checks passed"
		rm -f build/zone_histories.jsonl build/zone_histories.tap
		;;
	write)
		zonesim --emit "$PWD/tests/fixtures/zone_histories.jsonl"
		;;
	*)
		sed -n '2,6p' "$0" >&2
		exit 2
		;;
esac
