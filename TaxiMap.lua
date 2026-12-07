local _, ns = ...
local T = {}
ns.TaxiMap = T

-- The flight master uses separate square artwork and map assignments, not
-- the continent world map. Keep saved nodes/routes in their canonical map;
-- transform only their display positions. Values are from Forever build
-- 1.60.1.71091 UiMapAssignment, UiMapXMapArt and UiMapArtTile (research/sources).
local maps = {
    [1414] = { mapID = 1464, fileID = 7961420, size = 512,
        instanceID = 1, maxX = 12470, maxY = 10970, extent = 24340 },
    [1415] = { mapID = 1463, fileID = 8033753, size = 512,
        instanceID = 0, maxX = 5817, maxY = 9917, extent = 21797 },
}

local function Readable(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return nil end
    end
    return value
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return Readable(a), Readable(b) end
end

local function Field(object, key)
    object = Readable(object)
    if object == nil then return nil end
    local ok, value = pcall(function() return object[key] end)
    if ok then return Readable(value) end
end

local function Number(value)
    value = Readable(value)
    if type(value) == "number" and value == value and value > -math.huge and value < math.huge then
        return value
    end
end

local function XY(vector)
    local x, y = Call(Field(vector, "GetXY"), vector)
    x, y = Number(x), Number(y)
    if not x or not y then x, y = Number(Field(vector, "x")), Number(Field(vector, "y")) end
    return x, y
end

local function Position(x, y)
    x, y = Number(x), Number(y)
    if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x, y end
end

function T.GetDescriptor(canonicalMapID)
    canonicalMapID = Number(canonicalMapID)
    return canonicalMapID and maps[canonicalMapID] or nil
end

function T.Project(canonicalMapID, point)
    canonicalMapID = Number(canonicalMapID)
    if not canonicalMapID then return nil end
    local descriptor = T.GetDescriptor(canonicalMapID)
    if not descriptor then
        return Position(Field(point, "x"), Field(point, "y"))
    end

    local instanceID = Number(Field(point, "instanceID"))
    local wx, wy = Number(Field(point, "worldX")), Number(Field(point, "worldY"))
    if instanceID == nil or not wx or not wy then
        -- Older caches can lack world coordinates. Ask the client to decode
        -- their canonical map positions before applying taxi-map geometry.
        local x, y = Position(Field(point, "x"), Field(point, "y"))
        local vector = x and Call(CreateVector2D, x, y)
        if vector then
            local world
            instanceID, world = Call(Field(C_Map, "GetWorldPosFromMapPos"), canonicalMapID, vector)
            instanceID, wx, wy = Number(instanceID), XY(world)
        end
    end
    if instanceID ~= descriptor.instanceID or not wx or not wy then return nil end

    local vector = Call(CreateVector2D, wx, wy)
    if vector then
        local returnedMap, position = Call(Field(C_Map, "GetMapPosFromWorldPos"), instanceID, vector, descriptor.mapID)
        if Number(returnedMap) == descriptor.mapID then
            local x, y = Position(XY(position))
            if x and y then return x, y end
        end
    end

    -- The same transform as UiMapAssignment: world north/west axes are
    -- reversed relative to the map's down/right axes. This fallback was
    -- checked against 276 actual TaxiNodePosition values from 89 native
    -- routes on both continents, matching all saved two-decimal coordinates.
    return Position((descriptor.maxY - wy) / descriptor.extent,
        (descriptor.maxX - wx) / descriptor.extent)
end
