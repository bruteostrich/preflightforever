local ns = {}
assert(loadfile("TaxiMap.lua"))("PreflightForever", ns)
local T, passed = ns.TaxiMap, 0
local secret = {}

local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected))
end

local function near(actual, expected)
    assert(type(actual) == "number" and math.abs(actual - expected) < 0.000001,
        tostring(actual) .. " not close to " .. tostring(expected))
end

local function vector(x, y)
    return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
end

local function test(name, fn)
    C_Map, CreateVector2D = nil, nil
    issecretvalue = function(value) return value == secret end
    local ok, err = pcall(fn)
    assert(ok, name .. ": " .. tostring(err))
    passed = passed + 1
end

test("canonical continents select the native taxi art", function()
    equal(T.GetDescriptor(1414).mapID, 1464)
    equal(T.GetDescriptor(1414).fileID, 7961420)
    equal(T.GetDescriptor(1414).size, 512)
    equal(T.GetDescriptor(1415).mapID, 1463)
    equal(T.GetDescriptor(1415).fileID, 8033753)
    equal(T.GetDescriptor(9999), nil)
end)

test("engine projection uses the taxi map without altering canonical data", function()
    CreateVector2D = vector
    C_Map = { GetMapPosFromWorldPos = function(instanceID, world, mapID)
        equal(instanceID, 0)
        equal(world.x, -4821.779296875)
        equal(world.y, -1155.43994140625)
        equal(mapID, 1463)
        return mapID, vector(0.501, 0.491)
    end }
    local point = { instanceID = 0, worldX = -4821.779296875, worldY = -1155.43994140625,
        x = 0.4873718023300171, y = 0.5236539840698242 }
    local x, y = T.Project(1415, point)
    near(x, 0.501)
    near(y, 0.491)
    equal(point.x, 0.4873718023300171)
    equal(point.y, 0.5236539840698242)
end)

test("fallback matches native Ironforge and Stormwind taxi positions", function()
    local cases = {
        { worldX = -4821.779296875, worldY = -1155.43994140625, native = "0.51:0.49" },
        { worldX = -8832.7705078125, worldY = 478.623046875, native = "0.43:0.67" },
    }
    for _, point in ipairs(cases) do
        point.instanceID = 0
        local x, y = T.Project(1415, point)
        equal(string.format("%.2f:%.2f", x, y), point.native)
    end
end)

test("Kalimdor fallback matches the native Gadgetzan to Theramore route", function()
    local points = {
        { instanceID = 1, worldX = -7223.97021484375, worldY = -3734.58837890625 },
        { instanceID = 1, worldX = -3825.3701171875, worldY = -4516.58056640625 },
    }
    local keys = {}
    for _, point in ipairs(points) do
        local x, y = T.Project(1414, point)
        keys[#keys + 1] = string.format("%.2f:%.2f", x, y)
    end
    equal(table.concat(keys, ":"), "0.60:0.81:0.64:0.67")
end)

test("Kalimdor square bounds place cardinal points and preserve zeroes", function()
    local x, y = T.Project(1414, { instanceID = 1, worldX = 12470, worldY = 10970 })
    equal(x, 0)
    equal(y, 0)
    x, y = T.Project(1414, { instanceID = 1, worldX = -11870, worldY = -13370 })
    equal(x, 1)
    equal(y, 1)
    x, y = T.Project(1414, { instanceID = 1, worldX = 300, worldY = -1200 })
    near(x, 0.5)
    near(y, 0.5)
end)

test("old canonical positions are decoded by the client first", function()
    CreateVector2D = vector
    C_Map = { GetWorldPosFromMapPos = function(mapID, pos)
        equal(mapID, 1414)
        near(pos.x, 0.4)
        near(pos.y, 0.6)
        return 1, vector(300, -1200)
    end }
    local x, y = T.Project(1414, { x = 0.4, y = 0.6 })
    near(x, 0.5)
    near(y, 0.5)
end)

test("failed or unsuitable engine projections use verified world bounds", function()
    CreateVector2D = vector
    for _, fn in ipairs({
        function() error("Unavailable") end,
        function() return 1414, vector(0.2, 0.2) end,
        function() return 1464, vector(secret, secret) end,
        function() return 1464, vector(2, -1) end,
    }) do
        C_Map = { GetMapPosFromWorldPos = fn }
        local x, y = T.Project(1414, { instanceID = 1, worldX = 300, worldY = -1200 })
        near(x, 0.5)
        near(y, 0.5)
    end
end)

test("other maps retain their existing valid map coordinates", function()
    local x, y = T.Project(9999, { x = 0.25, y = 0.75 })
    near(x, 0.25)
    near(y, 0.75)
    equal(T.Project(9999, { x = -1, y = 0.5 }), nil)
end)

test("unsafe or mismatched inputs cannot become taxi map points", function()
    for _, point in ipairs({
        {}, secret,
        { x = 0.5, y = 0.5 }, -- World and taxi normalized coordinates differ.
        { instanceID = 0, worldX = 300, worldY = -1200 },
        { instanceID = 1, worldX = secret, worldY = -1200 },
        { instanceID = 1, worldX = 0/0, worldY = -1200 },
        { instanceID = 1, worldX = math.huge, worldY = -1200 },
        { instanceID = 1, worldX = 12471, worldY = -1200 },
    }) do equal(T.Project(1414, point), nil) end
    equal(T.Project(1414, nil), nil)
    equal(T.Project(secret, { x = 0.5, y = 0.5 }), nil)
    equal(T.GetDescriptor(secret), nil)
end)

print("Passed " .. passed .. " taxi map tests")
