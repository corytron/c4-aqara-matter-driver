# The docs folder

What each file is for. [`status.md`](status.md) is the single page of the
present; where another note disagrees with it about the present, `status.md`
and the code win.

The owner's manual is not here but in the driver, as its Documentation tab in
Composer:
[`src/aqara_matter/www/documentation.html`](../src/aqara_matter/www/documentation.html).
What each release changed is in [`CHANGELOG.md`](../CHANGELOG.md).

## Start here

- [`status.md`](status.md): what exists, what has been seen on hardware, and
  what comes next.
- [`design.md`](design.md): the design contract of the first version.
- [`simulation.md`](simulation.md): what is tested on a GPU before the code is
  written, why, and what the first run changed in the contract.
- [`presence-engine.md`](presence-engine.md): the presence engine, which works
  out from the positions who is up in a room and who is behind a door: its
  edge cases, rules and numbers, and what was measured. Off by default; Shadow
  only shows what it would report, On gives it to programming. What earlier
  rules measured is in
  [`archive/presence-engine-measured.md`](archive/presence-engine-measured.md);
  the stages of the first version that are done:
  [`archive/design-stages.md`](archive/design-stages.md).

## Edge cases

What can go wrong or surprise on each side, and what the driver should make of
it. Written before the design contract, which decides.

- [`edge-cases-matter-server.md`](edge-cases-matter-server.md): the connection
  to the server, restarts, stale and missed values.
- [`edge-cases-fp400.md`](edge-cases-fp400.md): presence, people count, enter
  and leave, zones, positions, power and Thread.
- [`edge-cases-control4.md`](edge-cases-control4.md): the motion sensor proxy,
  Director, Composer and the controller's network.

## Runbooks

How the work is done; kept in step with the tools. The hardware passes are
skeletons until the design contract.

- [`release-checklist.md`](release-checklist.md): what a build must pass before
  it is called good, how a release is named and cut, and how it reaches the
  house.
- [`dev-loop.md`](dev-loop.md): a development build that fetches its Lua from
  `tools/devserver.py`, runs queued actions and ships its log back, everything
  signed with the developer's key.
- [`composer-remote.md`](composer-remote.md): driving Composer Pro through a
  Claude Code session on the Windows machine, and the rules every brief carries.
- [`composer-checklist.md`](composer-checklist.md): the steps only Composer, a
  Navigator or the sensor can show, with a "Done" line per step.

## Process contracts

What the tools and workflows were built against.

- [`scaffold-design.md`](scaffold-design.md): the names, ports and placeholders,
  and what was taken from the author's other drivers.
- [`cicd-gitops-design.md`](cicd-gitops-design.md): the checks, the four
  required jobs, attested releases, and installs on the house.
- [`changelog-design.md`](changelog-design.md): the changelog's format, the
  release notes made from it, and the codename files.
- [`prerelease-design.md`](prerelease-design.md): betas for testers, before and
  after 1.0.
