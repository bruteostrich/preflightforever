local ns = {}
assert(loadfile("Model.lua"))("PreflightForever", ns)
assert(loadfile("RoutesData.lua"))("PreflightForever", ns)
assert(loadfile("Timings.lua"))("PreflightForever", ns)
local T = ns.Timings
local passed = 0

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, run)
    local ok, message = pcall(run)
    if not ok then error(name .. ": " .. tostring(message), 0) end
    passed = passed + 1
    print("ok - " .. name)
end

test("Forever corrections override baseline Classic Era durations", function()
    equal(T.Lookup(1, 1414, 22, 80), 217)
    equal(T.Lookup(2, 1415, 4, 2), 82)
    equal(T.Lookup(1, 1414, 3203, 11), 582)
end)

test("numeric and named factions resolve the same baseline seconds", function()
    equal(T.Lookup(1, 1415, 10, 11), 112)
    equal(T.Lookup("Horde", 1415, 10, 11), 112)
    equal(T.Lookup("Alliance", 1415, 4, 2), 82)
    equal(T.Lookup(2, 1415, 10, 11), nil)
end)

local function path(...)
    local ids, points = { ... }, {}
    for i, id in ipairs(ids) do points[i] = { id = id } end
    return { points = points, key = table.concat(ids, ":") }
end

test("a close endpoint time preserves the shorter joined flight", function()
    -- Stormwind to Southshore takes about 444s. Separate legs total 494s.
    local seconds, source = T.Lookup(2, 1415, 2, 14, path(2, 6, 7, 14))
    equal(seconds, 443)
    equal(source, "InFlight database estimate")
end)

test("large endpoint errors in either direction fall back to the exact stops", function()
    local seconds, source = T.Lookup(2, 1415, 6, 5, path(6, 2, 5))
    equal(seconds, 323)
    equal(source, "InFlight route-leg estimate")
    equal(T.Lookup(2, 1415, 6, 12, path(6, 2, 12)), 326)
    equal(T.Lookup(2, 1414, 32, 33, path(32, 37, 33)), 454)
    equal(T.Lookup(1, 1415, 10, 68, path(10, 11, 68)), 373)
    equal(T.Lookup(1, 1415, 10, 11, path(10, 13, 11)), 234)
end)

test("newer endpoint data wins when consistent with the route", function()
    equal(T.Lookup(2, 1414, 52, 27, path(52, 65, 26, 27)), 376)
    equal(T.Lookup(2, 1414, 39, 41, path(39, 31, 41)), 354)
    equal(T.Lookup(2, 1415, 19, 8, path(19, 12, 5, 3276, 8)), 534)
    equal(T.Lookup(2, 1415, 2, 3276, path(2, 5, 3276)), 245)
end)

test("a missing time uses the directed length for the correct faction only", function()
    local seconds, source = T.Lookup(2, 1415, 8, 3276, path(8, 3276))
    equal(seconds, 5531 / 30)
    equal(source, "Flight path estimate")
    equal(T.Lookup(2, 1415, 71, 3276), 3936 / 30)
    equal(T.Lookup(2, 1415, 3276, 71), 3676 / 30)
    equal(T.Lookup(1, 1415, 8, 3276), nil)
    equal(T.Lookup(1, 1415, 17, 3203), 9767 / 30)
    equal(T.Lookup(1, 1414, 3242, 53), 3967 / 30)
    equal(T.Lookup(2, 1414, 52, 3242, path(52, 3242)), 4057 / 30)
end)

test("every bundled directed link has a plausible time for an eligible faction", function()
    local covered = 0
    for i = 1, #ns.RouteEdges, 3 do
        local a, b, yards = ns.RouteEdges[i], ns.RouteEdges[i + 1], ns.RouteEdges[i + 2]
        local found = false
        for faction = 1, 2 do
            local seconds, source = T.Lookup(faction, 1415, a, b, path(a, b))
            if seconds then
                found, covered = true, covered + 1
                if source == "Flight path estimate" then equal(seconds, yards / 30) end
                assert(math.abs(seconds - yards / 30) < 0.15 * yards / 30)
            end
        end
        assert(found, "missing time for " .. a .. " to " .. b)
    end
    equal(covered, 288)
end)

test("a measured time only applies to the same ordered itinerary and continent", function()
    local db = { flightDurations = { [1415] = { ["6:2:5"] = 309 } } }
    local seconds, source = T.Resolve(db, 2, 1415, 6, 5, path(6, 2, 5))
    equal(seconds, 309)
    equal(source, "Recorded flight")
    assert(T.Resolve(db, 2, 1415, 6, 5, path(6, 74, 71, 5)) ~= 309)
    assert(T.Resolve(db, 2, 1414, 6, 5, path(6, 2, 5)) ~= 309)
    local wrong = path(6, 74, 71, 5)
    wrong.key = "6:2:5"
    equal(T.Resolve(db, 2, 1415, 6, 5, wrong), nil)
    equal(T.Lookup(2, 1415, 6, 5, path(6, 2, 6, 5)), nil)
end)

test("a missing endpoint estimate can sum complete observed route legs", function()
    equal(T.Lookup(1, 1414, 25, 69), nil)
    local seconds, source = T.Lookup(1, 1414, 25, 69, { points = { { id = 25 }, { id = 22 }, { id = 69 } } })
    equal(seconds, 714)
    equal(source, "InFlight route-leg estimate")
    -- Newly timed Farholde legs and a revised Menethil time participate
    -- when there is no full origin-to-destination entry.
    equal(T.Lookup(2, 1415, 3276, 45, path(3276, 5, 12, 45)), 288)
    equal(T.Lookup(2, 1415, 45, 14, path(45, 12, 2, 6, 7, 14)), 676)
end)

test("a route with an unknown leg does not yield a partial estimate", function()
    equal(T.Lookup(1, 1414, 25, 69, { points = { { id = 25 }, { id = 99999 }, { id = 69 } } }), nil)
    equal(T.Lookup(1, 1414, 25, 69, { points = { { id = 25 }, { id = 22 }, { id = 99999 }, { id = 69 } } }), nil)
end)

test("invalid routes and endpoint mismatches cannot produce timings", function()
    equal(T.Lookup(1, 1414, 25, 69, { points = { { id = 22 }, { id = 69 } } }), nil)
    equal(T.Lookup(1, 1414, 25, 69, { points = { { id = 25 }, { id = 22 } } }), nil)
    equal(T.Lookup(1, 1414, 25, 69, { points = { { id = 25 }, { id = 25 }, { id = 69 } } }), nil)
    equal(T.Lookup(1, 1414, 25, 69, { points = { { id = 25 }, "bad", { id = 69 } } }), nil)
end)

test("unknown nodes, other-era data and invalid identifiers remain unavailable", function()
    equal(T.Lookup(1, 1414, 99999, 11), nil)
    equal(T.Lookup(1, 1945, 99, 100), nil)
    equal(T.Lookup(0, 1415, 10, 11), nil)
    equal(T.Lookup(1, nil, 10, 11), nil)
    equal(T.Lookup(1, 1415, 10, 10), nil)
    equal(T.Lookup(1, 1415, 10.5, 11), nil)
end)

test("speed boosts are left to the caller and never baked into database values", function()
    local baseline = T.Lookup(1, 1415, 10, 11)
    equal(baseline, 112)
    local boosted = baseline / 1.2
    assert(boosted < baseline)
    equal(T.Lookup(1, 1415, 10, 11), 112)
end)

print(passed .. " timing database tests passed")
