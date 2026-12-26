# Security policy

This is a personal project for one Control4 home, offered as is under the
Apache License 2.0. Security reports are welcome all the same and are
handled in good faith, on a best-effort basis.

## Supported versions

**None yet: there are only prereleases** (2026-12-26). Once there is a release,
only the **latest release** on the
[Releases page](https://github.com/corytron/c4-aqara-matter-driver/releases)
is supported: the `.c4z` files attached to it, identified by the
build number it shows as **Driver Version** in Composer. Older builds get no
fixes; update in place through Composer's *Add or Update Driver or Agent...*. Prereleases for testers
(`X.Y-beta.N`) are not supported versions: what you find in one goes to its
Beta feedback form, or, when it is security-sensitive, privately as below.
Development builds (`tools/build.sh --dev`) are for the developer's own test
system, carry the developer's dev-loop key, and are never supported as a
production driver; their Driver Version reads the build number followed by
`-dev`, so one can be told from the release of the same number.

## Reporting a vulnerability

Please do not open a public issue for anything security-sensitive. Use
GitHub's private vulnerability reporting on this repository (**Security >
Report a vulnerability**, or
<https://github.com/corytron/c4-aqara-matter-driver/security/advisories/new>).
If that is not available to you, contact the author privately through his
GitHub profile, [@corytron](https://github.com/corytron), instead of
posting details anywhere public.

Include the build number (Driver Version), the Control4 OS version, the
version of the Matter server, what you found and how to reproduce it. Replace
your LAN addresses, Matter pairing codes and ids with the placeholders
([CONTRIBUTING.md](CONTRIBUTING.md) lists them). Never send a Thread network
key or dataset, or the Matter server's storage: whoever holds them can join
your networks.

## The threat model

The design contract ([`docs/design.md`](docs/design.md)) settles what the
driver sends and accepts; this section is rewritten when it does. What is
known already is what the pieces around the driver offer.

### The Matter server has no login

The driver talks to [matterjs-server](https://github.com/matter-js/matterjs-server),
which you run yourself. Its WebSocket and its web dashboard ask for **no
password** and are not encrypted. Whoever can reach that port can read every
Matter device paired with it, control those devices, pair new ones and remove
them. So:

- Keep the port on your home network. Never forward it through your router,
  and never publish it through a tunnel or a reverse proxy.
- A presence sensor says who is home. Treat the server's data directory and
  its backups as private: they hold the keys of your Matter network.
- Pair with this server only what the driver needs. The sensor can stay paired
  with the Aqara app, or another Matter controller, at the same time.

That is the server's own threat model and not this driver's; the driver
cannot make the server safer than it is.

### What counts already

- **What the driver talks to.** A release build is meant to talk to the one
  Matter server whose address the dealer typed, and nowhere else: not to
  Aqara, to a cloud service or anywhere on the internet. A way to make it talk
  to anything else, or open a port on the controller, counts.
- **What the driver asks the server for.** It is meant to read, and never to
  pair, remove, rename or update a device, or change a sensor's settings,
  unless the contract names that request and the click behind it. A way to
  make it do so counts.
- **What the driver accepts from the network.** The server's answers cannot be
  authenticated, so anything at that address can send them. What the driver
  takes in is to be bounded before it is used (lengths, nesting, numbers) and
  cleaned before it reaches a Composer row or the log, so that an answer
  cannot forge a log line. A crafted message that crashes or hangs the driver
  or the controller counts.
- **What reaches the driver from inside Control4.** Control4 does not tell
  a driver which driver sent it a command, so any driver in the same
  project, or programming, can send the device commands, and the driver
  cannot authenticate them. The controller, and whoever can change its
  project in Composer, are inside the trust boundary. Composer's actions
  run only when they arrive as Composer sends them (`LUA_ACTION`); a bare
  command of the same name runs nothing. No command may make the driver send a
  message of the caller's choosing to the Matter server.
- **The development loop.** Development builds (`--dev`) fetch driver code
  from a developer's machine (`tools/devserver.py`, port 8106, plain HTTP on
  the LAN) and run actions queued with `tools/devctl.py`. The controller
  acts only on bundles and command lists signed with HMAC-SHA256 under the
  developer's dev key, which never crosses the wire, and the server's admin
  token is new at every start; but each development package carries the
  key, so a development package is never handed to anyone and never
  installed as the production driver. A development or test package is
  served to the controller only for the one download of its install, from a
  temporary folder under a random path (`tools/serve_install.py`). A
  release build carries none of it: not the dev-loop module, the key, the
  development commands or the development-only parts of `driver.xml`, and
  `tools/build.sh` refuses to package a release build that still has one,
  or a call that opens Composer's Lua command window; a release build
  locks that window when it starts (`C4:AllowExecute(false)`), since
  Director leaves it open otherwise. A released package that carries any
  of it, a release build whose Lua command window runs code, or a way to
  make a release build fetch or run code from the network is a
  vulnerability.
- **Private data leaving the house.** Addresses, pairing codes and Matter and
  Thread ids and keys are the owner's. The project's own tooling refuses them,
  e-mail addresses and passwords written beside their name in what it posts to
  GitHub (`tools/gh-discussion.py`, `tools/deploy.py`), the screenshot tooling
  in what it lets out of the Windows machine (`tools/composer/Shots.ps1`), and
  the `secrets` check in the repository. A way past any of them counts.
- **The release packages.** A package attached to a release that was not
  built and attested by the Release workflow from `main`, or a way to make
  that workflow build from anything else, counts.

Not covered here: Control4 OS, Composer Pro and Director belong to Snap One;
the sensor, its firmware and the Aqara app to Aqara; matterjs-server to its own
project. Report problems in them there.

## What is checked automatically

Set up with the repository on 2026-12-25; [`docs/status.md`](docs/status.md)
says which of it is switched on today.

- **Secrets and private data.** Every pull request and every push to `main`
  runs `gitleaks` with the repository's rules (`.gitleaks.toml`) over the
  working tree and the git history of the commit under test; locally,
  `tools/check.sh` runs the same rules over the tree and the history of
  every local branch and tag, and fails if git tracks anything under
  `local/`, where the author keeps his private notes and captures. A real key,
  token, private key, LAN or IPv6 address, MAC address, Matter pairing code or
  id, Thread key or dataset, e-mail address, or password or serial number
  written beside its name fails it. GitHub's secret
  scanning and push protection are on as well.
- **The Documentation tab.** Composer shows the driver's Documentation tab
  in a web view, so the `doc-tabs` check (in `tools/check.sh` and CI's
  tooling job) refuses a script, a frame, an embedded object, an `on…=`
  attribute, or a source or stylesheet that is not a relative path in it.
- **Code scanning.** GitHub's CodeQL default setup scans the Python tooling
  and the workflows on every pull request, every push to `main` and weekly.
  After each push to `main` the code scanning triage workflow waits for the
  scans of that commit and keeps one issue labelled `security`, *Code
  scanning: N open alert(s) on main*: opened when alerts appear, updated
  when the set changes, closed when none remain. It never dismisses an
  alert: the maintainer fixes each through a pull request or dismisses it
  with its reason, and checks secret scanning alerts separately, since the
  workflow's token cannot read them. CodeQL has no Lua support: the driver
  is covered by luacheck and the busted specs.
- **Pinned dependencies.** Every GitHub Action in the workflows is pinned to
  a full commit SHA. Dependabot proposes updates once a week, grouped, no
  sooner than 7 days after an upstream release (its cooldown; security
  updates are not delayed), and Dependabot security updates are on. Action
  updates merge on their own once the four required checks pass; updates of
  the Python check tools, pinned with the sha256 of every file in
  `tools/requirements-checks.txt`, are reviewed by hand. Snap One's packager
  and the luarocks tools are pinned in the workflows (a commit, exact
  versions) and moved by hand after reading their changes.
- **Build provenance.** The Release workflow checks the tag, lints and tests
  in one job, and builds the package from a clean checkout in another,
  which installs none of the lint and test tools; all of them have
  read-only access. A last job, which runs no third-party code, compares
  every packaged file with the commit it was built from, then signs one
  build-provenance attestation for the package; the bundle is also attached
  to the release as `attestations.sigstore.json`, and its in-toto envelope
  as `aqara-drivers.intoto.jsonl`. Verify a download with

  ```sh
  gh attestation verify aqara_matter.c4z --repo corytron/c4-aqara-matter-driver \
    --signer-workflow corytron/c4-aqara-matter-driver/.github/workflows/release.yml \
    --source-digest <commit> --signer-digest <commit> --deny-self-hosted-runners
  ```

  where `<commit>` is the `commit` from the release's `manifest.json`, and
  check the checksum against `SHA256SUMS.txt`. The two digests tie the
  package to the commit it was built from and to that commit's own Release
  workflow. Use GitHub CLI 2.102.0 or newer: `--signer-workflow` is what
  makes the Release workflow the only accepted signer, and older versions
  either lack it or match only the start of the workflow's path
  (GHSA-wjmr-j3rp-mh2g). `tools/deploy.py start` runs the same check before
  an install on the author's house, checks that the tag's commit is on
  `main`, and refuses a package that fails any of it. A package that fails
  either check was not built by this repository's Release workflow: do not
  install it, and report it.

## What to expect

A personal project: no service level, no bounty. The author reads reports
as soon as he can, confirms receipt, and fixes a confirmed problem in a new
build on the Releases page, with a release note saying what changed. You are
credited there if you want to be. Please allow a reasonable time before
publishing details.
