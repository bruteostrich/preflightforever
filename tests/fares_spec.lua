local ns = {}
assert(loadfile("Fares.lua"))("PreflightForever", ns)
local Fares = ns.Fares
local passed = 0

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, run)
    ns.RouteEdgeInfo = {
        [2] = { [4] = { cost = 110 }, [5] = { cost = 200 } },
        [4] = { [5] = { cost = 330 } },
        [26] = { [27] = { cost = 0 } },
    }
    local ok, message = pcall(run)
    if not ok then error(name .. ": " .. tostring(message), 0) end
    passed = passed + 1
    print("ok - " .. name)
end

local preview = { mapID = 1415 }
local function route(...)
    local ids, points = { ... }, {}
    for _, id in ipairs(ids) do points[#points + 1] = { id = id } end
    return { points = points }
end
local function live(cost)
    return { mapID = 1415, sourceID = 2,
        nodes = { { id = 5, state = "REACHABLE", cost = cost } } }
end

test("a current source's native price wins without requiring an estimated route", function()
    local cost, estimated = Fares.Lookup(preview, 2, 5, nil, live(175))
    equal(cost, 175)
    equal(estimated, false)
    equal(Fares.Lookup(preview, 2, 5, route(2, 4, 5), live(175)), 175)
end)

test("another source or continent cannot supply the displayed fare", function()
    local snapshot = live(175)
    snapshot.sourceID = 4
    local cost, estimated = Fares.Lookup(preview, 2, 5, route(2, 4, 5), snapshot)
    equal(cost, 440)
    equal(estimated, true)
    snapshot.sourceID, snapshot.mapID = 2, 1414
    equal(Fares.Lookup(preview, 2, 5, route(2, 4, 5), snapshot), 440)
end)

test("base estimates follow every displayed hop rather than the endpoint shortcut", function()
    local cost, estimated = Fares.Lookup(preview, 2, 5, route(2, 4, 5))
    equal(cost, 440)
    equal(estimated, true)
    equal(Fares.Lookup(preview, 2, 5, route(2, 5)), 200)
end)

test("missing route legs never produce a partial fare", function()
    equal(Fares.Lookup(preview, 2, 5, route(2, 4, 999, 5)), nil)
    ns.RouteEdgeInfo[4][5] = nil
    equal(Fares.Lookup(preview, 2, 5, route(2, 4, 5)), nil)
    equal(Fares.Lookup(preview, 2, 5, nil), nil)
end)

test("native and bundled free flights remain zero instead of unavailable", function()
    local cost, estimated = Fares.Lookup(preview, 2, 5, nil, live(0))
    equal(cost, 0)
    equal(estimated, false)
    cost, estimated = Fares.Lookup(preview, 26, 27, route(26, 27))
    equal(cost, 0)
    equal(estimated, true)
end)

test("native unavailable or special destinations cannot fall back to an ordinary fare", function()
    for _, field in ipairs({ "special", "specialCost", "transition" }) do
        local snapshot = live(175)
        snapshot.nodes[1][field] = true
        equal(Fares.Lookup(preview, 2, 5, route(2, 5), snapshot), nil)
    end
    local snapshot = live(175)
    snapshot.nodes[1].state = "UNREACHABLE"
    equal(Fares.Lookup(preview, 2, 5, route(2, 5), snapshot), nil)
    snapshot.nodes = {}
    equal(Fares.Lookup(preview, 2, 5, route(2, 5), snapshot), nil)
    snapshot = live(175)
    snapshot.nodes[2] = { id = 5, state = "REACHABLE", cost = 1 }
    equal(Fares.Lookup(preview, 2, 5, route(2, 5), snapshot), nil)
end)

test("missing native prices use an explicitly estimated complete route", function()
    local cost, estimated = Fares.Lookup(preview, 2, 5, route(2, 5), live(nil))
    equal(cost, 200)
    equal(estimated, true)
end)

test("mismatched or malformed routes cannot quote a base fare", function()
    equal(Fares.Lookup(preview, 2, 5, route(4, 5)), nil)
    equal(Fares.Lookup(preview, 2, 5, route(2, 4)), nil)
    equal(Fares.Lookup(preview, 2, 5, route(2, 4, 2, 5)), nil)
    for key, value in pairs({ mapID = 1414, sourceID = 4, destinationID = 4, key = "2:4:5" }) do
        local chain = route(2, 5)
        chain[key] = value
        equal(Fares.Lookup(preview, 2, 5, chain), nil)
    end
    local chain = route(2, 5)
    chain.points[2] = "invalid"
    equal(Fares.Lookup(preview, 2, 5, chain), nil)
    chain = route(2, 5)
    chain.points[2].transition = true
    equal(Fares.Lookup(preview, 2, 5, chain), nil)
    equal(Fares.Lookup(nil, 2, 5, route(2, 5)), nil)
    equal(Fares.Lookup(preview, 2, 2, route(2, 5)), nil)
    equal(Fares.Lookup(preview, "2", 5, route(2, 5)), nil)
end)

test("negative fractional nonfinite and overflowing prices cannot be displayed", function()
    for _, bad in ipairs({ -1, 1.5, math.huge, 0/0, 2147483648 }) do
        ns.RouteEdgeInfo[2][5].cost = bad
        equal(Fares.Lookup(preview, 2, 5, route(2, 5)), nil)
        equal(Fares.Lookup(preview, 2, 5, route(2, 5), live(bad)), nil)
    end
    ns.RouteEdgeInfo[2][4].cost = 2147483647
    equal(Fares.Lookup(preview, 2, 5, route(2, 4, 5)), nil)
end)

test("looking up prices never changes live quotes or route data", function()
    local chain, snapshot = route(2, 4, 5), live(175)
    Fares.Lookup(preview, 2, 5, chain, snapshot)
    equal(chain.cost, nil)
    equal(chain.points[2].id, 4)
    equal(snapshot.nodes[1].cost, 175)
    equal(ns.RouteEdgeInfo[2][5].cost, 200)
end)

print(passed .. " fare tests passed")
