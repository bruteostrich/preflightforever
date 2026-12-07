local passed = 0
local ns = {}
assert(loadfile("Model.lua"))("PreflightForever", ns)
assert(loadfile("ZoneConnections.lua"))("PreflightForever", ns)
local Zones = ns.ZoneConnections

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function near(actual, expected)
    assert(type(actual) == "number" and math.abs(actual - expected) < 0.001,
        "expected approximately " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, run)
    local ok, err = pcall(run)
    assert(ok, name .. ": " .. tostring(err))
    passed = passed + 1
    print("ok - " .. name)
end

local function point(id, zone, x, y, faction)
    return { id = id, name = "Flight point " .. id, zoneMapID = zone,
        instanceID = 0, worldX = x, worldY = y, faction = faction or 2 }
end

local function preview(nodes, zone)
    return { mapID = 1415, faction = 2, nodes = nodes,
        player = { instanceID = 0, worldX = 0, worldY = 0, zoneMapID = zone or 1418 } }
end

test("Badlands 18,74 excludes Morgan's Vigil and chooses the closest connected-zone master", function()
    -- Positions from the native 1.60.1.71091 TaxiNodes.csv. Zone lookup is
    -- deliberately left to the bundled native node-ID mapping.
    local p = preview({
        point(71, nil, -8364.6103515625, -2738.3500976562),
        point(74, nil, -6552.58984375, -1168.2700195312),
        point(8, nil, -5421.91015625, -2930.0100097656),
        point(3276, nil, -9104.099609375, -4830.4702148438),
    })
    p.player.worldX, p.player.worldY = -7116.749794921838, -2526.9165039062
    local unrestricted = ns.Model.FindNearest(p.nodes, p.player, p.faction)
    equal(unrestricted.id, 71)
    local chosen, distance, info = Zones.FindNearest(p)
    equal(chosen.id, 74)
    near(distance, 1471.1209059797761)
    equal(info.mode, "zone-distance")
end)

test("a closer neighboring-zone point beats a farther point in the current zone", function()
    local p = preview({ point(90001, 1418, 30, 40), point(90002, 1432, 3, 4) })
    local chosen, distance = Zones.FindNearest(p)
    equal(chosen.id, 90002)
    equal(distance, 5)
end)

test("connections do not expand transitively through another neighboring zone", function()
    local p = preview({ point(90001, 1428, 1, 0), point(90002, 1427, 20, 0) })
    local chosen, distance = Zones.FindNearest(p)
    equal(chosen.id, 90002)
    equal(distance, 20)
end)

test("Badlands has direct exits to Searing Gorge Loch Modan and Forever's Riverglades", function()
    for _, neighbor in ipairs({ 1427, 1432, 2548 }) do
        assert(Zones.IsConnected(1418, neighbor))
        assert(Zones.IsConnected(neighbor, 1418))
    end
    assert(not Zones.IsConnected(1418, 1428))
end)

test("current-zone points remain eligible without any neighboring-zone candidate", function()
    local chosen, distance = Zones.FindNearest(preview({ point(90001, 1418, 0, 0) }))
    equal(chosen.id, 90001)
    equal(distance, 0)
end)

test("city entrances are direct connections without admitting another zone beyond them", function()
    assert(Zones.IsConnected(1453, 1429)) -- Stormwind to Elwynn.
    assert(Zones.IsConnected(1429, 1453))
    assert(not Zones.IsConnected(1453, 1436)) -- Westfall is beyond Elwynn.
    local chosen = Zones.FindNearest(preview({ point(90001, 1436, 1, 0),
        point(90002, 1429, 3, 4) }, 1453))
    equal(chosen.id, 90002)
end)

test("the locked Loch Modan gate is eligible only after its required quest", function()
    local oldQuestLog = C_QuestLog
    C_QuestLog = nil
    assert(not Zones.IsConnected(1432, 1427))
    C_QuestLog = { IsQuestFlaggedCompleted = function(id)
        equal(id, 3201)
        return false
    end }
    assert(not Zones.IsConnected(1432, 1427))
    C_QuestLog.IsQuestFlaggedCompleted = function(id)
        equal(id, 3201)
        return true
    end
    assert(Zones.IsConnected(1432, 1427))
    assert(Zones.IsConnected(1427, 1432))
    C_QuestLog = oldQuestLog
end)

test("faction instance and transition exclusions still apply after the zone filter", function()
    local enemy = point(90001, 1418, 0, 0, 1)
    local otherInstance = point(90002, 1418, 1, 0)
    otherInstance.instanceID = 1
    local transition = point(90003, 1418, 2, 0)
    transition.transition = true
    local neutral = point(90004, 1432, 3, 4, 0)
    local chosen, distance = Zones.FindNearest(preview({ enemy, otherInstance, transition, neutral }))
    equal(chosen.id, 90004)
    equal(distance, 5)
end)

test("undiscovered departure points are still eligible", function()
    local unknown = point(90001, 1427, 3, 4)
    unknown.learned, unknown.locked = false, true
    local known = point(90002, 1432, 30, 40)
    known.learned = true
    local chosen = Zones.FindNearest(preview({ known, unknown }))
    equal(chosen.id, 90001)
end)

test("missing current-zone information falls back to the closest point on the continent", function()
    local p = preview({ point(90001, 1428, 1, 0), point(90002, 1428, 5, 0) })
    p.player.zoneMapID = nil
    local chosen, distance, info = Zones.FindNearest(p)
    equal(chosen.id, 90001)
    equal(distance, 1)
    equal(info.mode, "continent-distance")
    assert(type(info.reason) == "string" and info.reason ~= "")
end)

test("unknown node-zone metadata cannot bypass the connected-zone filter", function()
    local chosen = Zones.FindNearest(preview({ point(90001, nil, 1, 0), point(90002, 1432, 3, 4) }))
    equal(chosen.id, 90002)
end)

test("explicit native zones remain usable before their IDs enter the static zone list", function()
    local p = preview({ point(90001, 99991, 3, 4) }, 99991)
    local chosen, distance, info = Zones.FindNearest(p)
    equal(chosen.id, 90001)
    equal(distance, 5)
    equal(info.mode, "zone-distance")
    equal(info.zoneMapID, 99991)

    -- A raw map ID does not establish that the map is an outdoor zone, so
    -- the zone rule does not apply and the continent fallback is used.
    p.player.zoneMapID, p.player.mapID = nil, 99991
    chosen, distance, info = Zones.FindNearest(p)
    equal(chosen.id, 90001)
    equal(distance, 5)
    equal(info.mode, "continent-distance")
    assert(type(info.reason) == "string" and info.reason ~= "")
end)

test("an explicit unlisted node zone overrides its static taxi-ID zone", function()
    -- Taxi 74 normally maps to connected Searing Gorge, but the native zone wins.
    local chosen = Zones.FindNearest(preview({ point(74, 99991, 1, 0),
        point(90002, 1432, 3, 4) }))
    equal(chosen.id, 90002)
end)

test("no candidate in the allowed zones falls back to the closest point on the continent", function()
    local chosen, distance, info = Zones.FindNearest(preview({ point(90001, 1428, 1, 0) }))
    equal(chosen.id, 90001)
    equal(distance, 1)
    equal(info.mode, "continent-distance")
    equal(info.zoneMapID, 1418)
    assert(type(info.reason) == "string" and info.reason ~= "")
end)

test("the fallback still applies faction and instance rules and can find nothing", function()
    local enemy = point(90001, 1428, 1, 0, 1)
    local otherInstance = point(90002, 1428, 2, 0)
    otherInstance.instanceID = 1
    local chosen, distance, info = Zones.FindNearest(preview({ enemy, otherInstance }))
    equal(chosen, nil)
    equal(distance, nil)
    equal(info.mode, "unavailable")
    chosen, distance, info = Zones.FindNearest(preview({}))
    equal(chosen, nil)
    equal(info.mode, "unavailable")
end)

test("Elwynn Forest connects directly to Duskwood", function()
    assert(Zones.IsConnected(1429, 1431))
    assert(Zones.IsConnected(1431, 1429))
    local chosen = Zones.FindNearest(preview({ point(90001, 1431, 3, 4), point(90002, 1436, 30, 40) }, 1429))
    equal(chosen.id, 90001)
end)

test("equal distances choose a stable node ID and malformed positions are ignored", function()
    local invalid = point(90001, 1418, math.huge, 0)
    local chosen, distance = Zones.FindNearest(preview({ invalid,
        point(90003, 1432, -3, -4), point(90002, 1427, 3, 4) }))
    equal(chosen.id, 90002)
    equal(distance, 5)
end)

print(string.format("%d connected-zone selection tests passed", passed))
