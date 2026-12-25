# Composer checklist

What only Composer, a Navigator or a walk through the room can show, as steps for the owner and the Windows session
([`composer-remote.md`](composer-remote.md)); each step is also a brief for
that session. A **Done** line under a step says when it was checked on the
house and what it showed, in the words of that day; **Open** means it has
not been checked yet. Step numbers never change once written, because
issues and Discussions cite them. What runs on the house and what is open
overall is [`status.md`](status.md); the engineering record behind each
result is [`design.md`](design.md).

**A skeleton (2026-12-25), to be completed by the design contract.** No build
of this driver exists to check yet. Section A holds the steps every driver
needs; the sections after it say what this driver's steps will check, and the
contract ([`design.md`](design.md)) writes them as numbered steps, with the
property names, action names and exact texts to expect.

## Before you start

- **Release builds.** A release reaches the house from GitHub
  ([`release-checklist.md`](release-checklist.md#deploy-to-the-house)):
  `tools/deploy.py start` writes the brief, and the Windows session
  downloads the package of the release from its GitHub URL (checksum
  checked) and installs it (step 1). A development build goes on the house
  only when the developer asks for a test (its `Driver Version` ends in
  `-dev`), and a release replaces it afterwards.
- **Capability changes need a reboot.** If an install makes Composer ask
  "Restart Director?", answer Yes, but it does not restart Director: the
  device keeps its old capabilities until you reboot the controller from
  System Manager (Tools > System Manager; it runs elevated, so only you can
  operate it). Then choose File » Refresh Navigators. Builds that change
  only Lua or connections take effect at once. Composer has no "Restart
  Director" command of its own.
- **Logs.** A device's Lua output is in its **Lua** tab in Composer. When a
  step asks for it, set that device's `Debug Mode` to On first and back to
  Off afterwards. A release build ships nothing to the VM; a development
  build ships its log to the dev server ([`dev-loop.md`](dev-loop.md)).
- **The room is the house's.** A step that changes what the room's
  programming does, or that needs someone to walk in and out, runs only when
  you have said the room is free, one step at a time, and ends with the room
  as it was found.
- A quoted property or result text is the exact text to expect; `<…>`
  stands for a value that varies, or for a text the design contract has not
  written yet. Where a step does not quote, paste what you see.

The house on 2026-12-25 ([`status.md`](status.md)): nothing of this driver
installed.

## A. Install and update

1. Driver » "Add or Update Driver or Agent…", select
   `aqara_matter.c4z` of the release, Open. For an update, expect
   "Update Succeeded: Drivers or agents were successfully updated:
   aqara_matter.c4z" (the text Composer Pro 3.4.2 shows for the
   owner's other drivers), and within a minute every device of this driver
   showing the new `Driver Version`; what Composer shows for the first
   install is recorded at the first install. A right-click "Update Driver"
   is only for reloading the same version ("Versions are equal. Do you want
   to overwrite…?").
   - **Open.**
2. The update is **in place**. Never delete and re-add the device: a
   re-added device has a new device id and an empty store, and its connections
   and every programming line that names it are gone. Expect the device's
   properties to read as before the update, `Debug Mode` unchanged, and the
   update to fire nothing: no contact opens or closes because of it.
   - **If Composer asked "Restart Director?"**: reboot the controller as
     described under "Before you start", wait until Composer has Director
     again, choose File » Refresh Navigators, then check this step again.
   - **Open.**

## To come with the design contract

The contract numbers these steps from 3 on, under the sections below.

- **B. Adding the driver:** the device added to a room, the Matter server's
  address typed, the sensor found; the name told apart from other makers'
  drivers in the Items search ("Aqara Matter", manufacturer "corytron
  (community)").
- **C. Properties:** `Driver Version` (the build number, as on the Releases
  page) and `Debug Mode` (Off), and the status rows the contract adds, each
  with its text.
- **D. The room and its zones:** someone walks in, moves between zones and
  leaves: the contacts, events and variables follow within the times the
  contract gives.
- **E. Zones changed in the Aqara app:** one added, renamed, redrawn and
  removed: what Composer shows, and that no programming moves to another zone.
- **F. Light, people count and activity** in the device's rows and variables.
- **G. Offline:** the Matter server stopped, the sensor unplugged, the Thread
  border router off: what the device reads for each, and that nobody is
  reported as having left.

## What to paste back

For each step: the property texts as shown, what the Navigator and the room
did, the times where asked, and the Lua output of the
device a step names (its Lua tab in Composer). When something differs from
the expectation, the exact wording matters: it tells us which code path
ran. Replace addresses, MAC addresses, Matter pairing codes and ids, Control4
device ids and room names with the placeholders of
[`scaffold-design.md`](scaffold-design.md), section 2; never paste a key.
