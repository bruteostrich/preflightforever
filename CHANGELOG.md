# Preflight Forever changelog

## 0.7.10

### Fixed the extra red pin in Moonglade

- **Hunters and other non-druids** no longer see Nighthaven as an unknown flight point. Preflight also skips it when choosing the closest flight master, even if an older version saved the pin.
- **Druids** still see their faction’s Nighthaven service. The regular Alliance and Horde flight masters in Moonglade keep their normal discovery status for every class.
- On login or reload, Preflight discards an old Nighthaven queue if your character can’t use that service. Your learned flight points and recorded times stay intact.

## 0.7.9

### Flight times that account for your route

- **Better estimates on multi-stop flights.** Preflight checks the time between two towns against the actual stops along the way. For example, Ironforge to Lakeshire via Stormwind now starts at about **5:23** at normal speed, up from **3:21**. Once you fly that route, your own measured time takes priority.
- **More routes have a timer.** The updated database includes 45 additional times and 24 corrections. If a leg has no timing, Preflight can estimate it from the distance flown. This fills gaps around Farholde Keep, Rog'mar, and Tainted Foothills.
- **Learned times survive incomplete flight maps.** Preflight remembers each character's time for each sequence of stops, even if a flight master temporarily omits a destination or offers a different route. Existing recordings carry over automatically.
- **Party invitations and the planner agree.** Both use the recipient's known connections, personal times, and flight speed. At takeoff the countdown uses the flight master's confirmed route.
- **Clearer countdowns.** If a flight runs longer than expected, the floating button shows **Soon** and keeps measuring until landing. A failed or replaced departure can no longer leave the previous flight's countdown running.

### Minimap button

The gryphon and wind rider icons and their backgrounds are clipped to the circular border. Square corners no longer stick out around the rim.

## 0.7.8

### Ready for the Forever 1.60.2 update

The same download supports **1.60.1** and the **1.60.2 PTR**. Your learned flight points, timings, and settings carry over.

- **More reliable party messages.** On 1.60.2, Preflight uses the character ID supplied by WoW to match invitations, replies, and cancellations to the right group member. On 1.60.1, it still matches full names.
- **A missing name no longer means “Left party.”** If WoW temporarily hides a name, Preflight keeps the invitation, response, and party trust while the character is still on the roster. The name returns when the roster refreshes.
- **An incomplete map won't cancel your flight.** If the flight master returns only part of the destination list, an unverified party flight stays queued until the route can be checked. Reopen the flight map to try again. A confirmed refusal still clears the queue and tells the sender **Not offered**.
- **Flight routes checked against PTR build 71567.** All 65 ordinary flight points and 286 connections (counting each direction separately) match the previous release. Base fares and flight distances are unchanged.

## 0.7.7

### More reliable party flight responses

**Update everyone in your party to 0.7.7 and type `/reload` for the full fix.**

- **Fewer missed acceptances.** If the sender misses your reply, Preflight retries it up to three times. You only have to accept once. A retry never creates a second queue or starts another flight.
- **Route checks can recover after takeoff.** Preflight retries a missed flight master result even after the recipient has departed or the master has refused the route. If two minutes pass without a result, the panel shows **Accepted (no update)** and can close without clearing the flight. A late result appears in the sender's chat after the panel closes automatically.
- **Sharing the same flight again keeps pending checks visible.** Members still waiting for that flight master now show **Accepted (checking route)**. You can still see whether the route is offered. Independently queued flights stay separate.
- **More time to read changes.** When everyone's answers are final, the panel stays open for 10 seconds after the last change. A late **Cleared** or **Not offered** gets the full 10 seconds. Duplicate messages don't extend the timer. Taking off still closes the sender's panel immediately.

## 0.7.6

### A settings window you can close with one Escape

The planner's **Settings** button, a right-click on the minimap button, and `/pf options` now open Preflight's own settings window. Drag it wherever you like; it remembers its position. One **Escape** closes it. WoW's own settings page, which returns to the game menu when closed and needed two Escapes, is still under **Options → AddOns → Preflight Forever**. Both show the same controls and stay in step.

### Size the floating button separately

The new **Floating button scale** slider sizes only the floating gryphon button. The renamed **Planner scale** slider sizes the planner and party flight windows. After updating, the button keeps the size it had with your previous addon scale. **Reset layout** sets both to 100%.

### Party flight responses

- The response panel now closes by itself 10 seconds after everyone has a final answer, and as soon as you take off. Closing it never stops **Clear queue** from reaching everyone who joined.
- A member whose flight master still has to confirm the route now shows **Accepted (checking route)** in green, instead of a gold **Queued (unverified)** that looked like they hadn't answered.

## 0.7.5

**Update everyone in your party to 0.7.5 and type `/reload`.** Raid support and the **Not offered** status need 0.7.5 on both sides.

### Fixes

- **Raids no longer strand shared flights.** If your party becomes a raid, accepted flights still depart and the sender can still clear them. Previously they waited forever for the party roster, and every NPC conversation printed a message about it. New invitations still need a regular party.
- **Unverified flights no longer wait forever.** If the queued master's flight map doesn't list the destination, usually because your character hasn't discovered it, Preflight clears the queue instead of repeating the same message on every visit.
- **Slow logins keep shared flights.** Preflight now waits up to 10 seconds for your group to load after logging in, instead of half a second. Departure stays paused until the sender is confirmed.
- **The sender's panel stays accurate.** Picking a different destination or accepting another player's flight now shows **Cleared** to the sender, just like clearing your queue.

### Clearer party flights

- If you can't join a shared flight, chat explains why, for example combat, flying, or being in the wrong zone. Previously the invitation could vanish without a word, or never appear.
- Automatically accepted flights name the sender and the setting that accepted them, with a reminder that **Clear queue** opts out.
- The response panel names the zones that can join. If your own zone is left out because the queued master isn't your closest, chat tells you.
- If nobody can hold your shared flight (everyone declined or was out of zone, for example), choosing another route no longer asks whether to update the party.
- Invitations warn when accepting would leave people on a flight you shared.
- If you answer a change prompt while a flight map is open, Preflight opens the planner and asks you to click **Depart now** instead of doing nothing.
- When the flight master refuses an unverified flight, the sender sees **Not offered** instead of **Cleared**.

## 0.7.4

**Update everyone in your party to 0.7.4 and type `/reload` to get all five fixes.**

### Changing a shared flight

- Clicking the same route again keeps the party's replies and the link to everyone who accepted. **Clear queue** still clears their matching flights.
- When you choose a different route after sharing, **Update party** clears the previous shared flight and sends a new invitation. **Just me** changes your own flight and lets everyone who accepted keep the original. **Cancel** keeps the current plan. Auto-depart waits while you decide.

### Preventing surprise departures

- If you or the person who invited you leaves the party, Preflight clears your accepted flight immediately. You have 30 seconds to choose **Keep flight** to save it as a personal queue.
- If you hold Shift or turn off Auto-depart and take your queued flight on the native map, Preflight now clears your queue once you're airborne. Taking a different flight leaves it alone.
- A shared flight awaiting verification stays unverified across `/reload`, even if you visit a different flight master first. Only the queued departure can confirm or reject that route.

## 0.7.3

**Update everyone in your party to 0.7.3 and type `/reload` before sharing a flight.**

### Fewer false “Out of zone” responses

Preflight now checks the sender's zone and closest flight master together. This fixes a case where separate map readings could disagree and exclude players standing in the same zone. For example, if you're together in Stranglethorn Vale and Darkshire in Duskwood is the sender's closest departure, the whole party can queue from Darkshire.

### Queue before your first flight-master visit

- If Preflight has no flight-master records for your character on that continent yet, you can accept a shared flight to an unverified destination. Your existing auto-accept preferences also apply.
- The sender sees **Queued (unverified)** until the shared flight master confirms the route. Preflight checks the live fare before takeoff and still respects your Auto-depart setting and Shift override.
- If the flight master reports the route as unreachable, Preflight clears the queue without taking off. Destinations WoW explicitly marks as undiscovered remain blocked. Accepting an invitation never unlocks a red pin.

If a party request still fails, run `/pf debug` on both characters to compare the zones Preflight used for the last request.

## 0.7.2

**Update everyone in your party to 0.7.2 and type `/reload` before sharing a flight** to use both fixes.

### Queue Party across zone borders

If your closest flight master is across a zone border, **Queue Party** now includes players in your zone as well as the flight master's zone. For example, if you're in Dun Morogh and Ironforge is your closest departure, players in both Dun Morogh and Ironforge can join. Players elsewhere still show as **Out of zone**.

Preflight checks your closest flight master when you click **Queue Party**. Everyone who accepts sees the same green departure pin and route preview in both zones, even if another flight master is closer to them.

### Clear a shared flight

- **If you shared the flight**, **Clear queue** now withdraws pending invitations and clears that flight for party members who accepted it manually or automatically. This works even after the 30-second reply window closes. Members must still be online and in your party to receive the cancellation.
- **If you joined the flight**, clearing your queue lets you opt out. The sender sees **Cleared** beside your name, and everyone else keeps their flight.
- Right-clicking the floating button or typing `/pf clear` works the same way. Personal queues, replacement flights, and departures already underway stay untouched.

To change the destination for everyone, clear the shared flight first, then queue and share the new one. Simply picking a different destination only withdraws unanswered invitations.

## 0.7.0

### Queue a flight with your party

Choose a destination, then click **Queue Party** beside your queued flight. Everyone who accepts gets the same departure flight master and destination. Sharing is optional, so selecting a destination on its own still queues it just for you.

**Each participating player needs Preflight Forever 0.7.0 or later.** This works in regular parties. After updating, type `/reload`.

- **See who’s ready.** The response panel shows each member’s answer. **Accepted** means the flight is queued. **No response** after 30 seconds can also mean the member doesn’t have a compatible version.
- **Meet at the same flight master.** Members outside the departure zone get no prompt or automatic queue, even if they trust you. You’ll see **Out of zone** beside their name. Members who haven’t discovered the destination show as **Unknown destination**.
- **Fly on your own schedule.** The green pin and route preview mark the shared departure while you’re in its zone. Each player still visits that master, pays their own fare, and keeps their own Auto-depart setting. Hold Shift when opening the flight map to skip automatic departure.

### Choose whose flights to accept

Preflight asks by default. You have 30 seconds to **Accept** one flight, **Decline**, or accept and trust the sender. A different queued flight always requires confirmation before it’s replaced.

- **Trust for Party** accepts future requests from that player until either of you leaves the party or you reload or log out.
- **Always Trust** remembers that player across sessions, whenever you’re grouped together.
- Open **Party flight requests** in `/pf options` to revoke trust, auto-accept from the party leader or everyone in your party, or turn requests off. These settings are saved per character.

## 0.6.2

- Fixed a red pin covering Southshore on the flight map, including when planning a flight from Ironforge. The WoW Forever client contains three unused flight points labeled `zzOLD` that appear to be development leftovers. None has any flight connections, and one sits at Southshore’s exact coordinates. Preflight now hides all three, including on previously saved maps.
- Confirmed flight points stay known when a different flight master cannot offer a route to them. Existing characters recover discoveries backed by saved flight-master visits, reachable destinations, or verified Dungeon Journal records.

## 0.6.1

- The minimap button now matches the size of your other minimap buttons. In 0.6.0 it was a fixed 32 screen pixels, about half size on 1440p and 4K displays.
- Dragging the minimap button now follows the cursor correctly.
- When no flight master is in your zone or a directly connected one (for example on Zephras Isle), the planner now uses the closest flight point on the continent instead of showing no departure, labeled "outside connected zones".
- Elwynn Forest and Duskwood now count as connected zones.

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
