local _, ns = ...
local Zones = {}
ns.ZoneConnections = Zones

-- Zone metadata adapted from Mapzeroth (MIT), Copyright (c) 2026 tr0tsky.
-- Pinned source: tr0tsky0/Mapzeroth@4fbc0e807ce73d623c5e761e28a36c20d426d5b9
-- See research/zones/manifest.json for exact source files and the notice below.
-- These are direct zone connections, not a walking route or a flight network.
local connections = {
    { 1411, 1413 }, -- Durotar <-> The Barrens
    { 1412, 1413 }, -- Mulgore <-> The Barrens
    { 1412, 1442 }, -- Mulgore <-> Stonetalon Mountains
    { 1412, 1443 }, -- Mulgore <-> Desolace
    { 1413, 1442 }, -- The Barrens <-> Stonetalon Mountains
    { 1413, 1440 }, -- The Barrens <-> Ashenvale
    { 1413, 1441 }, -- The Barrens <-> Thousand Needles
    { 1413, 1445 }, -- The Barrens <-> Dustwallow Marsh
    { 1440, 1442 }, -- Ashenvale <-> Stonetalon Mountains
    { 1440, 1439 }, -- Ashenvale <-> Darkshore
    { 1440, 1448 }, -- Ashenvale <-> Felwood
    { 1440, 1447 }, -- Ashenvale <-> Azshara
    { 1448, 1452 }, -- Felwood <-> Winterspring
    { 1448, 1450 }, -- Felwood <-> Moonglade
    { 1452, 1450 }, -- Winterspring <-> Moonglade
    { 1452, 2482 }, -- Winterspring <-> Mount Hyjal
    { 1442, 1443 }, -- Stonetalon Mountains <-> Desolace
    { 1443, 1444 }, -- Desolace <-> Feralas
    { 1443, 2652 }, -- Desolace <-> Shendralas
    { 1441, 1446 }, -- Thousand Needles <-> Tanaris
    { 1441, 1444 }, -- Thousand Needles <-> Feralas
    { 1446, 1449 }, -- Tanaris <-> Ungoro Crater
    { 1449, 1451 }, -- Ungoro Crater <-> Silithus
    { 1429, 1436 }, -- Elwynn Forest <-> Westfall
    { 1429, 1431 }, -- Elwynn Forest <-> Duskwood (local addition: the road south from Elwynn)
    { 1429, 1433 }, -- Elwynn Forest <-> Redridge Mountains
    { 1431, 1436 }, -- Duskwood <-> Westfall
    { 1431, 1433 }, -- Duskwood <-> Redridge Mountains
    { 1431, 1434 }, -- Duskwood <-> Stranglethorn Vale
    { 1431, 1430 }, -- Duskwood <-> Deadwind Pass
    { 1430, 1435 }, -- Deadwind Pass <-> Swamp Of Sorrows
    { 1435, 1419 }, -- Swamp Of Sorrows <-> Blasted Lands
    { 1433, 1428 }, -- Redridge Mountains <-> Burning Steppes
    { 1428, 1427 }, -- Burning Steppes <-> Searing Gorge
    { 1427, 1418 }, -- Searing Gorge <-> Badlands
    { 1418, 1432 }, -- Badlands <-> Loch Modan
    { 1418, 2548 }, -- Badlands <-> Riverglades
    { 2548, 1433 }, -- Riverglades <-> Redridge Mountains
    { 2548, 1428 }, -- Riverglades <-> Burning Steppes
    { 2548, 1435 }, -- Riverglades <-> Swamp Of Sorrows
    { 1433, 1435 }, -- Redridge Mountains <-> Swamp Of Sorrows
    { 1432, 1426 }, -- Loch Modan <-> Dun Morogh
    { 1432, 1437 }, -- Loch Modan <-> Wetlands
    { 1432, 1427, 3201 }, -- Loch Modan <-> Searing Gorge (The Key to Searing Gorge)
    { 1437, 1417 }, -- Wetlands <-> Arathi Highlands
    { 1417, 1424 }, -- Arathi Highlands <-> Hillsbrad Foothills
    { 1424, 1425 }, -- Hillsbrad Foothills <-> Hinterlands
    { 1424, 1421 }, -- Hillsbrad Foothills <-> Silverpine Forest
    { 1424, 1416 }, -- Hillsbrad Foothills <-> Alterac Mountains
    { 1425, 1422 }, -- Hinterlands <-> Western Plaguelands
    { 1416, 1422 }, -- Alterac Mountains <-> Western Plaguelands
    { 1421, 1420 }, -- Silverpine Forest <-> Tirisfal Glades
    { 1420, 1422 }, -- Tirisfal Glades <-> Western Plaguelands
    { 1422, 1423 }, -- Western Plaguelands <-> Eastern Plaguelands

    -- Capital entrances. Keep cities separate: being in Stormwind must not
    -- make Westfall a direct neighbor through Elwynn.
    { 1453, 1429 }, -- Stormwind <-> Elwynn Forest
    { 1455, 1426 }, -- Ironforge <-> Dun Morogh
    { 1458, 1420 }, -- Undercity <-> Tirisfal Glades
    { 1454, 1411 }, -- Orgrimmar <-> Durotar
    { 1456, 1412 }, -- Thunder Bluff <-> Mulgore
    { 1457, 1438 }, -- Darnassus <-> Teldrassil (including Rut'theran)
}

-- Fallback only; the adapter can resolve a live node's zone from native map
-- information. IDs are language independent and do not alter discovery state.
local nodeZones = {
    [2] = 1453, -- Stormwind
    [4] = 1436, -- Sentinel Hill
    [5] = 1433, -- Lakeshire
    [6] = 1455, -- Ironforge
    [7] = 1437, -- Menethil Harbor
    [8] = 1432, -- Thelsamar
    [10] = 1421, -- The Sepulcher
    [11] = 1458, -- Undercity
    [12] = 1431, -- Darkshire
    [13] = 1424, -- Tarren Mill
    [14] = 1424, -- Southshore
    [16] = 1417, -- Refuge Pointe
    [17] = 1417, -- Hammerfall
    [18] = 1434, -- Booty Bay
    [19] = 1434, -- Booty Bay
    [20] = 1434, -- Grom'gol
    [21] = 1418, -- Kargath
    [22] = 1456, -- Thunder Bluff
    [23] = 1454, -- Orgrimmar
    [25] = 1413, -- Crossroads
    [26] = 1439, -- Auberdine
    [27] = 1438, -- Rut'theran Village
    [28] = 1440, -- Astranaar
    [29] = 1442, -- Sun Rock Retreat
    [30] = 1441, -- Freewind Post
    [31] = 1444, -- Thalanaar
    [32] = 1445, -- Theramore
    [33] = 1442, -- Stonetalon Peak
    [37] = 1443, -- Nijel's Point
    [38] = 1443, -- Shadowprey Village
    [39] = 1446, -- Gadgetzan
    [40] = 1446, -- Gadgetzan
    [41] = 1444, -- Feathermoon
    [42] = 1444, -- Camp Mojache
    [43] = 1425, -- Aerie Peak
    [44] = 1447, -- Valormok
    [45] = 1419, -- Nethergarde Keep
    [48] = 1448, -- Bloodvenom Post
    [49] = 1450, -- Moonglade, Alliance flight master
    [52] = 1452, -- Everlook
    [53] = 1452, -- Everlook
    [55] = 1445, -- Brackenwall Village
    [56] = 1435, -- Stonard
    [58] = 1440, -- Zoram'gar Outpost
    [61] = 1440, -- Splintertree Post
    [62] = 1450, -- Nighthaven "Darnassus Flightmaster"
    [63] = 1450, -- Nighthaven "Thunder Bluff Flightmaster"
    [64] = 1440, -- Talrendis Point
    [65] = 1448, -- Talonbranch Glade
    [66] = 1422, -- Chillwind Camp
    [67] = 1423, -- Light's Hope Chapel
    [68] = 1423, -- Light's Hope Chapel
    [69] = 1450, -- Moonglade, Horde flight master
    [70] = 1428, -- Flame Crest
    [71] = 1428, -- Morgan's Vigil
    [72] = 1451, -- Cenarion Hold
    [73] = 1451, -- Cenarion Hold
    [74] = 1427, -- Thorium Point
    [75] = 1427, -- Thorium Point
    [76] = 1425, -- Revantusk Village
    [77] = 1413, -- Camp Taurajo
    [79] = 1449, -- Marshal's Refuge
    [80] = 1413, -- Ratchet
    [84] = 1423, -- Plaguewood Tower
    [85] = 1423, -- Northpass Tower
    [86] = 1423, -- Eastwall Tower
    [87] = 1423, -- Crown Guard Tower
    [559] = 2482, -- Summit of Eternity
    [3203] = 2548, -- Rog'mar
    [3242] = 2482, -- Tainted Foothills
    [3276] = 2548, -- Farholde Keep
}

local neighbors, knownMaps = {}, { [2521] = true } -- Zephras Isle has no land neighbor.
for _, connection in ipairs(connections) do
    local a, b, requirement = connection[1], connection[2], connection[3] or true
    neighbors[a], neighbors[b] = neighbors[a] or {}, neighbors[b] or {}
    neighbors[a][b], neighbors[b][a] = requirement, requirement
    knownMaps[a], knownMaps[b] = true, true
end
for _, mapID in pairs(nodeZones) do knownMaps[mapID] = true end

local function identifier(value)
    return type(value) == "number" and value > 0 and value < math.huge
        and value == math.floor(value)
end

-- This recognizes zone/city IDs only; the API adapter walks native parent
-- maps for caves and other submaps. Never promote a continent to a zone.
function Zones.NormalizeMap(mapID)
    return identifier(mapID) and knownMaps[mapID] and mapID or nil
end

function Zones.GetNodeZone(nodeID)
    return identifier(nodeID) and nodeZones[nodeID] or nil
end

local function questComplete(questID)
    if not C_QuestLog or type(C_QuestLog.IsQuestFlaggedCompleted) ~= "function" then return false end
    local ok, complete = pcall(C_QuestLog.IsQuestFlaggedCompleted, questID)
    if not ok then return false end
    if type(issecretvalue) == "function" and issecretvalue(complete) then return false end
    return complete == true
end

function Zones.IsConnected(fromZone, toZone)
    if not identifier(fromZone) or not identifier(toZone) then return false end
    if fromZone == toZone then return true end
    local requirement = neighbors[fromZone] and neighbors[fromZone][toZone]
    if requirement == true then return true end
    -- The Loch Modan gate requires The Key to Searing Gorge. An unavailable
    -- completion API cannot prove that this character can use that entrance.
    return type(requirement) == "number" and questComplete(requirement) or false
end

-- When the zone rule cannot name a departure (an unknown zone, or no flight
-- master in it or its neighbors, as on Zephras Isle), use the closest
-- eligible point on the continent rather than leaving nothing to plan from.
local function continentFallback(preview, player, info)
    local nodes = type(preview) == "table" and type(preview.nodes) == "table" and preview.nodes or {}
    local node, distance = ns.Model.FindNearest(nodes, player, type(preview) == "table" and preview.faction or nil)
    if node then
        return node, distance, { mode = "continent-distance", zoneMapID = info.zoneMapID, reason = info.reason }
    end
    return nil, nil, info
end

function Zones.FindNearest(preview)
    local player = type(preview) == "table" and preview.player
    local zoneMapID = type(player) == "table"
        and (identifier(player.zoneMapID) and player.zoneMapID or Zones.NormalizeMap(player.mapID))
    if not zoneMapID then
        return continentFallback(preview, player, { mode = "unavailable", reason = "Your current zone is unavailable." })
    end

    local candidates = {}
    for _, node in ipairs(type(preview.nodes) == "table" and preview.nodes or {}) do
        if type(node) == "table" then
            -- The API has already resolved explicit IDs to native zone maps.
            -- Preserve those even when the static table predates a new zone.
            local nodeZone = identifier(node.zoneMapID) and node.zoneMapID or Zones.GetNodeZone(node.id)
            if Zones.IsConnected(zoneMapID, nodeZone) then
                candidates[#candidates + 1] = node
            end
        end
    end

    -- No current-zone preference: the closest eligible neighbor can win.
    -- The model retains faction, world-instance, transition and coordinate
    -- checks, including eligibility for an undiscovered departure.
    local node, distance = ns.Model.FindNearest(candidates, player, preview.faction)
    if node then
        return node, distance, { mode = "zone-distance", zoneMapID = zoneMapID }
    end
    return continentFallback(preview, player, {
        mode = "unavailable", zoneMapID = zoneMapID,
        reason = "No flight master in your current or directly connected zones.",
    })
end

--[[
MIT License

Copyright (c) 2026 tr0tsky

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]

