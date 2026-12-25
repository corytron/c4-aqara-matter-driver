## {release} beta {beta} "{codename}" (build {build})

{codename_note}

**A prerelease for testing**, not a release: version {version}, built {date}, with what is coming in {release}, published so that it can be tried before it is released.
<!-- if stable -->
GitHub marks it Pre-release and never Latest, so the project's download links keep serving the stable release.
<!-- end if -->
<!-- if no stable -->
GitHub marks it Pre-release and never Latest; the project has no stable release yet.
<!-- end if -->

<!-- if stable -->
It follows the stable release [{stable}](https://github.com/corytron/c4-aqara-matter-driver/releases/tag/v{stable_version}). The changes below are everything since then: they are what to try.
<!-- end if -->
<!-- if no stable -->
It comes before the first release of this project: there is no stable release to compare it with ("Going back" below says how to remove it). The list below is everything the driver does so far: it is what to try.
<!-- end if -->

<!-- if stable -->
### Changes since {stable_version}
<!-- end if -->
<!-- if no stable -->
### What to try
<!-- end if -->

{this_build}

### Install

Install every `.c4z` file of this prerelease through Driver ▸ "Add or Update Driver or Agent…" in Composer Pro, updating every Aqara Matter device in place; never delete and re-add one (that loses its settings and every connection and programming line that names it). When the changes above say the driver's capabilities changed, reboot the controller from System Manager afterwards: on OS 3.x, Composer's "Restart Director?" does not load them.
<!-- if no stable -->
The first time there is no device to update yet: the Matter server must be running with the sensor paired to it, then add an Aqara Matter device to the room. The driver's Documentation tab says each step.
<!-- end if -->

### Going back

<!-- if stable -->
Install every `.c4z` file of the [latest stable release](https://github.com/corytron/c4-aqara-matter-driver/releases/latest) the same way: through "Add or Update Driver or Agent…", in place, never deleting an Aqara Matter device. Going back to an older build has not been tested yet, so afterwards read the device's properties and walk through the room and its zones rather than assume. A driver that only this prerelease has is not among those files: delete its devices in Composer if you go back for good. Programming lines that use a command, an event, a variable or a condition that only this prerelease has point at nothing after going back: disable or delete them first.
<!-- end if -->
<!-- if no stable -->
There is no stable release to go back to yet: disable or delete the programming lines that name this driver's devices, then delete the devices. The sensor stays paired with the Matter server and with the Aqara app; neither is touched.
<!-- end if -->

### Feedback

Report what you tried and what you saw with the [Beta feedback form](https://github.com/corytron/c4-aqara-matter-driver/issues/new?template=beta-feedback.yml), or tell the person who sent you this link. Replace LAN addresses, Matter pairing codes and ids with placeholders, and never paste a Thread key or dataset. Report a security problem privately, as the [security policy](https://github.com/corytron/c4-aqara-matter-driver/security/policy) says, never in an issue.

### Verify a download

```sh
sha256sum -c SHA256SUMS.txt
for f in *.c4z; do gh attestation verify "$f" --repo corytron/c4-aqara-matter-driver --signer-workflow corytron/c4-aqara-matter-driver/.github/workflows/release.yml; done
```

`gh` 2.102.0 or newer, in the folder that holds every file of the prerelease. `manifest.json` names the build, the commit and each package's sha256.

### License

Apache License 2.0 (LICENSE and NOTICE travel inside each `.c4z`). Aqara is a trademark of Lumi United Technology Co., Ltd. Matter is a trademark of the Connectivity Standards Alliance and Thread of the Thread Group, Inc. Control4, Composer and DriverWorks are trademarks of Snap One, LLC. This project is not affiliated with, endorsed by or supported by any of them.
