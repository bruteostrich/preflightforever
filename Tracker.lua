local _, ns = ...
local T = {}
ns.Tracker = T
local A, M = ns.API, ns.Model
local db, snapshot, closedAt, interactionOpen, active, manual
local generation, hookInstalled = 0, false

local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function clock()
    if type(GetTime) ~= "function" then return nil end
    local ok, value = pcall(GetTime)
    if ok and finite(value) then return value end
end

local function speed()
    if type(A.GetFlightSpeedFactor) ~= "function" then return nil end
    local ok, value = pcall(A.GetFlightSpeedFactor)
    if ok and finite(value) and value > 0 then return value end
end

local function cancelTiming()
    generation = generation + 1
    active = nil
end

function T.CancelPending()
    cancelTiming()
    manual = nil
end

function T.Reset()
    T.CancelPending()
    snapshot, closedAt, interactionOpen = nil, nil, false
end

local function arrived(flight)
    local ok, preview = pcall(A.GetPreview, db)
    if not ok or type(preview) ~= "table" or preview.mapID ~= flight.mapID then return false end
    local player = preview.player
    if type(player) ~= "table" or player.instanceID ~= flight.instanceID
        or not finite(player.worldX) or not finite(player.worldY) then return false end
    local dx, dy = player.worldX - flight.worldX, player.worldY - flight.worldY
    return dx * dx + dy * dy <= 175 * 175
end

local function poll(token, sampleOnly)
    local flight = active
    if not flight or token ~= generation then return end
    local now = clock()
    if not now or now < flight.requestedAt or now - flight.requestedAt > 7200
        or speed() ~= flight.speedFactor then
        cancelTiming()
        return
    end
    local ok, context = pcall(A.Context)
    if not ok or type(context) ~= "table" or type(context.onTaxi) ~= "boolean" then
        -- Unknown status cannot establish either takeoff or landing.
        cancelTiming()
        return
    end
    if context.onTaxi then
        flight.startedAt = flight.startedAt or now
    elseif flight.startedAt then
        local seconds = now - flight.startedAt
        cancelTiming()
        if context.dead == false and seconds >= 1 and seconds <= 7200 and arrived(flight) then
            M.RecordDuration(db, flight.mapID, flight.sourceID, flight.destinationID,
                flight.key, seconds, flight.speedFactor)
        end
        return
    elseif now - flight.requestedAt >= 3 then
        cancelTiming()
        return
    end
    if not sampleOnly then C_Timer.After(0.2, function() poll(token) end) end
end

-- Resolve the native itinerary at normal speed before applying this rider's perk.
local function normalSeconds(live, node, route)
    local faction = type(A.Faction) == "function" and A.Faction() or nil
    return ns.Timings.Resolve(db, faction, live.mapID, live.sourceID, node.id, route)
end

local function expectedSeconds(live, node, route, factor)
    local ok, seconds = pcall(normalSeconds, live, node, route)
    if ok and finite(seconds) and seconds > 0 then return seconds / factor end
end

-- Seconds left on the current flight, or nil when no timed flight is in the
-- air: not yet airborne, already landed, or no time to count down from.
function T.Remaining()
    local flight, now = active, clock()
    if not flight or not flight.expected or not flight.startedAt or not now then return nil end
    return math.max(0, flight.expected - (now - flight.startedAt))
end

local function nodeForSlot(live, slot)
    if type(live) ~= "table" or type(live.nodes) ~= "table"
        or not finite(slot) or slot < 1 or slot ~= math.floor(slot) then return end
    local node
    for _, candidate in ipairs(live.nodes) do
        if candidate.slot == slot then
            if node then return end
            node = candidate
        end
    end
    if node and node.state == "REACHABLE" and not node.special and not node.transition then return node end
end

-- A native selection can fulfill the queue even without route geography or
-- timing data. The posthook alone is not proof that the server accepted it.
local function watchManual(live, node, now)
    local queue = db.queue
    if ns.attempt or not queue or queue.mapID ~= live.mapID or queue.sourceID ~= live.sourceID
        or queue.destinationID ~= node.id then return end
    local token, checks = {}, 0
    manual = token
    local function check()
        if manual ~= token then return end
        local current = clock()
        if ns.attempt or db.queue ~= queue or not current or current < now or current - now > 3.2 then return end
        checks = checks + 1
        local ok, context = pcall(A.Context)
        if ok and type(context) == "table" and context.onTaxi == true then
            manual = nil
            ns.ManualDepartureConfirmed(queue)
        elseif checks < 15 then
            C_Timer.After(0.2, check)
        end
    end
    C_Timer.After(0.2, check)
end

function T.BeforeTake(live, slot, native)
    if active and active.startedAt then
        -- A player may depart again before the next landing check. Settle
        -- the first trip now, but ignore stray selections while still aloft.
        poll(generation, true)
        if active then return false end
    end
    -- Every new selection replaces an unconfirmed one, even when we cannot
    -- time it. A matching manual queue can still be confirmed independently.
    local polling = active ~= nil
    active, manual = nil, nil
    if type(db) ~= "table" or type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return false end
    local now, node = clock(), nodeForSlot(live, slot)
    if not now or not node then return false end
    if native then watchManual(live, node, now) end
    local factor = speed()
    if not factor then return false end
    local route = node.route
    if type(route) ~= "table" or type(route.key) ~= "string" or type(route.points) ~= "table" then return false end
    local first, last = route.points[1], route.points[#route.points]
    if type(first) ~= "table" or type(last) ~= "table" or first.id ~= live.sourceID or last.id ~= node.id
        or not finite(last.instanceID) or not finite(last.worldX) or not finite(last.worldY) then return false end
    active = { mapID = live.mapID, sourceID = live.sourceID, destinationID = node.id,
        key = route.key, requestedAt = now, speedFactor = factor,
        instanceID = last.instanceID, worldX = last.worldX, worldY = last.worldY,
        expected = expectedSeconds(live, node, route, factor) }
    -- Reuse the pending poll for a retry or our own secure posthook.
    -- A new poll must invalidate any callbacks from abandoned selections.
    if not polling then
        generation = generation + 1
        local token = generation
        C_Timer.After(0.2, function() poll(token) end)
    end
    return true
end

function T.SetSnapshot(live)
    if not interactionOpen or type(live) ~= "table"
        or live.mapID ~= snapshot.mapID or live.sourceID ~= snapshot.sourceID then
        if active and active.startedAt then poll(generation, true) else T.CancelPending() end
    end
    snapshot = type(live) == "table" and live or nil
    closedAt, interactionOpen = nil, snapshot ~= nil
end

function T.CloseInteraction()
    closedAt, interactionOpen = clock(), false
end

function T.Init(database)
    db = database
    T.Reset()
    if not hookInstalled and type(hooksecurefunc) == "function" then
        local ok = pcall(hooksecurefunc, "TakeTaxiNode", function(slot)
            local now = clock()
            -- Native TakeTaxiNode can synchronously close the map before
            -- its secure posthook runs. Keep that snapshot for this call.
            local justClosed = now and closedAt and now >= closedAt and now - closedAt <= 0.5
            T.BeforeTake((interactionOpen or justClosed) and snapshot or nil, slot, true)
        end)
        hookInstalled = ok
    end
end
