local addonName, ns = ...
local M, A = ns.Model, ns.API
local events = CreateFrame("Frame")
ns.events = events
ns.version = "0.7.10"
local session = 0

function ns.Print(message)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffcf70Preflight Forever:|r " .. message) end
end

function ns.Refresh()
    if not ns.db then return end
    local preview, reason = A.GetPreview(ns.db)
    ns.preview = preview
    ns.origin, ns.distance, ns.departureInfo = nil, nil, nil
    if preview then
        -- An open native interaction identifies the master we're already at.
        if ns.taxiOpen and ns.live and ns.live.mapID == preview.mapID then
            for _, node in ipairs(preview.nodes) do
                if node.id == ns.live.sourceID then
                    ns.origin, ns.distance = node, 0
                    ns.departureInfo = { mode = "at-flight-master" }
                    break
                end
            end
        end
        if not ns.origin and ns.Party then
            ns.origin = ns.Party.GetDeparture(preview)
            if ns.origin then ns.departureInfo = { mode = "party-flight" } end
        end
        if not ns.origin then
            if ns.ZoneConnections then
                ns.origin, ns.distance, ns.departureInfo = ns.ZoneConnections.FindNearest(preview)
                if ns.Party then ns.Party.NoteNearest(preview, ns.origin) end
            else
                ns.origin, ns.distance = M.FindNearest(preview.nodes, preview.player, preview.faction)
            end
        end
        preview.departureInfo = ns.departureInfo
    end
    ns.UI.Render(preview, ns.origin, ns.distance, reason)
    local known, total = 0, 0
    for _, node in ipairs(preview and preview.nodes or {}) do
        total = total + 1
        if node.learned == true then known = known + 1 end
    end
    -- Keep map/art identifiers and counts for diagnosing actual client data.
    ns.db.lastDiagnostics = { version = ns.version, mapID = preview and preview.mapID,
        known = known, total = total, needsFlightSync = preview and preview.needsFlightSync,
        unverified = preview and preview.unverifiedCount, remoteKnown = preview and preview.remoteKnownCount,
        art = ns.UI.GetMapDiagnostics and ns.UI.GetMapDiagnostics() or nil, reason = reason,
        departure = ns.departureInfo }
end

local function recordTaxiSnapshot(live)
    M.RecordSnapshot(ns.db, live, time())
    local queue = ns.db.queue
    if queue and queue.pendingVerification and queue.mapID == live.mapID and queue.sourceID == live.sourceID then
        local offered
        for _, node in ipairs(live.nodes) do
            if node.id == queue.destinationID then offered = node; break end
        end
        -- A complete native list without the destination is also a refusal:
        -- the flight map omits points this character hasn't discovered.
        local refusal
        if offered and (offered.state == "UNREACHABLE" or offered.transition or offered.special) then
            refusal = "This flight master cannot offer the flight to " .. queue.destinationName .. ". Queue cleared."
        elseif not offered and live.complete == true then
            refusal = "This flight master doesn't list " .. queue.destinationName
                .. ". Your character may not have discovered it yet. Queue cleared."
        elseif offered and offered.state == "REACHABLE" then
            queue.pendingVerification, queue.keptPending = nil, nil
            if ns.Party then ns.Party.Verified(queue) end
        end
        if refusal then
            if ns.Party then ns.Party.ClearQueue(queue, true) end
            ns.db.queue = nil
            ns.Print(refusal)
        end
    end
    if ns.Tracker then ns.Tracker.SetSnapshot(live) end
    ns.Refresh()
    if ns.Routes and ns.Routes.Compare then
        local report = ns.Routes.Compare(ns.preview, live)
        if report then
            report.clientBuild, report.seenAt = ns.db.clientBuild, time()
            ns.db.lastRouteAudit = report
        end
    end
end

function ns.Toggle()
    if not ns.db then return end
    ns.UI.Toggle()
end

function ns.Cancel()
    if not ns.db then return end
    if not ns.db.queue then
        local change = ns.Party and ns.Party.GetChange()
        if change then ns.Party.RespondChange(change.token, "clear") end
        return
    end
    if ns.Party then ns.Party.ClearQueue(ns.db.queue) end
    ns.db.queue, ns.attempt = nil, nil
    if ns.Party then ns.Party.QueueChanged() end
    ns.Print("Queued flight cleared.")
    ns.Refresh()
end

function ns.Queue(destination)
    if not ns.preview or not ns.origin then return end
    return ns.QueueFrom(ns.origin, destination, ns.preview.mapID)
end

-- A party flight is bound to the sender's master, even if we are closer
-- to a different one. Never treat the sender's discovery as local proof.
function ns.QueueFrom(source, destination, mapID, party)
    if ns.attempt then ns.Print("Wait for the current departure to finish."); return end
    local allowed, problem = M.CanPlan(source, destination, party and party.pendingVerification)
    if not allowed then ns.Print(problem); return end
    local queue, reason = M.NewQueue(source, destination, mapID, time())
    if not queue then ns.Print(reason); return end
    if party then
        queue.partyFlight, queue.partyZone = true, party.partyZone
        queue.pendingVerification = party.pendingVerification
        queue.partySender, queue.partyAccepted = party.key, party.share
    elseif ns.Party and ns.db.queue and ns.db.queue.partyShare then
        return ns.Party.ProposeChange(queue)
    end
    return ns.CommitQueue(queue, party and party.note)
end

function ns.CommitQueue(queue, message)
    local previous = ns.db.queue
    ns.db.queue, ns.attempt = queue, nil
    if ns.Party then
        -- The sender's panel must not keep showing a flight we left.
        if previous and previous ~= queue then ns.Party.Released(previous) end
        ns.Party.QueueChanged()
    end
    ns.Print(message or ("Queued " .. queue.destinationName .. " from " .. queue.sourceName .. "."))
    if queue.pendingVerification then ns.Print("The flight master must confirm this destination before takeoff.") end
    ns.Refresh()
    return queue
end

-- Taking a flight consumes only our own queue. In particular, it must
-- never send the party-wide cancellation used by Clear queue.
local function departed(queue)
    if ns.db.queue ~= queue then return end
    ns.db.queue = nil
    if ns.Party then ns.Party.Departed() end
    ns.Print("Departing for " .. queue.destinationName .. ".")
    ns.UI.Hide()
    ns.Refresh()
end

function ns.ManualDepartureConfirmed(queue)
    if queue and not ns.attempt then departed(queue) end
end

local function finishAttempt(attempt, tries)
    if ns.attempt ~= attempt then return end
    if A.Context().onTaxi == true then
        ns.attempt = nil
        departed(attempt.queue)
    elseif tries < 15 then
        C_Timer.After(0.2, function() finishAttempt(attempt, tries + 1) end)
    else
        ns.attempt = nil
        if ns.Party then ns.Party.CheckMembership() end
        if ns.db.queue ~= attempt.queue then return end
        ns.Print("Departure was not confirmed. Your destination is still queued; select it on the flight map or speak to the flight master again.")
        ns.Refresh()
    end
end

-- Talking to any NPC opens gossip. Only explain a wait at a flight map.
local function readyToDepart(quiet)
    if not ns.db.queue or ns.attempt then return false end
    if ns.Party and (not ns.Party.CheckMembership() or ns.Party.GetChange()) then
        if ns.db.queue and not ns.Party.GetChange() and not quiet then
            ns.Print("Waiting for your group roster. Try again when the sender is visible in your group.")
        end
        return false
    end
    return true
end

function ns.Depart()
    if not ns.taxiOpen or not readyToDepart() then return end
    -- Slots, reachability and fare are read again immediately before taking off.
    local live, reason = A.GetLive()
    if not live then ns.Print(reason or "The flight map is not ready."); return end
    ns.live = live
    recordTaxiSnapshot(live)
    if not readyToDepart() then return end
    local node
    node, reason = M.ResolveQueue(ns.db.queue, live, A.Context())
    if not node then ns.Print(reason); return end
    local attempt = { queue = ns.db.queue }
    ns.attempt = attempt
    if ns.Tracker then
        ns.Tracker.BeforeTake(live, node.slot)
    end
    local ok
    ok, reason = A.Take(node)
    if not ok then
        ns.attempt = nil
        if ns.Tracker then ns.Tracker.CancelPending() end
        ns.Print(reason or "The client could not start that flight. Your destination is still queued.")
        return
    end
    finishAttempt(attempt, 0)
end

-- A party decision made while a flight map is open never launches on its
-- own. Offer the ready flight instead of leaving the player waiting.
function ns.ChangeResolved()
    if not ns.taxiOpen or not ns.db.queue or ns.attempt then return end
    local live = A.GetLive()
    if not live then return end
    ns.live = live
    recordTaxiSnapshot(live)
    if not readyToDepart() then return end
    local node, reason = M.ResolveQueue(ns.db.queue, live, A.Context())
    if not node then ns.Print(reason); return end
    ns.UI.Show()
    ns.Print("Your queued flight is ready. Click Depart now to take it.")
end

local function readTaxiMap(token, tries, skip, original)
    if token ~= session or not ns.taxiOpen then return end
    local live, reason = A.GetLive()
    if not live then
        if tries < 10 then
            C_Timer.After(0.1, function() readTaxiMap(token, tries + 1, skip, original) end)
        elseif ns.db.queue then
            ns.Print(reason or "Flight data is unavailable. Your destination is still queued.")
        end
        return
    end
    ns.live = live
    recordTaxiSnapshot(live)
    if ns.db.queue ~= original or not readyToDepart() then return end
    if skip then
        ns.Print("Automatic departure skipped while Shift is held. Your destination is still queued.")
        return
    end
    local node
    node, reason = M.ResolveQueue(ns.db.queue, live, A.Context())
    if not node then ns.Print(reason); return end
    if ns.db.autoDepart then
        ns.Depart()
    else
        ns.UI.Show()
        ns.Print("Your queued flight is ready. Click Depart now to take it.")
    end
end

local function onEvent(_, event, arg)
    if event == "ADDON_LOADED" then
        if arg ~= addonName then return end
        PreflightDB = type(PreflightDB) == "table" and PreflightDB or {}
        ns.db = PreflightDB
        ns.db.clientBuild = A.GetBuildKey and A.GetBuildKey() or nil
        M.InitializeKnowledge(ns.db)
        ns.db.version = 4
        if type(ns.db.autoDepart) ~= "boolean" then ns.db.autoDepart = true end
        if type(ns.db.showDestinationTooltips) ~= "boolean" then ns.db.showDestinationTooltips = true end
        local savedQueue = ns.db.queue
        ns.db.queue = nil
        -- A previous version could choose a druid-only departure for anyone.
        -- Only reject a saved trip when the client confirms the restriction.
        if type(savedQueue) == "table" and A.CanUseTaxiNode
            and (A.CanUseTaxiNode(savedQueue.sourceID) == false or A.CanUseTaxiNode(savedQueue.destinationID) == false) then
            savedQueue = nil
        end
        -- Preserve an accepted party request awaiting its first live check.
        local pending = type(savedQueue) == "table" and ns.Party and ns.Party.CanRestorePending(savedQueue)
        if type(savedQueue) == "table" and (ns.db.learned[savedQueue.destinationID] == true or pending) then
            ns.db.queue = M.NewQueue({ id = savedQueue.sourceID, name = savedQueue.sourceName },
                { id = savedQueue.destinationID, name = savedQueue.destinationName }, savedQueue.mapID, savedQueue.createdAt)
            if ns.db.queue and savedQueue.partyFlight == true then ns.db.queue.partyFlight = true end
            if ns.db.queue and pending then ns.db.queue.pendingVerification = true end
            if ns.db.queue and ns.Party then ns.Party.RestoreQueue(ns.db.queue, savedQueue) end
        end
        if ns.Tracker then ns.Tracker.Init(ns.db) end
        if ns.Party then ns.Party.Init() end
        ns.UI.Init()
        if ns.Options then ns.Options.Init() end
        if ns.Minimap then ns.Minimap.Init() end
        events:UnregisterEvent("ADDON_LOADED")
    elseif not ns.db then
        return
    elseif event == "TAXIMAP_OPENED" then
        session = session + 1
        ns.taxiOpen, ns.live = true, nil
        if ns.Tracker then ns.Tracker.SetSnapshot(nil) end
        if ns.Party then ns.Party.CloseInvite("busy") end
        local skip = IsShiftKeyDown()
        -- A choice made while the taxi map loads must not launch a new
        -- queue or the previous shared route through this delayed read.
        local token, original = session, ns.db.queue
        if ns.Party and ns.Party.GetChange() then original = nil end
        C_Timer.After(0.1, function() readTaxiMap(token, 0, skip, original) end)
    elseif event == "TAXIMAP_CLOSED" then
        session = session + 1
        ns.taxiOpen, ns.live = false, nil
        if ns.Tracker then ns.Tracker.CloseInteraction() end
        ns.Refresh()
    elseif event == "TAXI_NODE_STATUS_CHANGED" then
        if ns.taxiOpen then
            local live = A.GetLive()
            if live then
                ns.live = live
                recordTaxiSnapshot(live)
            end
        end
    elseif event == "GOSSIP_SHOW" then
        if ns.db.autoDepart and not IsShiftKeyDown() and A.OpenTaxiGossip and readyToDepart(true) then
            A.OpenTaxiGossip()
        end
    elseif event == "PLAYER_CONTROL_LOST" then
        if ns.attempt then finishAttempt(ns.attempt, 0) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        session = session + 1
        ns.taxiOpen, ns.live, ns.attempt = false, nil, nil
        if ns.Tracker then ns.Tracker.Reset() end
        ns.Refresh()
    end
end

for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "TAXI_NODE_STATUS_CHANGED", "GOSSIP_SHOW", "PLAYER_CONTROL_LOST" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", onEvent)

SLASH_PREFLIGHT1 = "/preflight"
SLASH_PREFLIGHT2 = "/pf"
SlashCmdList.PREFLIGHT = function(message)
    if not ns.db then return end
    local command = (message or ""):lower():match("^%s*(.-)%s*$")
    if command == "clear" then
        ns.Cancel()
    elseif command == "options" then
        if ns.Options then ns.Options.Open() end
    elseif command == "reset" then
        if ns.UI.ResetLayout then ns.UI.ResetLayout() else ns.UI.ResetPosition() end
    elseif command == "auto" then
        ns.db.autoDepart = not ns.db.autoDepart
        ns.Print("Automatic departure " .. (ns.db.autoDepart and "enabled." or "disabled. Click Depart now when ready."))
        ns.Refresh()
    elseif command == "status" then
        local queue = ns.db.queue
        ns.Print(queue and ("Queued " .. queue.destinationName .. " from " .. queue.sourceName .. ".") or "No flight queued.")
    elseif command == "debug" then
        ns.Refresh()
        local report = ns.db.lastDiagnostics
        local art = report.art or {}
        ns.Print("Version " .. ns.version .. "; map " .. tostring(report.mapID or "unavailable")
            .. "; known " .. report.known .. "/" .. report.total .. "; art " .. tostring(art.mode or "unavailable")
            .. "; tiles " .. tostring(art.textureCount or 0) .. "/" .. tostring(art.expectedTextures or 0) .. ".")
        ns.Print("Remote reports " .. tostring(report.remoteKnown or 0) .. " known; "
            .. tostring(report.unverified or 0) .. " points still need verification.")
        if report.departure then
            ns.Print("Departure: " .. tostring(report.departure.mode or "unavailable")
                .. (report.departure.reason and ("; " .. report.departure.reason) or ""))
        end
        if ns.Party then ns.Party.Debug() end
        local audit = ns.db.lastRouteAudit
        if type(audit) == "table" then
            ns.Print("Last native route check at #" .. tostring(audit.sourceID) .. ": "
                .. tostring(audit.matched or 0) .. " matched, " .. tostring(audit.different or 0)
                .. " differed, " .. tostring(audit.unavailable or 0) .. " without an estimate ("
                .. tostring(audit.compared or 0) .. " native routes).")
        else
            ns.Print("No native route comparison recorded yet.")
        end
        if report.needsFlightSync then ns.Print("Open any flight master's normal map once to synchronize known destinations.") end
        if art.reason or report.reason then ns.Print(art.reason or report.reason) end
    elseif command == "" then
        ns.Toggle()
    else
        ns.Print("/pf opens the map; /pf options opens addon settings; /pf clear cancels; /pf auto toggles automatic departure; /pf reset resets layout and launchers; /pf status shows the queue; /pf debug shows map diagnostics.")
    end
end
