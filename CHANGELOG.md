# Changelog

Every release of the Aqara Matter driver for Control4
(`aqara_matter.c4z` and `aqara_presence.c4z`), newest first, with what changed since the release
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
  not connected when it is not (#1, #10).
- **Aqara Presence Sensor** (`aqara_presence.c4z`): a Control4 motion sensor
  for the room and one for each zone drawn in the Aqara app, made by **Add
  Sensor** on the Actions tab of Aqara Matter. While the sensor or the server
  cannot be reached they keep their last state, and the events Offline and
  Online say so. **Empty Delay** keeps a room occupied for longer (#11).
- The presence sensors also tell how many people there are, the light level and
  whether anybody moves, as variables, conditions and events, and pass on the
  sensor's own events: entered, left, approached, moved away, and from or to
  which side. Events the sensor stored during a gap in the connection and hands
  over later are left out. While a video source is on in the room, the event for
  the light level takes a larger step, so a film does not fire it all the time
  (#12, #21, #23).
- **Keep Still People** (off by default) keeps somebody in the people count whom
  the sensor drops after 5 minutes in an interference area. It keeps a fan that
  was taken for a person too, so it is for places where people really lie or sit
  in such an area. The manual says what to do when the count is wrong (#34, #38).
- **Re-link Device** on the Actions tab of Aqara Matter connects a device to
  another zone and keeps its programming. It is for zones that were drawn again,
  for example after the sensor was moved (#45).
- New condition **Dark For** on the room's device: "if it has been dark for 60
  seconds" in one line, without a timer or a variable. **Dark Below (lux)** sets
  what counts as dark (#40).
- Both drivers have their own icon in Composer: a square hub with the Matter mark
  on it for Aqara Matter, and the FP400 with its blue light for the sensors
  (#25, #35).
- **Presence Engine** (experimental, off by default) works out from the sensor's
  positions who is up and walking about a room and who is behind a door, for two
  or more people, and tells a person from a pet. Give each zone a **Zone Role**
  (Rest, Path Door, Room Door) and set **Presence Engine** to Shadow on the
  room's device. In Shadow it only shows what it would report, in **Engine
  State** and in the log, and changes nothing that programming can see. Set to
  **On**, programming hears it too: the room's device gets the variable
  Somebody Up with the events Somebody Is Up and Nobody Is Up, and the device
  of each door's zone gets Door In Use and People Behind Door with the events
  Door In Use and Door Free. When the engine stops speaking for a device, a
  signal that was on ends with its event, so a light raised on it comes down
  again (#55). Its
  signals hold for a while after the last walker instead of dipping, a dot the
  sensor leaves where nobody is stops counting after two minutes, and a pet at
  a door is not taken for the person behind it. A machine that runs on one
  spot, such as a humidifier, is nobody: a dot counts only once it
  has moved 50 cm from where it was first seen, and one that never pauses is
  named in the log as a thing and ignored (#47). Somebody who comes out of a
  Path Door and looks small for the first steps is counted out once they look
  like a person, so the door does not stay in use for half an hour (#58).
  Somebody who comes out of a Path Door or Room Door and returns little there is
  now also counted out when they pass the side of a Rest zone and look like a
  person there; before, the door stayed in use until **Forget After** ran out. A
  pet that comes out and passes there can count a person out hardly more often
  than before (#84).
  Somebody who steps off a bed is up about a quarter of a second sooner: their
  first steps beside the bed now count once they are 30 cm away from it (#60).
  Whoever keeps going is up another tenth of a second sooner: two strong steps
  away from the bed are enough, and beyond the range where size can be told,
  three steps and 45 cm. A sleeper or a pet that moves like that beside the bed
  is up as well (#70).
  Somebody Is Up no longer ends on a person who comes back into view far from
  the sensor just as the wait after the last walker runs out: it waits while
  something out on the floor stirs that has not shown itself small, for up to a
  minute more. A pet or a machine far out can hold it that much longer too (#72).
  Somebody Up ends 45 seconds after the last walker instead of 60, so a light on
  it goes out sooner once everybody has lain down (#76).
  **Forget After (minutes)** on the device of a door's zone sets how long the
  door keeps somebody the engine did not see come out, 1 to 120 minutes. It is 30
  unless you change it, as before; a closet can do with less (#71).
  A Room Door counts a person behind it only when the engine saw them walk
  there. Something that only shows in the doorway and is gone, such as a pet
  slipping in next to the sensor, keeps the door in use for five minutes at
  most instead of half an hour, and whatever walks out ends it (#64). What a reading of the
  sensor changes is told the moment it arrives, a tenth of a second sooner on
  average than before (#68).
  Somebody who comes in by a door far from the sensor no longer waits in the
  dark until they have walked 75 cm: mark the squares at that door as entry and
  exit in the Aqara app, and Somebody Is Up comes with the second reading that
  shows them there. It comes for somebody who only stands at that door as well.
  Marks at the zone of a Path Door or Room Door do nothing here, and with
  nothing marked everything is as before (#81).
  The engine times each
  reading by the sensor's own clock and looks at every reading, so who it
  takes for a person and whom it counts no longer depends on how promptly a
  busy controller hands the readings over; what a late reading shows is still
  told late. With **Debug Mode** on, the log also names each reading the
  engine was given, when, and the sensor's time for it (#52).

### Fixed
- A setting of a presence device that was changed while the Aqara Matter
  driver was not running (during its update, for one) was not heard until the
  device started again: Keep Still People, Zone Role and the Presence Engine's
  two settings. The driver now tells each device the settings it has kept, and
  a device with others says them again (#55).
- A zone drawn in the Aqara app later could be left out by the Presence Engine
  ("its squares are not known") and had no type, because the Matter server went
  on holding an old list of zones. The driver now reads the list from the sensor
  itself (#50).

### Known limits
- Positions of people cannot be used in programming yet (#13).
- A sensor that is replaced by another one needs new devices: there is no way yet
  to give the old devices a new sensor (#14).
- The people count is the sensor's own. Two people who lie close together can
  count as one, and a ceiling fan can count as a person. Do not build anything on
  the exact number yet (#33).
- Used in one house so far, with one FP400 (firmware 1.2.0.6), matterjs-server
  1.6.2 and an Apple TV as the Thread border router. Not tried yet: a restart of
  the whole controller, an unplugged network cable, and a server address given as
  a name (#10).
