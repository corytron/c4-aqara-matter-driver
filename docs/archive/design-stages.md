# The stages of the first version

Moved out of [`../design.md`](../design.md) §8, which keeps the stages that are
left, one finding from its §10 and the look of the icons from its §5.8. Section numbers and decisions (D) are those of that page.

Each is one issue and one pull request, tested before the next starts.

| Stage | Content | Shown by |
| --- | --- | --- |
| 0 | linksim (G1) as a proper tool, with recorded histories | each deliberate mistake is caught |
| 1 | frames, client, model | the recorded histories, framefuzz (G2), unit tests, and a run against the server with a virtual sensor |
| 2 | the bridge connects and lists sensors and zones | the controller reaches the real server (C27), survives its restart and an unplugged cable; how long the FP400 takes to be available again is measured |
| 3 | the presence device, adding, occupied and Online | the recorded histories, zonesim (G3) for adding and first values; walking in and out; the driver's own delay (§5.7); restart of the controller without a false event |
| 4 | people count, light, activity, events | late events in stampsim (G4); the Aqara app and Composer side by side |
| 5 | positions (§5.6) | a day of tracking without a gap or a slower sensor (P6); the Aqara app opened in between |
| 6 | re-link, forget, deleted zones, Attention, diagnostics, Test Programming | zonesim (G3) in full; the checks of [`edge-cases-fp400.md`](../edge-cases-fp400.md) §8 |
| 7 | the manual in Composer, then the first beta | installed in the house |
| 8 | the presence engine in shadow (§5.10, #47) | the test vectors; two days of recording through the Lua engine; days in the house beside the reference |
| 9 | the engine's signals in programming (D27, #55) | the reference's scenes through both drivers; nights in the house |

The maintainer had the first beta cut on 2026-12-26, before stages 5 and 6 (#15).
They come in later betas; until then the notes name what is missing.

## From §10: whether a zone keeps its number when it is resized (Z4)

It did when two zones were resized and one shortened (firmware 1.2.0.6, 2026-12-25).

## From §5.8: how the icons look (moved with #81)

- **The hub's look** is that of the author's projector and receiver drivers: few
  flat facets in one colour each, mirrored left and right, a soft light from the
  upper left; no gradient, grain, gloss or shadow.
- **The sensor's look** is smooth, not faceted (#35). Its light shines by itself: a nearly white core, cyan to
  violet towards its edge, and a blue glow on the white around it. It is always
  lit; it does not show whether somebody is there (see below).
- Each size is drawn on its own, never scaled. The models are numbers in the
  tool; no picture is traced.

## From §5.8: what Composer shows (moved with #84)

- **A device made before its driver had an icon of its own keeps the stock one**
  (seen in Composer). An update does not change that; only a
  device added again gets the new icon.
- **Occupied and empty have no picture of ours.** Composer's List View draws a
  sensor's state from the stock file of the proxy (D2), a person or an empty
  panel, and ignores the `<states>` of our `driver.xml`, also on a device
  added afterwards (seen in Composer, #27, #29). They stay the stock ones. The
  tree shows our icon whatever the state.
