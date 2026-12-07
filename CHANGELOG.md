# Preflight Forever changelog

## 0.6.0

This release addresses player feedback about finding the addon, reading the planner, and having no way to adjust its size.

- **A minimap button is now included and shown by default.** Left-click to open the planner, right-click for options, or drag it around your minimap. It supports round and square minimaps, including ElvUI. The floating countdown button remains available, and either button can be hidden in options.
- **A larger, readable, resizable planner.** The default window is 900×740 screen pixels, with larger text for a 1920×1080 display. Drag the lower-right corner to resize it; the map, destination list, and bottom details adjust with the window.
- **Independent addon scaling.** The new **Addon UI scale** slider runs from **75–200%** and keeps Preflight's on-screen size independent of WoW and ElvUI scaling. Your game and ElvUI settings stay unchanged.
- **Separate text sizing.** The **Planner text size** slider runs from **100–150%**, so you can enlarge the planner's text separately from the rest of the window. Rows and bottom details make room for the larger text.
- **Easy access to settings and recovery.** Use the planner's **Settings** button, right-click the minimap button, or type `/pf options`. **Reset layout** or `/pf reset` restores the default sizes, positions, and both buttons without losing queued travel, discovered flight paths, recorded flight times, or travel and tooltip preferences.
- **Settings are saved per character and apply immediately.** The planner refits after resolution or UI-scale changes. If your selected size cannot fit on screen, a temporary screen-fit limit is shown while your requested scale remains saved. Native hover tooltips retain the game's normal tooltip styling and scale.

**After updating:** type `/reload`. Both size sliders default to **100%**; open `/pf options` to adjust them for your display. If you cannot find either button, `/pf` opens the planner directly and `/pf reset` restores the default layout. Your existing per-character flight data is preserved.

**Also included since 0.3.6:** native flight-master parchment maps and gray intermediate route markers; destination details in both a tooltip and the bottom panel, with an option to hide the tooltip; and departure selection limited to your current zone and directly connected neighboring zones before choosing the closest eligible flight master by map distance.

## 0.5.1

- Replaced terrain routing with a simple zone filter: consider your current zone and directly connected neighboring zones, then choose the closest eligible flight master by straight-line map distance.
- Removed the walking-mesh data and asynchronous search. Departure selection no longer depends on finding nearby walkable terrain.

## 0.5.0

- Chooses the departure flight master by estimated ground travel over a bundled terrain graph, including passages between zones, instead of straight-line map distance. Unknown departure points remain eligible.
- Shows when a ground route is still being calculated or unavailable, without substituting a shortcut through mountains. An open flight-master interaction takes priority because you are already there.

## 0.4.1

- Added an addon options panel with a per-character **Show destination tooltips** checkbox, enabled by default. Turning it off keeps the bottom details and route lines visible. Open the panel from WoW's addon settings or `/pf options`.

## 0.4.0

- Uses the native square flight-master parchment maps, with flight points, routes, and the player arrow projected onto their matching taxi-map coordinates.
- Native-style gray known flight points, a green departure, gold hovered or queued destinations, and gray intermediate route markers. Unknown destinations remain red and unselectable.
- Hover details now appear in both a compact native tooltip and the bottom panel. The tooltip shows the destination, fare, and flight time; fares away from the NPC are labeled estimates.

## 0.3.6

- During a flight, the floating button counts down the time left, using your own recorded time for that route or the InFlight estimate.
- Horde characters see a wind rider on the floating button instead of a gryphon.

## 0.3.5

- Your departure is now the closest flight master even if you haven't discovered it yet. The planner labels it "(undiscovered)" and draws route arrows and flight times from it. Talking to that flight master discovers it and takes your queued flight.
- A flight queued from an undiscovered flight master is kept after /reload.

## 0.3.4

- The planner map now shows you as the world map's player arrow, pointing the way you face, instead of a blue square.

## 0.3.3

First release on CurseForge.

- Floating gryphon button opens a continent map planner from anywhere outdoors and names your closest known flight point.
- Color-coded pins: gold for your departure and destination, green for known flight points, red for unknown or unconfirmed ones.
- Hover a destination to see route arrows and an estimated flight time, using 286 flight connections from client build 1.60.1.71091 and 882 flight timings from InFlight.
- Click a destination to queue it. When you open the queued flight master's map, Preflight Forever checks the route and fare, then takes off. Hold Shift to skip, or turn off auto-depart for a Depart now button.
- Learns which flight points each character knows from flight master visits, with optional import from Forever Dungeon Journal.
- Times your own flights and prefers them over the bundled estimates.
