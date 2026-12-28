# Edge cases: the Matter server

What the driver's one connection can meet, how it notices, and what it should
do. Written 2026-12-25 for
[#4](https://github.com/corytron/c4-aqara-matter-driver/issues/4), before any
driver code. The decisions are in [`design.md`](design.md); where the two
disagree, `design.md` wins.

Marks on every claim:

- **[lab]**: seen on 2026-12-25 with matterjs-server 1.6.2 (schema 15) and a
  virtual sensor built with matter.js, both in containers on one machine.
- **[sensor]**: seen the same day with a real FP400, firmware 1.2.0.6, on the
  same server version.
- **[server doc]**: the server's own
  [WebSocket API document](https://github.com/matter-js/matterjs-server/blob/v1.6.2/docs/websockets_api.md).
- **[server code]**: read in the published 1.6.2 package or its changelog.
- **[reported]**: other people's reports, linked. Not checked here.
- **[assumed]**: not confirmed. To be tested.

## 1. What the connection is

| Fact | Mark |
| --- | --- |
| A plain WebSocket at `/ws` on port 5580, without a login. Another path answers 404, a request without a key 400. | [lab] |
| The server speaks first: one `server_info` message with its schema version. Then the client sends `start_listening` and gets every node with all its values. | [lab] [server doc] |
| Every message came as one whole, unmasked text frame. The server offered no compression, also when asked. | [lab] |
| A client's frames must be masked. One unmasked frame closes the connection (code 1002). | [lab] |
| The server pings every 30 seconds and ends a connection that answered nothing to three pings in a row, so a client must answer pings. | [server code] |
| It answers a client's ping at once. | [lab] |
| One FP400 with one zone is about 12 KB of JSON, so a house with 50 Matter nodes could be over half a megabyte in one message at every connect. | [sensor], the total is arithmetic |
| A command the server does not know answers error 9, a node it does not know error 5. The connection stays open, also after text that is not JSON. | [lab] |
| Whole numbers can be up to 64 bits (`event_number`, some Thread values). Lua numbers are exact only to 2^53. | [server doc] |
| The server does not check which web page a browser connection comes from. | [lab] |

The last row matters: with no login and no such check, a web page opened on a
computer in the house could talk to the server if it knew the address. The
driver cannot change that. The manual must say to keep the server on a trusted
network and never to forward its port.

## 2. Connection cases

| # | Case | What the client sees | What the driver should do |
| --- | --- | --- | --- |
| M1 | The server is stopped or updated properly | A `server_shutdown` event, then the connection closes. It answered again about 2 seconds after the container started. [lab] | Reconnect with a growing delay. Nothing visible for a short gap. |
| M2 | The server crashes or is killed | The connection closes with no goodbye. [lab] | As M1. |
| M3 | The server hangs, or its machine loses power or its network cable | **Nothing at all.** With the server frozen, the connection stayed open and silent. [lab] | The server's pings stop too, so 40 seconds without a single byte is suspicious. Send a ping of our own then; no answer in 15 seconds ends the connection. |
| M4 | The house is quiet | Pings, and no sensor message for up to about 200 seconds with people in the room. [sensor] | A quiet sensor never means failure. Only the connection's own signs count. |
| M5 | Wrong address, or nothing listening | No connection. On the controller, a failed connect may report nothing. [assumed, from the Hue driver's experience with refused TLS connections] | A connect timer of our own. |
| M6 | Something else answers on that address | An HTTP answer that is not 101, or a first message without `schema_version` | Say so in Status. Do not send anything further. Try again slowly. |
| M7 | The server is too old or too new | `server_info` carries `schema_version` and `min_supported_schema_version`. [server doc] | Refuse only when the ranges do not meet, and say which version is needed. |
| M8 | The server's address changes | M3 or M5 | The owner enters the new address. The driver does not search. |
| M9 | A message arrives in pieces | The controller may deliver any split. [DriverWorks API reference, `ReceivedFromNetwork`] | Collect until the frame is whole. Limit the size, and drop the connection beyond it. |

## 3. Stale and missed values

| # | Case | What the client sees | What the driver should do |
| --- | --- | --- | --- |
| M10 | Values change while the driver is disconnected | `start_listening` returns the values of now. What happened in between is not told. [lab] | Every connect is a full comparison. A difference is a real change and is passed on. Missed enter and leave events are not made up. |
| M11 | Values change while the server is down | The first answer after the restart already had the new values. They did not come as `attribute_updated`. [lab] [server doc] | As M10. Never rely on `attribute_updated` alone. |
| M12 | The server restarts while the sensor is off | The node is listed with `available: false` **and its old values**: "occupied" from before is still there. With the sensor on, a killed server does the same for a moment: the values were up to 8 s out of date, and the node became available 20 to 50 ms later. [lab] | A value counts only while the node is available. A short "not available" after a connect is not a failure yet. |
| M13 | The sensor loses power or its radio link | Nothing, until the server gives up. In the lab that was the report window (1 min 55 s) plus 10 seconds. With the FP400 the window is 5 min 38 s, so up to about 5 min 50 s was expected. **Seen once: 7 min 7 s** after its last report, when it was unplugged. [sensor] Then one `node_updated` with `available: false`. [lab]; the window [sensor]; the expected sum is arithmetic | Until then the driver cannot know. The manual must say so. After that the device is offline after 60 s more (D8 of the [contract](design.md)). |
| M14 | The driver asks the server to read a value of a dead sensor | An error after 15 seconds, but the node still counts as available. [lab] | Do not use reads to decide that a sensor is offline. |
| M15 | The sensor restarts | A shutdown event, about 4 seconds of quiet, then a start-up event and new values. The node stayed available. [lab] | Nothing special: the values decide. |
| M16 | The client reads too slowly | 3,000 changes of one value in 1.3 seconds reached a stalled client as 26 messages. The last value was right. [lab] Old `node_event` messages are dropped. [server doc] | States can be trusted. An event may be missing, so no state may be built from events. |
| M17 | An event arrives late | After a restart of the sensor the server handed over 22 stored events at once, 2.6 s after the sensor was available again; the oldest was about 113 s old. The FP400 stamps events with the time since it started, not with a clock time. Shortly before them the server sent the new restart count and running time. [sensor] | Compare the stamp with the sensor's start, which the running time gives. An event more than 10 s old is logged and fires nothing (§5.5 of [`design.md`](design.md)). |
| M23 | The server's container is made anew (an update, a restart of the app) | The FP400 was away for **91.5 s** after the server answered again. Its container had no usable IPv6 address for the first 3 seconds, the first handshake was sent into that gap and failed, the next came after 45 s, and the sensor then asked for 48 s more. With a server that waits for its network first, the sensor was available before the driver was connected again (3 of 3). [sensor] | Nothing the driver can do: no command reaches a sensor without that handshake. Start the server as in §6. |
| M24 | The sensor changes a value without reporting it | The server keeps its old copy: `start_listening` and `get_node` returned it for two days. `read_attribute` with the node and the path returned the sensor's value within a second, as a table from the path to the value. The server's copy stayed old afterwards and no `attribute_updated` followed: only the client that asks learns it. [sensor] | Where an old value does harm (the zone list, [Z9](edge-cases-fp400.md)), read it from the sensor and keep the answer until the server reports a change. A read decides nothing about a sensor being offline (M14). |

## 4. Zones and nodes on the wire

| # | Case | What the client sees | What the driver should do |
| --- | --- | --- | --- |
| M18 | A zone is added | The list of endpoints changes first. The full `node_updated` and then `endpoint_added` follow 2 seconds later in the lab and 5 seconds later with the FP400. [lab] [sensor] | Wait for the full data before offering the zone. |
| M19 | A zone is removed | The list changes, `endpoint_removed` follows at once, `node_updated` 2 seconds later. The zone's occupancy is **not** reported as cleared. [lab] | The driver has to end the zone's presence itself. |
| M20 | The same endpoint number comes back | It is an ordinary new endpoint. Nothing says whether it is the same zone. [lab] | Never use the endpoint number as the zone's identity ([sensor cases](edge-cases-fp400.md), Z1). |
| M21 | The sensor is removed from the server or paired again | `node_removed`. A new pairing gets a new node number: a failed attempt used one up as well. [lab] | Never use the node number as the sensor's identity either. |
| M22 | Another client uses the same server | Every listening connection gets every event. [server doc] A command changes the sensor for everybody. | The driver only reads, with one exception ([sensor cases](edge-cases-fp400.md), P1). |

## 5. What a simulation should cover

This list became the simulation *linksim* in [`simulation.md`](simulation.md).
It should show that:

- a failure never clears a room or zone;
- after any reconnect the devices show the server's values within a few
  seconds, whatever was missed;
- one real change never fires the same event twice;
- a server that keeps coming and going causes at most one offline and online
  pair in five minutes;
- a late or repeated sensor event never fires programming.

The inputs are the times above: 2 seconds for a restart, up to 7 minutes for a dead
sensor, 10 seconds and up for a room to clear, and quiet gaps of 200 seconds.

## 6. Starting the server so that sensors are back at once

A container on its own macvlan network learns its IPv6 address and the route
to the Thread network from the routers, which takes about 3 seconds. The
server does not wait for that (matterjs-server 1.6.2), and M23 is the result.
The stock image can wait by itself. In a compose file, with `matter0` as the
name of that network interface:

```yaml
    entrypoint:
      - bash
      - -c
      - |
        for ((i = 0; i < 150; i++)); do
          a=0 r=0
          while read -r _ _ _ scope flags dev; do
            [[ $$dev == matter0 && $$scope == 00 ]] && (( (0x$$flags & 0x40) == 0 )) && a=1
          done </proc/net/if_inet6
          while read -r _ len _ _ gw _ _ _ _ dev; do
            [[ $$dev == matter0 && $$len != 00 && $$gw =~ [1-9a-f] ]] && r=1
          done </proc/net/ipv6_route
          (( a && r )) && break
          sleep 0.1
        done
        exec node --enable-source-maps /app/node_modules/matter-server/dist/esm/MatterServer.js "$$@"
      - matter-server
```

It goes on after 15 seconds in any case. The last line is the image's own
start command: look at it again when the image changes.
