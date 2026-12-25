# Release checklist: what a build must pass before it is called good

Written 2026-12-25 with the scaffold (#1), from the Apple TV project's
release checklist (itself the Hue project's,
[corytron/c4-hue-driver](https://github.com/corytron/c4-hue-driver),
`docs/release-checklist.md`). The owner's rule: after any code change that is
more than a text, test for functional regressions on the dev loop **and** on
the real system before the code is called good. Three passes, in this order
(then section 4 once after each firmware update of the sensor or new version
of the Matter server, and section 5 once after each controller OS upgrade);
every line is a check with its expected result. Results go into the build's
issue (hardware findings as comments), and [`status.md`](status.md) sums them
up.

**A skeleton until the design contract.** Section 0, "Naming", "How a release
is cut", "Deploy to the house" and "Prerelease" are complete: they are the
tooling the scaffold ships. Sections 1 to 5 name what must be checked on the
hardware and leave the property names, event names and exact texts to the
contract ([`design.md`](design.md)), which fills them in here and in
[`composer-checklist.md`](composer-checklist.md).

Two rules hold for every pass on the house (`CLAUDE.md`): nothing that needs
more than about a minute of waiting blocks a build (questions only time
answers are left to the real driver's log); and anything that changes what the
room's programming does runs only after the owner has said the room is free,
one step at a time, and puts the room back as it found it.

## 0. On this VM

- `tools/check.sh --strict --only lua-lint lua-test lua-limits shell
  python-lint python-test xml workflows secrets house changelog links
  doc-tabs` passes (every check but `powershell`, which needs `pwsh`; CI
  runs that one): `luacheck src tests tools` clean, `busted tests` green, no
  Lua function over 180 locals or 50 upvalues, the shell and Python tooling
  clean, every
  `driver.xml` well-formed, the workflows clean under actionlint and zizmor,
  gitleaks clean over the tree and the history of every local ref
  (branches, tags, stashes, remote-tracking refs: on the VM the check reads
  `git log --all`, so a stale ref holding old history fails it until it is
  removed) and nothing tracked under `local/`, `deploy/house.yaml` valid,
  `CHANGELOG.md` and the codename files valid, every link in the Markdown
  files and the Documentation tab working, and nothing in the Documentation
  tab that runs or fetches from outside the package. `tools/setup-checks.sh`
  first if a tool is missing.
- `tools/build.sh` (release) and `tools/build.sh --dev`: no release package
  holds `common/devloop.lua` or `common/devkey.lua` or a development-only
  module, and no release `driver.xml` a `DEV-ONLY` block (`tools/build.sh`
  refuses to package a release stage that still has one). Each dev package
  has the dev loop, carries the dev key as `common/devkey.lua` and is
  written 0600. The design contract adds the number of actions each build shows
  (`unzip -p build/aqara_matter.c4z driver.xml | grep -c '<action>'`).
  `build/manifest.json` names the build, the commit, `"dev": false` or
  `true`, and each package's checksum and size. Afterwards run
  `tools/build.sh` once more, so that no dev package stays in `build/`.
- `unzip -l build/aqara_matter.c4z` lists `LICENSE` and `NOTICE`
  (Apache 2.0, section 4), and `unzip -p build/aqara_matter.c4z
  www/documentation.html | grep -c '<!-- CHANGELOG -->'` is 0: the
  Documentation tab ends with the changelog rendered in place of its marker
  line.
- No LAN address, MAC address, Matter pairing code or id, Thread key, Control4
  device id, room or project name in `src/`, `docs/`, `tools/`, `tests/`: the
  `secrets` check (gitleaks with `.gitleaks.toml`) covers the tree and the
  history; the placeholders of [`scaffold-design.md`](scaffold-design.md),
  section 2, the documentation ranges and the published examples
  `.gitleaks.toml` names are the only ones allowed. Captures stay in
  `local/`.
- **The frame, before the first install of a version.** What the first
  device on a controller freezes can never be changed afterwards: the proxy
  (the skeleton has none; the design contract picks one, if any), the
  connections, the capabilities, event ids and names, the order of the
  variables, conditional and command names. Before the first install of v1 (its first beta included), and of any
  later version that adds to the frame, every row the design contract marks
  pending is settled by its check or left out where adding it later is
  allowed, in one pull request, and a spec compares the frame with
  `driver.xml`, failing on a change or a removal. A build that changes
  `<capabilities>` is deployed with `tools/deploy.py start --note` naming
  the reboot, and the changelog says so for dealers.

## 1. Dev loop on the house (a dev build)

Build the `--dev` package with `tools/build.sh --dev` from the commit under
test and install it through the Windows session the way `CLAUDE.md`
(Deploy) describes for a dev build: served by `python3 -I
tools/serve_install.py build/aqara_matter.c4z` (only that file, under a
random path, on port 8107 until it was downloaded; never `http.server` over
`build/` or `build/release/`), briefed with the URL and sha256 it prints,
recorded afterwards with `python3 tools/deploy.py record ... --no-manifest`
(or `--build <N>-dev`) as a development build ("Deploy to the house"
below). The device's `Driver Version` reads `<N>-dev`. `tools/devserver.py`
running (port 8106), the device's `Dev Server` set to the `host:port` it
prints, and `tools/devctl.py status` showing the driver polling
([`dev-loop.md`](dev-loop.md)). Then, through `tools/devctl.py run`, with
the shipped log as the evidence and the Matter server's own event stream as a
second witness (the contract names the lines, and the
dev-loop regression pass, `tools/regress.sh`, written with v1, scripts what
it can):

1. **Startup.** The driver connects to the Matter server, reads the room and
   every zone, and that first reading fires no enter or leave event.
2. **Someone walks in, crosses the zones and leaves:** one change per contact,
   in order, within the times the contract gives.
3. **The connection.** The Matter server restarted, the sensor unplugged and
   plugged back in: the driver says so, keeps the last state of every contact,
   and reads everything again when it is back.
4. **Zones changed in the Aqara app:** added, redrawn, removed.
5. **No error line** in the log through the whole session.
6. **Ending.** The session ends the same day with no dev build left driving
   the room (a release install, or the scratch device deleted as the brief
   says), and `deploy.py record` says what was installed.

## 2. Release build on the house (Windows session, Composer)

Install the release files from the GitHub release through `tools/deploy.py
start` and the brief it writes ("Deploy to the house" below); no "Restart
Director?" unless a capability changed (then the owner reboots the
controller from System Manager). The first install of the driver is not an
update: it adds the driver's devices; the contract says the order. Read:

1. `Driver Version` on every device of this driver = the build (a value
   ending in `-dev` is a development build, not the release); `Debug Mode`
   reads Off (a dev-loop session often leaves it On, and Director keeps the
   value through the release install).
2. The Properties page: no development-only rows (those between the
   `DEV-ONLY` markers of `driver.xml`, `Dev Server` among them); the rows
   and texts the contract lists; after an update, the settings are
   unchanged.
3. The Actions tab: the release's actions only, as many as section 0
   counts.
4. The Documentation tab opens, shows the manual and ends with the
   changelog.
5. The Lua tab of the device during the install: no `[ERROR]` line.
6. Connections and programming: every binding and every programming line
   that names the device are still there after the update in place.
7. The update itself fired nothing: no contact opened or closed because of it
   (a start or an update takes a first reading and never reports it as a
   change).

## 3. The owner, in the room

With the room free, one step at a time: walk in, stand in each zone, leave.
The programming on the room and on each zone runs once per change, and a
Navigator shows the same as the room. Then the same again: the main feature
works a second time, not only once.

## 4. After a sensor firmware update or a new Matter server version

Either can change what the driver reads. Before a build is called good on it:

1. The device's rows, before anyone touches the sensor: the driver reconnects
   by itself, every zone is still the zone it was, and nothing fired.
2. Sections 1 and 3 on the new version.
3. The versions and the result go into the build's issue and
   [`status.md`](status.md).

## 5. After a controller OS upgrade

Once per new controller OS version, before a build is called good on it:

1. `Driver Version` shows the build, not a "needs controller OS" text.
2. The network client the driver uses for the Matter server, through the dev
   loop in a scratch room (a throwaway dev device, deleted afterwards).
3. Sections 1 to 3 on the new OS.
4. The OS version and the result go into the build's issue and
   [`status.md`](status.md).

A build passes when every line reads as expected; anything else becomes an
issue naming the build number ([`status.md`](status.md) "Open" points at
it), and the release waits.

## Naming

- **Versions and tags.** A release is a version `X.Y`, tagged `vX.Y`,
  published as a GitHub release titled `X.Y "<codename>"` with the Release
  workflow's assets: every package of the manifest (today
  `aqara_matter.c4z`), `SHA256SUMS.txt`, `manifest.json` and the
  provenance in two forms ("How a release is cut" below). A later build of
  the same version is cut by running the workflow with that version again:
  it moves the tag and replaces the attached files. When a new version
  number starts is the owner's decision. A prerelease is `X.Y-beta.N`,
  whose tag never moves ("Prerelease" below).
- **Codenames.** Each X.Y has a codename, kept by every build and beta of
  that X.Y, in [`.github/codenames.json`](../.github/codenames.json), and a
  public blurb, one line that opens the notes of every build of the X.Y and
  says what the name means, in
  [`.github/codename-notes.json`](../.github/codename-notes.json). Both are
  added in one pull request before the first build of the X.Y, its first
  prerelease included. Both files start as `{}`: the Release workflow
  refuses every version whose X.Y they do not name, so nothing is released
  before 1.0 has its name and blurb. How a name is chosen is the owner's
  rule and never written in the repository.
- **Build numbers.** The driver file carries the build number, the commit
  count, as `Driver Version` (Control4 needs an integer there; a dev build
  shows `<N>-dev`); it is named in the release's `manifest.json`, in the
  release notes (step 4 below) and in the `Driver Version` the devices show.
  The README names no build and links to the Releases and Environments pages,
  and [`status.md`](status.md) names the build it describes.

**How a release is cut** ([`.github/workflows/release.yml`](../.github/workflows/release.yml); contract
[`cicd-gitops-design.md`](cicd-gitops-design.md), section 5):

1. Merge the code into `main`. Nothing is edited for the release itself.
2. Start the Release workflow (`tools/ship.sh X.Y` does this, then verifies
   the release for the house): on the repository's Actions page, **Release ▸
   Run workflow**, enter the version (`1.0`, `1.1`, ...). The workflow
   builds `main`'s head and, once the packages are built and attested, tags
   it `v<version>` itself, force-moving an existing tag, in the same run (a
   run that fails earlier leaves the tag where it was). Pushing the tag by
   hand (`git tag -f -a vX.Y -m "X.Y" <commit on main>`, `git push --force
   origin vX.Y`) starts the same build; a tag that is not on `main` is
   refused.
3. The workflow's tag job checks the tag; its test job lints and tests with
   the pinned luarocks tools; its build job, on a fresh runner where no rock
   was installed, builds with read-only access and the pinned packager; its
   publish job, which runs no third-party code, checks what the build job
   handed over, compares every packaged file with the commit, signs the
   provenance and attaches to the release of the tag, creating it when
   missing (with its Announcements discussion), with the title and notes
   written from `CHANGELOG.md` (step 4):
   every package of `manifest.json`, `SHA256SUMS.txt`, `manifest.json` (tag,
   version, build, commit, build time, each package's sha256 and size),
   `attestations.sigstore.json`, the signed build provenance, and
   `aqara-drivers.intoto.jsonl`, the same provenance as in-toto JSON
   lines. A run for a moved tag replaces every file.
4. The release's title and notes come from [`CHANGELOG.md`](../CHANGELOG.md)
   on every run ([`changelog-design.md`](changelog-design.md)): before
   dispatching, make sure its `## Unreleased` entry lists what this build
   changes (a run with an empty entry fails in the build job, before
   anything is published), and for the first build of a new X.Y that its
   codename and blurb are in the two codename files (the workflow's first
   job refuses a run without them, before anything is built). Before the
   first release, read the "What you get" and "Requirements" of
   [`.github/release-notes.md`](../.github/release-notes.md) against the driver and the design contract (the
   scaffold wrote them before either existed) and add the OS and Composer
   versions section 2 passed on. Check the release page: five assets with
   one package, the title `<version> "<codename>"`, the notes' first heading
   with this build and the blurb as their first paragraph. After the
   release, a pull request runs `python3
   tools/changelog.py stamp --version X.Y --build N --date YYYY-MM-DD`, so
   `CHANGELOG.md` names the build that was published, and the Documentation
   tab ends with the same list.
5. Nothing is built on the VM for an install: the house gets these same
   files, downloaded from the release by `tools/deploy.py start` (next
   section).

## Deploy to the house

The house installation is run from the repository (contract
[`cicd-gitops-design.md`](cicd-gitops-design.md), sections 6 and 7):
the newest GitHub release is what the house should run, a GitHub Deployment
on the environment `house` is the observed state, and
[`deploy/house.yaml`](../deploy/house.yaml) keeps only the drivers a release
must carry and the settings the Windows session reads back. The Composer
click stays with the Windows session and is never automatic, since the
controller has no install API. There is no desired-state pull request.

1. **Cut and verify in one command.** `tools/ship.sh X.Y` (or `X.Y-beta.N`;
   `--note TEXT` for the brief) starts the Release workflow, waits for that
   run, runs `deploy.py start --tag vX.Y` (step 3) and prints where
   `BRIEF.md` is.
2. **Add a driver to `deploy/house.yaml`** only when a release ships one it
   does not list (`start` refuses until the file names exactly the release's
   packages): an ordinary pull request, checked offline by CI's `house` check
   (`python3 tools/deploy.py validate`; `validate --online` compares it with
   the newest release).
3. **Prepare and record the intent.** On the VM, `python3 tools/deploy.py
   start`, with `--note "changes <capabilities>: the owner reboots the
   controller from System Manager after the install"` when the build changes
   a `driver.xml` `<capabilities>` block, and `--supersede` when an earlier
   deployment is still in progress. It downloads `manifest.json`,
   `SHA256SUMS.txt` and every package the manifest names from the release
   into `build/release/<tag>/`, verifies every sha256 against both files;
   that the manifest names this tag, says `dev: false`, and carries the
   tag's commit; that the tag's commit is on `main`
   (GitHub's compare of the commit with `main`); and that each package's
   provenance attestation verifies with `gh attestation verify <file>
   --repo corytron/c4-aqara-matter-driver --signer-workflow
   corytron/c4-aqara-matter-driver/.github/workflows/release.yml
   --source-digest <commit> --deny-self-hosted-runners --format json`, its
   certificate naming `refs/heads/main` or `refs/tags/<tag>` and the tag's
   commit, so the Release workflow and nothing else signed it, from that
   commit and nothing older. It then creates the Deployment with status
   `in_progress` and writes `build/release/<tag>/BRIEF.md` (which names the
   signer and the gh that checked it) and `deployment.json`. A
   manifest whose `tag` is not this tag or whose
   `dev` is not `false`, a commit off `main`, a package without an
   attestation or whose attestation fails, and a deployment of `house`
   still in progress (without `--supersede`) are refused. The check needs
   gh 2.102.0 or newer (2.51.0 to 2.101.0 match only the start of the
   workflow path, GHSA-wjmr-j3rp-mh2g; Ubuntu's own gh has no `gh
   attestation`), and `start` refuses an older one. Without `--tag` it
   takes the newest release, never a prerelease.
4. **Send the brief.** `BRIEF.md` goes to the Windows Composer session as it
   is ([`composer-remote.md`](composer-remote.md)): the GitHub download URL
   and sha256 of every file, the PowerShell that fetches them into
   `C:\c4-aqara\drivers\<tag>\` and checks them with `Get-FileHash`, the
   Composer steps (Driver ▸ "Add or Update Driver or Agent…", every package
   at once, in place, never delete and re-add a device; "Overwrite Driver or
   Agent?" with "Current version is newer", once per package, answered Yes
   when the house runs a newer dev or feature-branch build), what to read
   back, the note, and the standing-approval sentence. It carries no LAN
   address, MAC address, pairing code or Matter id.
5. **What the Windows session reads back.** Every device's `Driver Version`
   equals the build (a value ending in `-dev` is a development build, not
   the release), and no `Dev Server` row; `Debug Mode` and the other
   properties `deploy/house.yaml` names match it; no `[ERROR]` line in a
   device's Lua tab during the install; and whether Composer asked "Restart
   Director?". If it did, the build changed capabilities: answering Yes
   loads nothing, the owner **reboots the controller from System Manager**
   (it runs elevated; the Windows session cannot operate it), and the
   session reads `Driver Version` again afterwards.
6. **Record the result.** `python3 tools/deploy.py done --devices <count>`
   (with `--note` for anything worth keeping) re-reads the release's
   manifest, refuses when its assets changed since `start`, sets the
   deployment to `success`; `python3 tools/deploy.py failed --note "<what the
   session saw; which build the house still runs>"` sets it to `failure`
   with the note. Both read
   `build/release/<tag>/deployment.json`; `--deployment ID` names the
   deployment instead.
7. **Check.** `python3 tools/deploy.py status` exits 0 when the observed
   install is the newest release's build (3 when not, 1 on an error), and the `house` environment
   on the
   [Environments page](https://github.com/corytron/c4-aqara-matter-driver/deployments/house)
   lists every install, newest first. [`status.md`](status.md) and the
   README point there rather than naming the build.

An install made any other way is recorded after the fact with `python3
tools/deploy.py record --tag vX.Y --build N --at <ISO 8601 time with
offset, such as 2026-12-20T21:04:00-05:00> --note "..."`, so that the
observed state stays true. Without `--no-manifest` that is the release's
own packages installed by hand: its manifest must carry build N. A build
the release does not carry (a `--dev` build for the dev loop, a
feature-branch build for a hardware test; served by
`tools/serve_install.py`) takes `--no-manifest`, or `--build N-dev` as its
device shows it, and `--commit <sha>` names its commit (before the first
release, `--commit` without `--tag`): it is recorded as a development build
with no package hash, whatever its build number, and `status` shows the
house off the newest release until a release is installed again (`CLAUDE.md`, Deploy).

## Prerelease

A prerelease puts a build in a tester's hands, or on the house, before the
release that carries it (contract [`prerelease-design.md`](prerelease-design.md)).
It is built, checked, attested and published as a release is ("How a
release is cut" above), from `main` only. What differs:

1. **Version and tag.** `X.Y-beta.N`: `X.Y` is the version still to come,
   later than every version in `CHANGELOG.md`, and `N` counts from 1, a new
   number for every build a tester gets. Start the Release workflow with
   that version (Release ▸ Run workflow ▸ `1.0-beta.1`): it tags `main`'s
   head `v1.0-beta.1`. The tag never moves, so a version whose tag exists
   fails before anything is built; take the next `N`. A prerelease carries
   its X.Y's codename and blurb; a new X.Y needs both in the codename files
   first, or the workflow refuses it. A prerelease may come before the first
   release, as `1.0-beta.N`: its notes then follow no release, and they
   say how to remove the driver rather than send a tester back to
   release files
   ([`prerelease-design.md`](prerelease-design.md#7-a-prerelease-before-the-first-release)).
2. **Changelog.** Nothing changes in `CHANGELOG.md`: the notes come from the
   same `## Unreleased` entry, which holds everything since the last
   release, and a prerelease is never stamped (`changelog.py stamp` refuses
   one); the release lists it all later. An empty `Unreleased` fails the
   run, as for a release.
3. **What GitHub shows.** The release is marked Pre-release and never
   Latest, so `releases/latest` and the README's download links keep serving
   the release (before 1.0 they have none to serve). Check the title,
   `1.0 beta 1 "<codename>" (build N)`, the Pre-release mark, and the
   assets: every package, `SHA256SUMS.txt`, `manifest.json` and the two
   provenance files. The notes come from
   [`.github/prerelease-notes.md`](../.github/prerelease-notes.md): the
   blurb of its X.Y, what it is, the release it follows (or that there is
   none yet), the changes, how to install, how to go back, where to report,
   how to verify, the license.
4. **Feedback.** The tester gets the release page's link. Reports come
   through the "Beta feedback" issue form
   ([`.github/ISSUE_TEMPLATE/beta-feedback.yml`](../.github/ISSUE_TEMPLATE/beta-feedback.yml),
   label `beta-feedback`);
   feedback that arrives another way is filed with the same form, with
   "Reported another way" filled in. A fix is an ordinary pull request, then
   the next beta number.
5. **The house**, when it runs the prerelease too: `tools/ship.sh 1.0-beta.1`
   cuts it and runs `deploy.py start --tag v1.0-beta.1` ("Deploy to the
   house" above), and the brief says it is a prerelease. Going back to a
   release is `deploy.py start --tag vX.Y` for that release; before 1.0 the
   way back is the driver's devices removed
   ([`prerelease-design.md`](prerelease-design.md#7-a-prerelease-before-the-first-release)),
   which the Windows session does.
6. **The release.** When testing is done, cut `X.Y` itself ("How a release
   is cut"): its notes carry the same `Unreleased` entry, and a
   pull request after it stamps `CHANGELOG.md`.
