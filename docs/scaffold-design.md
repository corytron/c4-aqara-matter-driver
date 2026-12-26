# Scaffold contract (#1)

What this repository took from its sibling projects, under which names, and
what was left out. Written 2026-12-25 with the port. The process documents
say how each piece works; this one says which piece is which. The section
numbers are cited by the tools, so they stay.

## 1. Names and numbers

| What | Value |
| --- | --- |
| Package | `src/aqara_matter/` → `build/aqara_matter.c4z` |
| In Composer | name and model `Aqara Matter`, manufacturer `corytron (community)`, creator `c4-aqara-matter-driver` |
| Lua modules | `common.` (`src/common/`, shared by every package of this repository) and `aqara.` (this driver's own) |
| Dev key | `~/.config/c4-aqara-matter-driver/devkey`, or the file `C4_AQARA_DEVKEY_FILE` names; signing domain `c4-aqara-devloop/1` |
| Ports on the development machine | 8106 dev server, 8107 install server, 8108 screenshot collector |
| Windows machine | everything under `C:\c4-aqara\` |
| Label for the Matter side | `matter-api` |
| Project board | 11, "Aqara Matter driver" |

The manufacturer says "community" and the creator names this repository, so
that nobody searching in Composer takes the driver for Aqara's or Control4's
own. More packages may follow in the same repository (a child driver for a
zone, say); that is the design contract's to decide ([`design.md`](design.md)),
and nothing in the tooling counts packages.

## 2. Placeholders and private data

The repository is public. Real values never enter a tracked file, an issue, a
pull request, a commit or a Discussion; the table of placeholders is in
[`CONTRIBUTING.md`](../CONTRIBUTING.md) and is the only list. Three things
enforce it with the same rules, compared by a unit test: `.gitleaks.toml` (the
`secrets` check, over the tree and the history), `tools/gh-discussion.py` and
`tools/deploy.py` (what they post). `tools/composer/Shots.ps1` holds back a
screenshot whose text matches.

Beyond the siblings' kinds (addresses, MAC addresses, e-mail addresses,
passwords, keys) this project refuses what a Matter sensor adds: a pairing code
in its printed, digits-only and QR forms, a Thread network key or dataset, a
fabric id, unique id or extended PAN id, and an IPv6 address outside the
documentation prefixes.

## 3. Sources

The author's drivers, in the order of authority he set: Hue, then Modern
Forms, then the Apple TV companion.

| Taken from | What |
| --- | --- |
| [c4-appletv-companion](https://github.com/corytron/c4-appletv-companion) at `9aaa899` | the base: its own scaffold, which is Hue's kit with Modern Forms' additions, cut down to a single driver |
| the same at `3b8734d` | the fixes made to that kit since: the Release workflow, the notes templates, the process documents, the fake Control4 runtime |
| the same at `d5e81e5` | the debugging window of `deploy/house.yaml` (`debug_until`) |
| [c4-hue-driver](https://github.com/corytron/c4-hue-driver) at `99ec9e0` | the deploy flow: the newest release is what the house should run, `tools/ship.sh`, a release's Announcements discussion; no desired-state pull request and no drift issue |

**Left out**, because nothing here needs it: the pyatv prototype, the GPU
tools (planned since, [`simulation.md`](simulation.md)), lua-openssl and the crypto modules, the icon tools (until there is an
icon), the OpenSSF Scorecard workflow, the end-to-end check (until there is a
fake Matter server to run it against), the lighting and AV guideline
checklists, and all research and design text of the siblings.

## 4. The skeleton driver

`aqara_matter.c4z` loads, shows `Driver Version` and `Debug Mode` and a
Documentation tab that says it is not ready, and does nothing else. It has no
proxy, connection, event or action: a released driver can never change those,
so they wait for the design contract. A `--dev` build adds the dev loop and
its `Dev Server` row. It is never installed on the house.

## 5. Checks

`tools/check.sh` runs them all, on the development machine and in CI
([`cicd-gitops-design.md`](cicd-gitops-design.md), sections 3 and 4). `main`
requires CI's four jobs.

## 6. Done

- `tools/check.sh --strict` passes (`powershell` in CI only, where `pwsh` is).
- `tools/build.sh` and `tools/build.sh --dev` each produce the package.
- CI is green on the pull request, and `main` is protected by its four jobs.
