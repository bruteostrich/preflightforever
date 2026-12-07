local _, ns = ...
local Fares = {}
ns.Fares = Fares

local function integer(value, minimum)
    return type(value) == "number" and value == value and value >= minimum
        and value <= 2147483647 and value == math.floor(value)
end

-- A live fare applies only to the current departure's destination. Never
-- retain that quote after the interaction or apply it to a different source.
-- Away from the NPC, table prices are undiscounted estimates for the exact
-- displayed stop chain. Missing any leg means the complete fare is unknown.
function Fares.Lookup(preview, sourceID, destinationID, route, live)
    if type(preview) ~= "table" or not integer(preview.mapID, 1)
        or not integer(sourceID, 1) or not integer(destinationID, 1)
        or sourceID == destinationID then return nil end

    if type(live) == "table" and live.mapID == preview.mapID and live.sourceID == sourceID
        and type(live.nodes) == "table" then
        local destination
        for _, node in ipairs(live.nodes) do
            if type(node) == "table" and node.id == destinationID then
                if destination then return nil end
                destination = node
            end
        end
        -- Current native availability takes precedence over a stale preview.
        if not destination or destination.state ~= "REACHABLE"
            or destination.special or destination.specialCost or destination.transition then return nil end
        if integer(destination.cost, 0) then return destination.cost, false end
    end

    if type(route) ~= "table" or type(route.points) ~= "table"
        or #route.points < 2 or #route.points > 100
        or (route.mapID ~= nil and route.mapID ~= preview.mapID)
        or (route.sourceID ~= nil and route.sourceID ~= sourceID)
        or (route.destinationID ~= nil and route.destinationID ~= destinationID)
        or type(ns.RouteEdgeInfo) ~= "table" then return nil end

    local total, previous, seen, ids = 0, nil, {}, {}
    for index, point in ipairs(route.points) do
        if type(point) ~= "table" or not integer(point.id, 1) or seen[point.id]
            or point.special or point.transition then return nil end
        if index == 1 and point.id ~= sourceID then return nil end
        seen[point.id], ids[index] = true, tostring(point.id)
        if previous then
            local edges = ns.RouteEdgeInfo[previous]
            local edge = type(edges) == "table" and edges[point.id]
            if type(edge) ~= "table" or not integer(edge.cost, 0) then return nil end
            -- Check before adding to avoid integer overflow in narrow runtimes.
            if edge.cost > 2147483647 - total then return nil end
            total = total + edge.cost
        end
        previous = point.id
    end
    if previous ~= destinationID or #ids ~= #route.points
        or (route.key ~= nil and route.key ~= table.concat(ids, ":")) then return nil end
    return total, true
end
