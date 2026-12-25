# Control4 driver for Aqara devices that use Matter
@~/projects/.c4-shared/CLAUDE.md

Control4 DriverWorks driver that brings Aqara Matter devices into Control4 programming through a stock matterjs-server on the LAN. First device: the FP400 presence sensor. Free, open source (Apache-2.0, public `corytron/c4-aqara-matter-driver`). Reference projects, in this order: Hue (`~/projects/c4-hue-driver`), Modern Forms, Apple TV companion. This repo has the **full kit** by the owner's decision, which overrides the shared rules "a new repo starts minimal" and "process tooling is frozen"; `docs/scaffold-design.md` records what came from where.

## Rules specific to this repo
- Order of work: edge cases (`docs/edge-cases-*.md`) → design contract (`docs/design.md`, reviewed by the owner before it merges) → driver code. No Matter or sensor logic before that review.
- The driver **reads** the sensor. It never pairs, removes or renames a device or writes a setting unless the contract names the request and the click behind it. Zones are drawn in the Aqara app.
- Never invent a message, attribute or event: cite the server's source (version, file, function), the Matter specification or a capture, and say verified or inferred.
- The Matter server has no login: LAN only, never behind a proxy or tunnel. It runs on the owner's NAS and belongs to another project; changes to it need the owner's OK.
- No smoothing of the people count until a 1.0 beta is in real use.
- Hands-on tests: one ask, wait for done, next; nothing over about a minute.
- Private data (public repo): placeholders only, table in `CONTRIBUTING.md`. A node dump carries the sensor's serial number and addresses. Private notes, captures and decisions are in `local/` (gitignored); start with `local/decisions.md`.

## Commands
- `tools/setup-checks.sh` once, then `tools/check.sh` before every commit (`--strict`, `--only <name>...`). Alone: `luacheck src tests tools`, `busted tests`, `python3 tools/check_links.py`.
- `tools/build.sh` → `build/aqara_matter.c4z`; `--dev` adds the dev loop (never production, never hand out).
- Dev loop: `tools/devserver.py` (8106), `tools/devctl.py status|run|set|reload|wait|log`, `docs/dev-loop.md`. Key `~/.config/c4-aqara-matter-driver/devkey`: never print or commit.
- Release and deploy: `tools/ship.sh X.Y[-beta.N]`, then `python3 tools/deploy.py done|failed|status`; off-tool installs via `python3 -I tools/serve_install.py <packages>` (8107), then `deploy.py record --no-manifest`.
- Board 11 "Aqara Matter driver" (`gh project item-add 11 --owner corytron --url <issue>`).

Layout: `src/aqara_matter/`, `src/common/`, `tests/`, `tools/`, `deploy/`, `docs/`, `local/`. State: `docs/status.md`. Index: `docs/README.md`.
