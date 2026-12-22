# Preflight Forever development

Notes for working on Preflight Forever. This file stays in the repository and is not packaged; players get `README.md`, `LICENSE.txt`, and `THIRD_PARTY_NOTICES.txt` alongside the addon code.

## Validation

The automated checks run the Lua code against mocked client APIs, covering queue decisions, coordinate conversion, event timing, UI construction, and failures. They also parse every Lua file as Lua 5.1. They **do not prove the addon has run successfully in the live game**. Follow [MANUAL_TESTS.md](MANUAL_TESTS.md) for the remaining in-game checks, especially Forever's coordinate projection and automatic `TakeTaxiNode` behavior.

```powershell
npm ci --ignore-scripts
npm test
.\scripts\Package.ps1
```

Node dependencies are development-only.

The layout checks include a 1920×1080 physical screen with WoW's 768-unit base coordinate space and parent scales of 0.5, approximately 0.711, 1, and 1.25. They verify independent addon scaling, safe screen fitting, persistence, and geometry when text size or window dimensions change. Separate options and minimap tests cover setting callbacks, launcher visibility, scaled cursor dragging, and square ElvUI minimaps. These are mathematical and mocked-widget checks; actual readability, clipping, hit testing, and ElvUI coexistence still require the matrix in [MANUAL_TESTS.md](MANUAL_TESTS.md).

`ZoneConnections.lua` filters departures to the current zone and its direct land neighbors, then uses the existing world-coordinate distance comparison. Source provenance is in `research/zones/manifest.json`. Zone IDs come from the client, with a stable flight-point ID lookup when the client cannot classify a point. The Badlands 18,74 regression excludes Morgan's Vigil and selects Thorium Point at approximately 1,471 yards of map distance.

The retired 0.5.0 terrain approach is retained only in the local `research/ground/retired-0.5.0` archive and is omitted from published source and addon packages. Its terrain data, matching tests and standalone checker are no longer part of the runtime or active validation suite.

## Layout

The repository root is the addon folder: `PreflightForever.toc`, the Lua files, `README.md`, `LICENSE.txt` and `THIRD_PARTY_NOTICES.txt` ship to players. Development folders and files are excluded by the `ignore` list in `.pkgmeta`; dotfiles and git-ignored paths never ship. A new file at the root ships automatically, so add anything players shouldn't get to `.pkgmeta`.

## Display layout and scaling

`Layout.lua` normalizes per-character display preferences and calculates planner geometry. Its default is 900×740 physical pixels at 100% addon scale. `uiScale` (planner and party windows) and `buttonScale` (floating button only) range from 0.75 to 2, and `textScale` from 1 to 1.5. A missing `buttonScale` starts from `uiScale`, so upgrades from 0.7.5 or earlier keep the button's size. Only the planner's scale is capped to fit the screen. Window resizing changes map/list geometry independently of text; enlarged text receives corresponding row and footer space. The desired window dimensions and requested scale remain saved when a temporary smaller display forces a fit.

Do not assume that `GetEffectiveScale()` alone converts frame units to screen pixels. The client can use a 768-unit base height. With `GetPhysicalScreenSize()` available, the planner's local scale is `appliedAddonScale * UIParent:GetHeight() / physicalHeight`; this compensates for root-scale changes made by WoW or ElvUI. The calculation uses the physical screen dimensions for fitting. It never changes `UIParent`, ElvUI settings, or UI-scale CVars. Clients without the physical-size API use a conservative parent-coordinate fallback. A screen-fit cap is exposed through layout diagnostics and the options page rather than silently overwriting the requested slider value.

`Minimap.lua` is dependency-free. Like LibDBIcon, the button inherits the minimap's scale, so it matches neighboring minimap buttons at any resolution, UI scale or ElvUI minimap size. While dragging, `GetCursorPosition()` (base UI units) is divided by `Minimap:GetEffectiveScale()` and compared with `Minimap:GetCenter()`. `GetMinimapShape()` selects round, square, or partial-corner placement; the installed ElvUI exposes round/square through that convention. The icon's scale is independent of the planner slider. Left-click opens the planner, right-click toggles the settings window, and dragging saves the angle around the minimap edge.

`Options.lua` builds the same controls twice: once for WoW's **Options → AddOns** page and once for the standalone `PreflightSettingsWindow`, with widget names prefixed `PreflightOptions` and `PreflightSettings`. `Options.Sync()` refreshes both. Preflight's own entry points open the standalone window, which is in `UISpecialFrames`, so one Escape closes it; WoW's page returns to the game menu on close. The standalone window does not need the Settings API, and opening it retries registering the AddOns page.

The shared `GameTooltip` remains at normal game/ElvUI tooltip scale. Do not scale or reparent it when applying Preflight's own preferences. WoW's addon settings page and Preflight's settings window likewise remain under the game's normal UI scale, so a scale slider never resizes the window you are dragging it in. `/pf reset` and **Reset layout** reset display state only: preserve the queue, knowledge, measured durations, tooltip toggle, and automatic-departure toggle.

## Releasing (CurseForge automatic packaging)

CurseForge packages the repository whenever a tag is pushed (project setting: package tagged commits). It names the folder from `package-as` in `.pkgmeta` and takes the release type from the tag: a tag containing `alpha` or `beta` is published as alpha or beta; any other tag is a release.

1. Set the new version in `PreflightForever.toc` (`## Version:`), `Main.lua` (`ns.version`) and `package.json` (`npm version X.Y.Z --no-git-tag-version`), and add a section for it at the top of `CHANGELOG.md`; `npm test` fails if these disagree. `.pkgmeta` points CurseForge at this file (`manual-changelog`), so it becomes the release notes; without it CurseForge compiles a changelog from commit messages, including author names and email addresses.
2. Run `npm test` and `.\scripts\Package.ps1`, and check the zip.
3. Commit, then tag with the same version and push the commit with its tag:

```bash
git tag 0.3.3
git push --follow-tags
```

After the first automatic build, check the file's game version on the CurseForge Files page.

## Local packaging

`scripts/Package.ps1` mirrors CurseForge's packager: it copies the repository root into a fresh `dist/package/PreflightForever`, skipping dotfiles, `.gitignore` entries and the top-level `.pkgmeta` ignore entries, then writes `dist/PreflightForever-<version>.zip` using the version in `PreflightForever.toc`. Only upload 0.3.2 or later: the 0.3.0 and 0.3.1 zips contain Polestar route data licensed under GPL-3.0.

## Route data

Run `node scripts/ImportTaxiData.cjs` to verify the three source tables against `research/sources/1.60.2.71567/manifest.json` and regenerate `RoutesData.lua`. The PTR update changed geometry only for paths 293 and 11616. Both fall outside the ordinary flight graph, so the 65 points, 286 directed connections, path IDs, base fares, and rounded distances match 1.60.1.71091.

The Polestar license text that applied to the 0.3.0–0.3.1 route data is kept for reference in `research/licenses/LICENSE-ROUTES-Polestar.txt`.

## Flight timing

`Timings.Preview` chooses the route for the planner and the recipient's party invitation. `Timings.Resolve` uses that itinerary or the real departure stops to look up a per-character measurement in `PreflightDB.flightDurations[mapID][routeKey]`. An ordered key such as `6:2:5` includes every stop. The cache only supplies durations. Replacing an origin's current offers never makes a cached route available again.

`Timings.Lookup` applies the 69 updated InFlight entries to the 882-entry baseline in `data` (45 additions and 24 corrections). For both versions, merge the numeric entries of `global_classic` then `global_forever` from the two commits pinned in `THIRD_PARTY_NOTICES.txt`. Use the current endpoint time or a complete sum of current leg times. Cross-check it against a separate complete sum of the original leg times, filling missing legs from the faction-compatible directed lengths in `RoutesData.lua` at 30 yards per second. Retain the current estimate within 15% of that reference. Otherwise use the reference. Apply Frequent Flier once, after these calculations.

## Art

The CurseForge logo source is `art/logo.svg`, with 400×400 and 1024×1024 PNG exports beside it.

`TaxiMap.lua` maps canonical continent IDs to the native square taxi artwork for build 1.60.1.71091: Kalimdor 1414 → 1464 (file 7961420), Eastern Kingdoms 1415 → 1463 (file 8033753). These are client texture references, not bundled images. The module projects world coordinates through the display map, with a static fallback derived from the native map bounds. Canonical saved coordinates remain unchanged.

The six `UiMap*` CSVs and hashes in `research/sources/1.60.1.71091/manifest.json` document the artwork, dimensions, and assignments. Projection was checked against 276 saved native points from 89 actual routes: every coordinate matched at the saved two-decimal precision. This verifies the coordinate conversion on those observations; it does not replace an in-game visual check of texture loading and frame layout.
