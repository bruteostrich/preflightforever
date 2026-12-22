# Preflight Forever

A standalone flight planner for **World of Warcraft: Forever 1.60.1 and 1.60.2** (interfaces **16001** and **16002**).

Click the minimap or floating gryphon button (a wind rider for Horde) anywhere outdoors to see the native flight-master parchment map and your departure: the closest faction-compatible flight point in your zone or a directly connected one. Hover a known destination for route arrows, a compact tooltip, and details at the bottom of the planner; click its pin or name to queue a flight. When you visit the selected flight master and open its taxi map, Preflight Forever checks the live destination, route, and fare, then starts the flight. A single, unambiguous flight-service gossip option is selected automatically when automatic departure is enabled.

## Install

Install with the CurseForge app, or manually:

1. Exit WoW completely.
2. Extract the PreflightForever zip into the Forever client's `Interface/AddOns` directory (inside your `World of Warcraft/_forever_` folder), replacing the previous PreflightForever files if upgrading.
3. Check that the resulting path is `_forever_/Interface/AddOns/PreflightForever/PreflightForever.toc` (no extra nested `PreflightForever` directory).
4. Start WoW and enable **Preflight Forever** in AddOns.

Bundled flight-route data has been checked against **1.60.2 PTR build 71567**. After upgrading, type `/reload` to load the updated files. If the update is not detected, restart the game. Your saved character settings and learned flight points remain intact.

## Use

- **Left-click** the floating button to open or close the planner; **drag** it to move it.
- **Left-click** the minimap button to open or close the planner, **right-click** it to open or close the settings window, and **drag** it around the minimap's edge. Both buttons are shown by default; addon settings can hide either one. `/pf` always opens the planner even with both buttons hidden.
- During a flight taken from a flight master's map, the floating button counts down the time left, using your own recorded time for that route or the bundled InFlight estimate. There's no countdown when neither exists, or after a `/reload` mid-flight.
- The top of the map names the closest flight point in **your current zone or a directly connected neighboring zone**, ranked by straight-line map distance. It counts flight points you haven't discovered yet and marks them "(undiscovered)": talking to that flight master discovers it, so you can fly out on the same visit. This is the flight-point location name, not necessarily the NPC's personal name.
- Departure selection is immediate and does not require walking-terrain data. It does not extend the search through multiple neighboring zones. If no flight master is in your zone or a connected one (for example on an island), or your zone is unknown, the closest flight point on the continent is used instead and labeled "outside connected zones". Opening a real flight master's map identifies that master as your departure immediately.
- Only verified known destinations appear in the list. Unknown and unverified points stay on the map in **red** and cannot be selected; hover them to see their status in the bottom panel.
- Hover a map pin or destination row for a native-style tooltip with its name, fare, and flight time. The bottom panel also shows its status, route, and timing source. Bundled flight connections provide an estimated route before visiting a flight master. A current recorded native route takes priority afterward.
- To hide destination tooltips, open settings (`/pf options`, the planner's **Settings** button, or **Options → AddOns → Preflight Forever**) and uncheck **Show destination tooltips**. This setting is saved per character and applies immediately; bottom details and route lines remain visible.
- Hover details and arrows clear when you leave the point, close the planner, or filter out the hovered destination. The floating button retains its help tooltip.
- Click a known pin or destination row to queue a single destination. Selecting another replaces it. If you've shared the flight and anyone may have joined, Preflight asks who should change flights. The queue banner shows both the chosen departure and destination.
- Visit the **queued departure flight master**. Opening another flight master's map keeps the queue intact.
- Automatic departure is **on by default** and pays the ordinary in-game flight fare. Uncheck **Auto-depart on arrival** for a **Depart now** button instead.
- Hold **Shift while opening the NPC's taxi map** to skip automatic departure for that interaction. If the NPC has a gossip menu, holding Shift also skips its automatic flight-service selection. If you then take the queued flight manually, Preflight clears your own queue once WoW confirms takeoff. A different trip leaves the queue intact.
- **Right-click** the floating button, click **Clear queue**, or type `/pf clear` to cancel.
- Drag the planner's title bar to move it, or its bottom-right resize handle to change the layout size. **Escape** closes it.

| Command | Action |
| --- | --- |
| `/preflight` or `/pf` | Toggle the planner |
| `/pf options` | Open the settings window |
| `/pf clear` | Clear the queued destination |
| `/pf auto` | Toggle automatic departure |
| `/pf reset` | Reset layout, scales, button visibility, and positions |
| `/pf status` | Print the queued route |
| `/pf debug` | Print map, discovery, party zone and native route-comparison diagnostics |

## Sharing a flight with your party

Choose a destination, then click **Queue Party** beside the queued route. Preflight sends the invitation through WoW's addon channel. Each participating player needs Preflight Forever 0.7.0 or later in a regular party. The response panel shows each member's reply. **Accepted** means the flight was queued. **No response** after 30 seconds can mean the player missed the invitation, has an older version, or lacks the addon.

Everyone uses the sender's exact departure and destination. Members in the flight master's zone can join. **With 0.7.2 or later on both sides, members in the sender's zone can also join if the shared master is the sender's closest when they click Queue Party.** For example, if you're in Dun Morogh and Ironforge is your closest departure, players in both Dun Morogh and Ironforge can queue the flight. Players elsewhere show as **Out of zone**, even if they trust you. The response panel names the zones that can join. If your own zone is left out, for example because you walked away from the queued master, Preflight says so in chat.

Once accepted, the green pin and route preview use the **Party departure** in both eligible zones, even if another master is closer to the recipient. When you visit the shared master, Preflight checks the live route and fare and respects your Auto-depart setting and Shift override.

**Before your first flight-master visit on a continent**, version 0.7.3 or later can accept a party invitation for an unverified destination. The sender sees **Accepted (checking route)**. Accepting alone never unlocks a red pin. If WoW already reports it as undiscovered, the invitation is skipped. That queue awaits verification even after visiting a different master and reloading. Only the queued master can verify the route for sharing or departure. If that master marks the destination unreachable or omits it from a complete flight map, Preflight clears the queue and the sender sees **Not offered**. If the map is incomplete and the destination is missing, the flight stays queued. Reopen the map at that master to check again.

On 1.60.2, Preflight uses the sender's character ID from WoW to identify a party member even when their name is hidden. On 1.60.1, messages require a unique full name. A temporary name change to **Party member 1**, for example, preserves the player's invitation and trust while their character ID remains in the group.

- **Accept** queues this one flight. **Decline** dismisses the invitation.
- **Trust for Party** also accepts future requests from that player until either of you leaves the party or you reload or log out.
- **Always Trust** also remembers that player across sessions. Trust applies while grouped. Use **Trusted players** in `/pf options` to revoke either type of trust.

By default Preflight asks before queueing flights from other players. In `/pf options` you can also auto-accept from the party leader or anyone in your party, or turn requests off for everyone. You always get a choice before replacing a different queue. When a flight is accepted automatically, chat names the sender and the setting that accepted it.

If you can't join, Preflight tells you why in chat, for example because you're in combat, flying, in another zone, or already deciding on another request. The sender's response panel shows:

| Status | Meaning |
| --- | --- |
| **Deciding** | The invitation is open on their screen. |
| **Accepted** / **Accepted (checking route)** | The flight is queued. A route check means the flight master still has to confirm it when they arrive. |
| **Accepted (no update)** | They accepted, but the sender hasn't received a route result in two minutes. The flight may still be waiting for the flight master. |
| **Already queued** | They already have this exact flight. |
| **Declined** / **Requests off** | They declined, or turned party requests off. |
| **Out of zone** | They aren't in a zone that can join. |
| **Unknown destination** | Their character doesn't know the destination yet. |
| **Busy** | They were in combat, flying, dead, at a flight map, or deciding on another request. |
| **Unavailable** | Their location or the departure master isn't available to Preflight, for example inside a dungeon. |
| **Cleared** | They accepted, then cleared or replaced the flight. |
| **Not offered** | The queued master didn't offer the unverified flight, so it was cleared. |
| **Left party** | They left before the flight was settled. |
| **No response** | No reply within 30 seconds. They may lack the addon or a compatible version. |

With 0.7.7 or later on both sides, the sender confirms receipt of each acceptance and route result. Preflight retries missing updates up to three times. A retry only sends the status. Re-sharing the same flight keeps **Accepted (checking route)** visible for members awaiting verification, including after a visit to a different flight master.

The panel closes 10 seconds after the last change once everyone has a final answer, or immediately when you take off. If a route result is still missing after two minutes, **Accepted (no update)** lets the panel close. A late result then appears in chat. You can close the panel sooner with its X. Closing it never affects your ability to clear the flight for everyone who joined.

**Canceling a shared flight requires 0.7.1 or later on both sides.** If you shared the flight, **Clear queue**, right-clicking the floating button, and `/pf clear` all withdraw invitations and clear that flight for party members who accepted it. This works after the 30-second reply window and after a UI reload. Members must still be in your group and online to receive the cancellation.

If you accepted the flight, you can clear your own queue independently. The sender sees **Cleared** in the response panel, as they do when you pick another destination or accept someone else's flight. Personal queues (even for the same route), replacements, and flights already departing stay untouched.

**If the party becomes a raid**, accepted flights stay linked with 0.7.5 on both sides: they still depart, and the sender can still clear them or see who opted out. New invitations need a regular party, so **Queue Party** is hidden in a raid.

### Changing a party flight

As the sender, clicking the same route again preserves the party's replies and your ability to cancel. If everyone declined, was out of zone, or otherwise couldn't join, choosing another route simply changes your queue. Otherwise choosing another departure or destination pauses Auto-depart while you decide.

- **Update party** clears the previous shared flight for connected members who accepted and invites the party to the new one. Their usual eligibility and auto-accept settings apply. This choice needs a regular party, not a raid.
- **Just me** changes your own queue and withdraws unanswered invitations. Anyone who accepted keeps the previous flight. Clearing your new flight won't cancel theirs.
- **Cancel** keeps the original shared flight.

If you decide while a flight master's map is open, Preflight doesn't take off on its own. When the chosen flight leaves from that master, it opens the planner and asks you to click **Depart now**.

Accepting another player's invitation also replaces a flight you shared. If anyone may have joined your flight, the invitation warns that they keep it. You can no longer clear it for them.

If you accepted a flight and either you or the sender leaves the party, Preflight clears the shared queue. Choose **Keep flight** within 30 seconds to queue the same route for yourself. An unverified flight still needs confirmation at the original master. **Dismiss** or letting the timer expire leaves the queue empty. After logging in, Preflight waits up to 10 seconds for your group to load before deciding anyone left; departure stays paused meanwhile.

## Display size and ElvUI

The default planner is **900×740 physical screen pixels at 100% planner scale**. Preflight's own scales are independent of WoW's or ElvUI's UI scale: changing those settings does not make the planner unexpectedly tiny, and changing Preflight's scales does not alter their settings or any CVars.

Settings are in two places with the same controls:

- **The settings window.** Click the planner's **Settings** button, right-click the minimap button, or type `/pf options`. Drag it by its edge; it remembers where you put it. One **Escape** closes it.
- **WoW's own settings.** Open **Options → AddOns → Preflight Forever**. When you close it, WoW returns to the game menu first, so it takes two Escapes.

| Setting | Behavior |
| --- | --- |
| **Planner scale** | 75–200%, applying to the planner and party flight windows; 100% uses a consistent physical on-screen size. |
| **Planner text size** | 100–150%, enlarging planner text independently of the window's layout size. Rows and footer space adjust with it. |
| **Floating button scale** | 75–200%, applying only to the floating gryphon button. On upgrading from 0.7.5 or earlier it starts at your previous addon scale, so the button keeps its size. |
| **Show floating button** / **Show minimap button** | Choose either launcher or both. The minimap button follows your minimap's size and scale, like other minimap buttons. |
| **Reset layout** | Restore default sizes, both scales, text size, launcher visibility, and positions, including the settings window's. Queued flights, discoveries, recorded timings, tooltip preference, and automatic-departure preference are preserved. |

Resizing allocates space to the map and scrollable destination list while retaining your text-size preference. Pins and routes scale with the map. The planner refits after resolution or UI-scale changes. If the screen cannot hold even the minimum layout at your requested scale, settings show the temporary screen-fit limit; the requested scale stays saved and is restored when space permits.

The native hover tooltip remains controlled by the game's normal tooltip settings and any ElvUI tooltip customization. Preflight's scale and text-size controls do not resize the shared game tooltip, WoW's settings window, or Preflight's own settings window. Display preferences are saved separately for each character.

## What the preview can know

The preview uses the client's remote API for flight-point locations. Forever can incorrectly report every point as discovered, so its discovery flags alone no longer unlock destinations. **Green** marks your departure, **gray** marks verified known destinations, **gold** marks a hovered or queued destination, and **red** marks unknown or unverified points. Intermediate stops on the hovered route use gray native markers; these markers do not unlock an unknown destination. Unverified does not mean the character has never discovered the point; it means Preflight Forever lacks reliable evidence.

When you open a flight master's normal map, Preflight records that master and each destination offered there as known for your character. If another master cannot offer a flight there, the point stays known. Preflight checks the current master's routes before taking a queued flight.

Preflight also accepts confirmed **Forever Dungeon Journal** version-2 records when a full name matches one flight point on the current continent. On upgrade, saved visits and reachable destinations can restore discoveries that an older version marked unknown.

Hover arrows first use the ordered route hops returned by the native taxi API, saved for that departure master. Otherwise they use **286 bundled directed ordinary flight connections** from Forever **1.60.2.71567**, restricted to verified known points. A direct connection takes priority. If none exists, the preview searches for the shortest flown-distance connection through intermediate points. These previews remain labeled **Estimated route** because the game's exact multi-hop selection rules are not publicly documented for Forever. If the graph cannot connect the endpoints, no line is invented. Estimated routes never become native observations. Route availability and fare are always rechecked against the NPC's live map before departure.

Recorded routes are tied to the known flight points and client build present when captured. If either changes, Preflight Forever prefers a fresh estimate until you revisit that departure master. When no estimate is available, an older usable record is labeled **Previously recorded**. Your measured time remains associated with its exact stop sequence. Each native visit also compares the bundled preview against the actual hop sequence; `/pf debug` reports matching, differing, and unavailable estimates. These comparisons measure observed cases, not accuracy across every possible route.

Travel times start with **927 normal-speed timings** from [InFlight's Classic Era and Forever database](https://github.com/LudiusMaximus/InFlight/blob/38c6a71a612f9dc0b0fa756f985bc518f21d36e4/Defaults.lua). Preflight checks the estimate against the sum of the individual legs for your route. When the difference exceeds 15% of the leg total, Preflight uses that total. A missing leg time can be estimated from the full flight path at 30 yards per second. The planner and party invitation use the same calculation for your character. The countdown follows the stops confirmed at departure and shows **Soon** if the estimate runs out before landing.

Your recorded time for the exact sequence of stops takes priority, even after a partial map read or a route change. Preflight measures both manual and queued flights and adjusts for the Frequent Flier perk. Your saved times are kept separately per character. If no complete estimate is available the planner shows **not recorded yet**. Flights interrupted by a reload, world transition, early landing, unknown state, or speed change are excluded from learning. See `THIRD_PARTY_NOTICES.txt` for the data sources and license.

Fares shown away from the NPC are estimates from the bundled base cost of each route leg. Reputation discounts or server adjustments may change the actual price. While the matching flight master's map is open, its live fare takes priority. If a complete ordinary fare is unavailable, the tooltip says to check at the flight master.

The planner is a separate window using Blizzard's native square taxi parchment for Kalimdor and Eastern Kingdoms. Pins, routes, and the player arrow are projected into the matching taxi-map coordinates; saved world-map coordinates remain unchanged. It does not reopen or modify Blizzard's live taxi window remotely. Locations or maps that the client cannot expose cannot be planned; try outdoors or visit a flight master to populate the character's cache.

The zone filter uses direct land connections from Mapzeroth's Forever data. For example, Badlands can consider flight masters in Badlands, Searing Gorge, Loch Modan and Riverglades, but not Burning Steppes. After filtering, it compares map distance, not walking distance or travel time. The keyed Loch Modan–Searing Gorge gate is only counted when its unlock quest is confirmed complete. Missing zone information is reported rather than silently searching the entire continent. Attribution is included in `THIRD_PARTY_NOTICES.txt`; no separate addon is required.

Preflight Forever validates the current source, destination ID, reachability, slot, ordinary fare, available money, and travel state immediately before departure. Special-currency flights and map-transition nodes require manual selection. It never uses a saved taxi slot. Queues remain pending if the client blocks departure or flight is not confirmed, and are cleared only when the client reports that you are on a taxi. Character settings and queues persist on logout or `/reload` through `PreflightDB`.

## Route research and accuracy

The connection data comes from the Forever [TaxiNodes](https://wago.tools/db2/TaxiNodes/csv?build=1.60.2.71567), [TaxiPath](https://wago.tools/db2/TaxiPath/csv?build=1.60.2.71567), and [TaxiPathNode](https://wago.tools/db2/TaxiPathNode/csv?build=1.60.2.71567) tables for PTR build **1.60.2.71567**. The graph tracks each direction separately and excludes the two class-only Nighthaven services. The ordinary flight connections, base fares, and flown distances match build **1.60.1.71091**. Data attribution is recorded in `THIRD_PARTY_NOTICES.txt` in the addon folder.

Direct-flight priority is supported by two independent client-research sources: [ClassicAPI's reconstruction of vanilla flight selection](https://github.com/brues-code/ClassicAPI/blob/master/src/taxi/Map.cpp#L410) and [TrinityCore's taxi routing implementation](https://github.com/TrinityCore/TrinityCore/blob/master/src/server/game/Entities/Taxi/TaxiPathGraph.cpp#L198). Both choose an available direct connection before searching through intermediate points. These are historical reverse-engineering and emulator sources, not Blizzard's published Forever routing algorithm. Multi-hop weighting differs between client generations, so the preview's distance search remains an estimate; it does not assume the cheapest fare or fewest stops reproduces the game.

For exact observed sequences, Preflight Forever uses the same hop APIs as [Forever's native flight-map renderer](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_FlightMap/FM_FlightPathDataProvider.lua#L76): `GetNumRoutes` and `TaxiGetNodeSlot`. [Forever's documented remote taxi API](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/TaxiMapDocumentation.lua) supplies point information, not a remotely computed route between arbitrary points. Map lines therefore connect flight points as the native interface does; they do not trace every bend of the airborne flight.

The installed addon has no addon or library dependencies. API signatures were checked against the [Forever taxi API source](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/TaxiMapDocumentation.lua), [native remote flight-point provider](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_SharedMapDataProviders/FlightPointDataProvider.lua), [map API source](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/MapDocumentation.lua), [map tile renderer](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_MapCanvas/Blizzard_MapCanvasDetailLayer.lua), [flight-map provider](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_FlightMap/FM_FlightPathDataProvider.lua), and [gossip API source](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/GossipInfoDocumentation.lua).

## License

Preflight Forever is released under the MIT License; see `LICENSE.txt` in the addon folder. Bundled third-party data keeps its own attribution in `THIRD_PARTY_NOTICES.txt`.
