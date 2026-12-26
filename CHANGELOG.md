# Changelog

Every release of the Aqara Matter driver for Control4
(`aqara_matter.c4z`), newest first, with what changed since the release
before it, written for the people who install and use it. A version X.Y is
the GitHub release tagged `vX.Y` and has its own name, which every build of
it keeps; the release notes say what the name means. A version can be
published as several builds: the build number is the commit count of the
released commit and the Driver Version that Composer shows for the device,
and a newer build of a version replaces the files of its release. Unreleased
collects what the next release changes. Prereleases for testers
(X.Y-beta.N), development builds and builds installed only for tests are not
listed; what a prerelease brought is in the release that follows it.

## Unreleased

### Added
- **Aqara Matter** (`aqara_matter.c4z`), the first driver of the project,
  connects to a Matter server on the home network and shows how many Aqara
  presence sensors and zones it finds, what needs attention, and why it is
  not connected when it is not. It does not add motion sensors to Control4
  yet (#1, #10).
