#!/usr/bin/env bash
# The connection and presence rules (docs/simulation.md G1), with the owner's
# gpu-toolkit, which is not part of this repository.
#   tools/gpu/link_histories.sh check [N]   replay N new histories through the real Lua, keep nothing
#   tools/gpu/link_histories.sh write       choose new histories for tests/fixtures/ (after a changed rule)
set -euo pipefail
cd "$(dirname "$0")/../.."
kit="${GPU_TOOLKIT:-$HOME/projects/gpu-toolkit}"
if [ ! -x "$kit/.venv/bin/python" ]; then
	echo "link histories: skipped, no gpu-toolkit at $kit" >&2
	exit 0
fi
linksim() { (cd "$kit" && .venv/bin/python -m gpu_toolkit.linksim "$@"); }
case "${1:-check}" in
	check)
		mkdir -p build
		linksim --emit "$PWD/build/link_histories.jsonl" --every --keep "${2:-3000}" --seed "${SEED:-7}"
		LINK_HISTORIES=build/link_histories.jsonl busted -o TAP tests/spec/link_spec.lua > build/link_histories.tap || {
			grep -A12 -m3 "^not ok" build/link_histories.tap
			exit 1
		}
		echo "$(grep -c "^ok" build/link_histories.tap) checks passed"
		rm -f build/link_histories.jsonl build/link_histories.tap
		;;
	write)
		linksim --emit "$PWD/tests/fixtures/link_histories.jsonl"
		;;
	*)
		sed -n '2,6p' "$0" >&2
		exit 2
		;;
esac
