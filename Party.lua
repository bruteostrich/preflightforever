local _, ns = ...
local Party = {}
ns.Party = Party

-- Versioned group messages. Q carries the three stable flight IDs,
-- R acknowledges that request, and C withdraws an unanswered invitation.
-- X clears a shared queue, D reports a local clear, V confirms a live route,
-- N reports a refused route, and A confirms one member's status message.
-- Invitations need a plain party. A raid keeps existing flights linked.
local prefix, lifetime, restoreGrace = "PreflightF1", 30, 10
local frame, registered, invite, report, change, restoring, restoreTimer
local recentDeparture, lastSent, lastReceived
local sessionTrust, seen = {}, {}
local sequence, nextShare = 0, 0
local modes = { ask = true, leader = true, all = true, off = true }
local replies = {
    pending = "Deciding", queued = "Accepted", unverified = "Accepted (checking route)", already = "Already queued",
    declined = "Declined", unknown = "Unknown destination", zone = "Out of zone",
    busy = "Busy", unavailable = "Unavailable", disabled = "Requests off",
}

-- Only the display times out. The actual party queue remains linked.
local closeDelay, routeWait = 10, 120

local function awaiting(row)
    return row.code == "waiting" or row.code == "pending"
end

local function update()
    local current = report
    if current and not current.dismissed and not current.closing then
        local settled = true
        for _, row in ipairs(current.rows) do
            if awaiting(row) or (row.code == "unverified" and not row.checkElapsed) then
                settled = false
                break
            end
        end
        if settled then
            local token = {}
            current.closing = token
            C_Timer.After(closeDelay, function()
                if report ~= current or current.dismissed or current.closing ~= token then return end
                current.dismissed, current.autoClosed = true, true
                update()
            end)
        end
    end
    if ns.UI.UpdateParty then ns.UI.UpdateParty() end
end

local function syncOptions()
    if ns.Options then ns.Options.Sync() end
end

local function secret(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, restricted = pcall(issecretvalue, value)
    return not ok or restricted
end

local function readable(value)
    if secret(value) then return nil end
    return value
end

local function groupKind()
    if not IsInGroup or not IsInRaid then return end
    local home = LE_PARTY_CATEGORY_HOME or 1
    if not IsInGroup(home) or IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) then return end
    return IsInRaid(home) and "RAID" or "PARTY"
end

-- Sharing and invitations work only in a plain home party.
function Party.IsGrouped()
    return groupKind() == "PARTY"
end

-- A party converted to a raid still links the flights shared before it.
function Party.InGroup()
    return groupKind() ~= nil
end

local function groupUnits()
    local kind, units = groupKind(), {}
    if kind == "PARTY" then
        for i = 1, 4 do units[i] = "party" .. i end
    elseif kind == "RAID" then
        local count = GetNumGroupMembers and readable(GetNumGroupMembers(LE_PARTY_CATEGORY_HOME or 1))
        count = type(count) == "number" and math.min(count, 40) or 40
        for i = 1, count do units[i] = "raid" .. i end
    end
    return units, kind
end

-- Forever returns the surname separately. A first name alone can't
-- identify a sender when multiple members share it.
local function fullName(unit)
    local ok, first, last = pcall(UnitNameUnmodified or UnitName, unit)
    if not ok or secret(first) or secret(last) then return end
    if type(first) ~= "string" or first == "" then return end
    if type(last) == "string" and last ~= "" then return first .. " " .. last end
    if first:find(" ", 1, true) then return first end
end

-- A restricted name doesn't mean the member has left. Keep membership
-- and trust keyed by GUID. A temporary label is only for display.
local function roster()
    local members = {}
    local own = readable(UnitGUID("player"))
    if type(own) ~= "string" or own == "" then return members end
    local units, kind = groupUnits()
    for i, unit in ipairs(units) do
        local key = readable(UnitGUID(unit))
        if type(key) == "string" and key ~= "" and key ~= own then
            local name = fullName(unit)
            members[key] = { key = key, unit = unit, fullName = name,
                name = name or (kind == "RAID" and "Raid member " or "Party member ") .. i }
        end
    end
    return members
end

local function partySender(sender, senderGUID)
    -- 1.60.2 adds a server-supplied GUID. Never fall back to a matching
    -- name if that GUID is restricted, outside our group, or our own.
    if secret(senderGUID) or (senderGUID ~= nil and type(senderGUID) ~= "string") then return end
    local members = roster()
    local identified = members[senderGUID]
    if senderGUID ~= nil and not identified then return end
    sender = readable(sender)
    if sender == nil or sender == "" then return identified end
    if type(sender) ~= "string" then return end

    -- Earlier clients require a unique full-name match. On newer clients
    -- check for conflicting visible names before accepting the GUID.
    local normalized = Ambiguate and readable(Ambiguate(sender, "none"))
    local function matches(name)
        return name and (sender == name or sender == name:gsub(" ", "-") or normalized == name)
    end
    if identified and identified.fullName then
        if matches(identified.fullName) then return identified end
        return
    end
    -- Our own messages are echoed to us. A namesake must not inherit
    -- that identity on a client that supplies only the sender's name.
    if matches(fullName("player")) then return end
    local match
    for _, member in pairs(members) do
        if matches(member.fullName) then
            if identified or match then return end
            match = member
        end
    end
    return identified or match
end

function Party.GetTrusted()
    local list = {}
    for key, name in pairs(ns.db.partyTrusted) do
        list[#list + 1] = { key = key, name = name, permanent = true }
    end
    for key, name in pairs(sessionTrust) do
        list[#list + 1] = { key = key, name = name, permanent = false }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Party.Revoke(key)
    sessionTrust[key], ns.db.partyTrusted[key] = nil, nil
    syncOptions()
end

local function send(message)
    local channel = registered and groupKind()
    if not channel then return false end
    local ok, result, detail = pcall(C_ChatInfo.SendAddonMessage, prefix, message, channel)
    if not ok then return false end
    if detail ~= nil then result = detail end
    return result == 0 or result == true
end

-- WoW accepting a send does not guarantee the organizer received it.
-- Retry only the latest status for each flight, never the action that
-- produced it. A live result may need delivery after takeoff or rejection
-- has consumed the queue. Older organizers ignore receipts, so bound retries.
local notices = {}
local function notify(queue, message, expires)
    local notice = { message = message, organizer = queue.partySender }
    notices[queue] = notice
    local sent = false
    local function attempt(index)
        if notices[queue] ~= notice then return end
        if expires and GetTime() >= expires then notices[queue] = nil; return end
        if roster()[notice.organizer] then sent = send(message) or sent end
        local delay = 2 ^ index
        if index < 3 and (not expires or GetTime() + delay < expires) then
            C_Timer.After(delay, function() attempt(index + 1) end)
        else
            notices[queue] = nil
            if not sent then ns.Print("Could not send your flight status to the party.") end
        end
    end
    attempt(0)
end

-- All recipients hear the same group channel and may send identical
-- replies. Only a receipt naming us from the original organizer counts.
local function receipt(member, target, message)
    if target ~= readable(UnitGUID("player")) then return end
    for queue, notice in pairs(notices) do
        if notice.organizer == member.key and notice.message == message then
            notices[queue] = nil
        end
    end
end

local function reply(request, code, queue)
    local message = "R:" .. request.id .. ":" .. code
    if not queue then send(message); return end
    notify(queue, message, request.expires)
    -- Older senders ignore the new status and understand only "queued".
    if code == "unverified" then send("R:" .. request.id .. ":queued") end
end

function Party.GetInvite()
    return invite
end

function Party.GetChange()
    return change
end

function Party.GetReport()
    if report and not report.dismissed then return report end
end

function Party.DismissReport()
    if report then report.dismissed = true end
    update()
end

function Party.CloseInvite(code)
    if not invite then return end
    local request = invite
    invite = nil
    if code then reply(request, code) end
    update()
end

function Party.SetMode(mode)
    if not modes[mode] then return end
    ns.db.partyMode = mode
    if mode == "off" then Party.CloseInvite("disabled") end
    syncOptions()
end

local function withdraw()
    if not report then return end
    if GetTime() < report.expires then send("C:" .. report.id) end
    report = nil
end

-- The middle part of a request ID identifies one queued flight. Keep it
-- stable across repeated invitations, separate from the 30-second report.
local function shareKey(id)
    return id:match("^%d+%.(%d+)%.%d+$")
end

local function validShare(value)
    if type(value) == "string" and #value <= 32 then return value:match("^%d+$") end
end

local function validZone(zone)
    return type(zone) == "number" and zone > 0 and zone < 100000000 and zone == math.floor(zone)
end

function Party.RestoreQueue(queue, saved)
    queue.partyShare = validShare(saved.partyShare)
    if queue.pendingVerification and saved.keptPending == true then queue.keptPending = true end
    if queue.partyFlight and validZone(saved.partyZone) then queue.partyZone = saved.partyZone end
    if queue.partyFlight and type(saved.partySender) == "string" and validShare(saved.partyAccepted) then
        queue.partySender, queue.partyAccepted = saved.partySender, saved.partyAccepted
    end
end

function Party.CanRestorePending(saved)
    -- Other masters can report this point as either known or unreachable.
    -- Neither answers whether the queued departure offers this flight.
    if saved.pendingVerification ~= true then return false end
    if saved.keptPending == true and not saved.partyFlight then return true end
    return saved.partyFlight == true
        and type(saved.partySender) == "string" and saved.partySender ~= ""
        and validShare(saved.partyAccepted) ~= nil
end

-- N tells 0.7.5 senders the master refused the flight. Older senders
-- ignore it and show the D that follows as an ordinary clear.
function Party.ClearQueue(queue, rejected)
    notices[queue] = nil
    if not Party.InGroup() then return end
    if queue.partyShare and not send("X:" .. queue.partyShare) then
        ns.Print("Could not send the cancellation. Party members may still have the flight queued.")
    end
    if queue.partyAccepted then
        if rejected then notify(queue, "N:" .. queue.partyAccepted) end
        if roster()[queue.partySender] then send("D:" .. queue.partyAccepted) end
    end
end

-- Replacing an accepted flight opts out of it, just like clearing it.
-- Only Clear queue withdraws a flight we shared ourselves.
function Party.Released(queue)
    notices[queue] = nil
    if queue.partyAccepted and Party.InGroup() and roster()[queue.partySender] then
        send("D:" .. queue.partyAccepted)
    end
end

-- Without a report (after a reload) anyone may still hold the flight.
-- Silence can hide a late acceptance, so only final answers rule a member out.
local maybeJoined = { waiting = true, pending = true, timeout = true, queued = true, unverified = true, already = true }
local function hasJoiners(queue)
    if not queue or not queue.partyShare then return false end
    if not report or report.share ~= queue.partyShare then return true end
    for _, row in ipairs(report.rows) do
        if maybeJoined[row.code] then return true end
    end
    return false
end

function Party.Verified(queue)
    if queue.partyAccepted then notify(queue, "V:" .. queue.partyAccepted) end
end

function Party.QueueChanged()
    change = nil
    withdraw()
    Party.CloseInvite("busy")
    update()
end

-- After takeoff the sender can no longer change or clear the flight.
-- Late replies still update the hidden report.
function Party.Departed()
    change = nil
    if report then report.dismissed = true end
    update()
end

-- A repeat selection by the organizer is still the same shared queue.
-- A different route stays a proposal until the organizer chooses its scope.
function Party.ProposeChange(proposed)
    local current = ns.db.queue
    if current.mapID == proposed.mapID and current.sourceID == proposed.sourceID
        and current.destinationID == proposed.destinationID then
        change = nil
        update()
        return current
    end
    -- Nobody can hold the old flight, so there is no one to update.
    if not hasJoiners(current) then return ns.CommitQueue(proposed) end
    Party.CloseInvite("busy")
    change = { kind = "replace", token = {}, previous = current, proposed = proposed,
        oldSourceName = current.sourceName, oldDestinationName = current.destinationName,
        sourceName = proposed.sourceName, destinationName = proposed.destinationName }
    update()
end

function Party.RespondChange(token, action)
    local choice = change
    if not choice or choice.token ~= token then return end
    if choice.kind == "left" then
        if action ~= "keep" and action ~= "clear" then return end
        change = nil
        if action == "keep" and GetTime() < choice.expires and not ns.db.queue and not ns.attempt then
            local queue = choice.previous
            queue.partyAccepted, queue.partySender, queue.partyShare = nil, nil, nil
            queue.partyFlight, queue.partyZone = nil, nil
            queue.keptPending = queue.pendingVerification
            ns.CommitQueue(queue)
            if ns.ChangeResolved then ns.ChangeResolved() end
        else
            update()
        end
        return
    end
    if choice.previous ~= ns.db.queue or ns.attempt then
        change = nil
        update()
        return
    end
    if action == "cancel" then
        change = nil
        update()
    elseif action == "update" then
        if not Party.IsGrouped() then
            ns.Print("Queue Party works only in a party, not a raid. Choose Just me or Cancel.")
            return
        end
        -- Never lose the cancellation link on a failed send. X also
        -- withdraws outstanding invitations for the old share.
        if not next(roster()) or not send("X:" .. choice.previous.partyShare) then
            ns.Print("Could not update the party. Your original shared flight is still queued.")
            return
        end
        report = nil
        ns.CommitQueue(choice.proposed)
        nextShare = 0
        Party.Share(true)
    elseif action == "personal" then
        ns.CommitQueue(choice.proposed)
    else
        return
    end
    -- Auto-depart waited for this choice. Offer the flight, never launch it.
    if ns.ChangeResolved then ns.ChangeResolved() end
end

local function setStatus(row, code, label)
    label = label or replies[code]
    if row.code == code and row.status == label then return end
    row.code, row.status = code, label
    -- Give each changed answer its full display time. Duplicate replies
    -- and unrelated UI refreshes leave the existing timer alone.
    report.closing = nil
end

-- A long walk and a lost verification message look alike to the sender.
-- Stop holding the panel open, without claiming the route was verified.
local function watchRoute(row)
    local current = report
    C_Timer.After(routeWait, function()
        if report ~= current or current.dismissed or row.code ~= "unverified" then return end
        row.checkElapsed = true
        setStatus(row, "unverified", "Accepted (no update)")
        update()
    end)
end

-- Remember only a real nearest result, never a party pin or a saved queue.
-- The open planner refreshes every two seconds. Allow a single missed read.
function Party.NoteNearest(preview, source)
    recentDeparture = source and { map = preview.mapID, zone = preview.player.zoneMapID,
        source = source.id, at = GetTime() } or nil
end

-- Compare the zone and nearest master from one position sample. Two
-- separate map queries can disagree while the client updates its map.
local function closestSenderZone(queue)
    local preview = ns.API.GetPreview(ns.db)
    local zone = preview and preview.player and preview.player.zoneMapID
    if preview and preview.mapID ~= queue.mapID then return nil, "different continent" end
    if validZone(zone) then
        if zone == ns.ZoneConnections.GetNodeZone(queue.sourceID) then return nil, "in departure zone" end
        local nearest = ns.ZoneConnections.FindNearest(preview)
        if nearest then
            if nearest.id == queue.sourceID then return zone, "closest" end
            return nil, "closest is #" .. nearest.id
        end
    else
        zone = ns.API.GetPlayerZone()
    end
    local recent = recentDeparture
    if recent and GetTime() - recent.at <= 3 and validZone(zone) and recent.zone == zone
        and recent.map == queue.mapID and recent.source == queue.sourceID then
        return zone, "recent closest"
    end
    return nil, "position unavailable"
end

-- Older clients require three numeric ID fields and exactly three route
-- fields. A leading zero on the sequence flags an eight-digit zone prefix.
-- The stable middle field still identifies the queue for cancellation.
local function requestZone(id)
    local zone = tonumber(id:match("%.0(%d%d%d%d%d%d%d%d)%d+$"))
    if validZone(zone) then return zone end
end

local function zoneName(zone)
    if validZone(zone) and ns.API.MapName then return ns.API.MapName(zone) end
end

-- Name both eligible zones, or neither: a partial list would mislead.
local function joinZones(departure, extra)
    local first = zoneName(departure)
    if not first or not extra or extra == departure then return first end
    local second = zoneName(extra)
    return second and (first .. " or " .. second)
end

function Party.Share(replacing)
    local queue = ns.db.queue
    if not queue or queue.pendingVerification or not Party.IsGrouped() or ns.attempt or change then return end
    if GetTime() < nextShare then
        ns.Print("Wait a moment before sharing another flight.")
        return
    end
    local rows = {}
    for key, member in pairs(roster()) do
        rows[#rows + 1] = { key = key, name = member.name, code = "waiting", status = "Waiting" }
    end
    if #rows == 0 then ns.Print("Your party roster is unavailable."); return end
    table.sort(rows, function(a, b) return a.name < b.name end)
    sequence = sequence + 1
    local now = GetServerTime()
    local share = queue.partyShare or string.format("%d%06d%d", now, math.random(100000, 999999), sequence)
    local zone, reason = closestSenderZone(queue)
    local suffix = zone and string.format("0%08d%d", zone, sequence) or tostring(sequence)
    local id = string.format("%d.%s.%s", now, share, suffix)
    local departure = ns.ZoneConnections.GetNodeZone(queue.sourceID)
    local outgoing = { id = id, share = share, rows = rows, expires = GetTime() + lifetime,
        sourceName = queue.sourceName, destinationName = queue.destinationName,
        zones = joinZones(departure, zone) }
    withdraw()
    report = outgoing
    nextShare = GetTime() + 2
    if not send(table.concat({ "Q", id, queue.mapID, queue.sourceID, queue.destinationID }, ":")) then
        report = nil
        ns.Print(replacing and "Sent the cancellation, but the new invitation failed. Click Queue Party to try again."
            or "Could not send the party flight request. Check your party and try again.")
        update()
        return
    end
    queue.partyShare = share
    lastSent = "Shared #" .. queue.sourceID .. " to #" .. queue.destinationID
        .. ", extra zone " .. (zone or "none") .. " (" .. reason .. ")."
    -- Members beside us would otherwise show Out of zone with no reason.
    if not zone and reason ~= "in departure zone" then
        ns.Print("Only party members in " .. (zoneName(departure) or ("the same zone as " .. queue.sourceName))
            .. " can join" .. (reason:find("^closest is") and (", because " .. queue.sourceName
            .. " isn't your closest flight master.") or "."))
    end
    update()
    C_Timer.After(lifetime, function()
        if report ~= outgoing then return end
        for _, row in ipairs(outgoing.rows) do
            if awaiting(row) then setStatus(row, "timeout", "No response") end
        end
        update()
    end)
end

local function acknowledge(member, id, code)
    if not report or report.id ~= id or GetTime() >= report.expires or not replies[code] then return end
    for _, row in ipairs(report.rows) do
        if row.key == member.key then
            -- The fallback for older clients may arrive ahead of the real
            -- answer. A live route verdict always wins over either reply.
            if awaiting(row) or (code == "unverified" and row.code == "queued" and not row.verified) then
                setStatus(row, code)
                if code == "unverified" then watchRoute(row) end
                update()
            end
            return row.code == code and (code == "queued" or code == "unverified")
        end
    end
end

local function eligibleZone(current, departure, sender)
    return validZone(current) and (current == departure or current == sender)
end

function Party.Debug()
    if lastSent then ns.Print(lastSent) end
    if lastReceived then
        local r = lastReceived
        ns.Print("Received #" .. r.sourceID .. " to #" .. r.destinationID .. ", local zone "
            .. (r.localZone or "unknown") .. ", departure zone " .. (r.departureZone or "unknown")
            .. ", extra zone " .. (r.partyZone or "none") .. ", " .. r.result .. ".")
    end
end

-- Keep the pin, route lines, and travel times on the accepted departure
-- in either eligible zone, even when a second master is physically closer.
function Party.GetDeparture(preview)
    local queue = ns.db.queue
    if not queue or not queue.partyFlight or queue.mapID ~= preview.mapID then return end
    for _, node in ipairs(preview.nodes) do
        if node.id == queue.sourceID then
            local departure = ns.ZoneConnections.GetNodeZone(node.id) or node.zoneMapID
            if eligibleZone(preview.player and preview.player.zoneMapID, departure, queue.partyZone) then return node end
            return
        end
    end
end

-- Use the recipient's current map and local discovery evidence. A nearby
-- connected zone or a different, closer master cannot substitute for this one.
local function checkRoute(request)
    request.problem = nil
    if ns.db.partyMode == "off" then return nil, "disabled" end
    local zone = ns.ZoneConnections.GetNodeZone(request.sourceID)
    local preview = ns.API.GetPreview(ns.db)
    request.localZone = preview and preview.player and preview.player.zoneMapID
    request.departureZone = zone
    if not validZone(request.localZone) then return nil, "unavailable" end
    if preview.mapID ~= request.mapID then
        request.problem = "you're on a different continent"
        return nil, "zone"
    end
    local source, destination
    for _, node in ipairs(preview.nodes) do
        if node.id == request.sourceID then source = node end
        if node.id == request.destinationID then destination = node end
    end
    request.destinationName = request.destinationName or (destination and destination.name)
    if not source or source.transition or source.special then return nil, "unavailable" end
    local departure = zone or source.zoneMapID
    request.departureZone = departure
    if not departure and not request.partyZone then return nil, "unavailable" end
    if not eligibleZone(request.localZone, departure, request.partyZone) then
        local places = joinZones(departure, request.partyZone)
        request.problem = places and ("you're not in " .. places)
        return nil, "zone"
    end
    if not destination or destination.special then return nil, "unknown" end
    -- Before the first visit on this map, the remote list can report every
    -- point as discovered. Defer that one decision to the actual taxi map.
    local map = ns.db.maps[request.mapID]
    local hasRecords = type(map) == "table" and type(map.origins) == "table" and next(map.origins) ~= nil
    request.pendingVerification = not hasRecords and destination.unverified == true
        and destination.remoteKnown ~= false and ns.db.observed[destination.id] == nil or nil
    if not ns.Model.CanPlan(source, destination, request.pendingVerification) then
        return nil, "unknown"
    end
    local queue = ns.db.queue
    if queue and queue.mapID == request.mapID and queue.sourceID == source.id
        and queue.destinationID == destination.id then return nil, "already" end
    local context = ns.API.Context()
    request.problem = (ns.taxiOpen and "you're at a flight master's map")
        or (ns.attempt and "you're taking a flight") or (context.inCombat ~= false and "you're in combat")
        or (context.onTaxi ~= false and "you're flying") or (context.dead ~= false and "you're dead") or nil
    if request.problem then return nil, "busy" end
    return source, destination, preview
end

-- Every refusal reaches the sender. Tell the recipient as well, so a
-- vanished dialog or a "Busy" on the sender's panel has a visible reason.
local problems = {
    zone = "you're not in the departure zone or the sender's zone",
    unknown = "your character doesn't know that destination yet",
    unavailable = "your location or that flight master isn't available right now",
    busy = "you're busy",
    already = "you already have that flight queued",
}

local function explain(request, code)
    return request.problem or problems[code] or "that flight isn't available"
end

local function couldNotJoin(request, detail)
    ns.Print("Couldn't join " .. request.sender .. "'s flight: " .. detail .. ".")
end

local function missed(request, code)
    if code == "disabled" or code == "already" then return end
    ns.Print(request.sender .. " shared a flight"
        .. (request.destinationName and (" to " .. request.destinationName) or "")
        .. ", but you can't join: " .. explain(request, code) .. ".")
end

local function resolve(request)
    local source, destination, preview = checkRoute(request)
    lastReceived = { sourceID = request.sourceID, destinationID = request.destinationID,
        localZone = request.localZone, departureZone = request.departureZone, partyZone = request.partyZone,
        result = source and (request.pendingVerification and "verify on arrival" or "eligible") or replies[destination] }
    return source, destination, preview
end

local function estimate(request, preview)
    local route = ns.Model.GetRoute(ns.db, request.mapID, request.sourceID, request.destinationID)
    local seconds = route and route.duration
    if not seconds and ns.Timings then
        seconds = ns.Timings.Lookup(preview.faction, request.mapID, request.sourceID, request.destinationID, route)
    end
    if seconds then
        local speed = ns.API.GetFlightSpeedFactor and ns.API.GetFlightSpeedFactor() or 1
        return math.ceil(seconds / speed)
    end
end

-- Name the sender in chat. An automatic flight was never confirmed on
-- screen, and Auto-depart will take it at that master.
local function accept(request, source, destination, action, automatic)
    request.share = shareKey(request.id)
    local route = source.name .. " > " .. destination.name
    request.note = automatic and (request.sender .. " queued a flight for you: " .. route
        .. " (" .. automatic .. "). Clear queue to opt out.")
        or ("Joined " .. request.sender .. "'s flight: " .. route .. ".")
    local queue = ns.QueueFrom(source, destination, request.mapID, request)
    if not queue then
        reply(request, "unavailable")
        return
    end
    if action == "always" then
        ns.db.partyTrusted[request.key] = request.sender
        sessionTrust[request.key] = nil
    elseif action == "party" and not ns.db.partyTrusted[request.key] then
        sessionTrust[request.key] = request.sender
    end
    reply(request, queue.pendingVerification and "unverified" or "queued", queue)
    syncOptions()
end

function Party.Respond(token, action)
    if not invite or invite.token ~= token then return end
    local request = invite
    local joining = action == "accept" or action == "party" or action == "always"
    local gone = GetTime() >= request.expires and "the request expired"
        or not roster()[request.key] and "they're no longer in your group" or nil
    if gone then
        Party.CloseInvite()
        if joining then couldNotJoin(request, gone) end
        return
    end
    if action == "decline" then Party.CloseInvite("declined"); return end
    if not joining then return end
    local source, destination = resolve(request)
    if not source then
        Party.CloseInvite(destination)
        couldNotJoin(request, explain(request, destination))
        return
    end
    if request.previous ~= ns.db.queue then
        Party.CloseInvite("busy")
        couldNotJoin(request, "your queued flight changed while you were deciding")
        return
    end
    invite = nil
    accept(request, source, destination, action)
end

local function receive(member, id, mapID, sourceID, destinationID)
    local sent = tonumber(id:match("^(%d+)%."))
    local age = GetServerTime() - sent
    if age < -2 or age >= lifetime or sourceID == destinationID then return end
    local token = member.key .. ":" .. id
    if seen[token] or seen[member.key .. ":" .. shareKey(id)] then return end
    seen[token] = true
    C_Timer.After(lifetime + 3, function() seen[token] = nil end)
    local request = { key = member.key, sender = member.name, id = id, token = token,
        mapID = mapID, sourceID = sourceID, destinationID = destinationID, partyZone = requestZone(id),
        expires = GetTime() + lifetime - math.max(age, 0) }
    -- Re-sharing the same linked flight is a status check. A different
    -- master's discovery record cannot answer for this departure.
    local queue = ns.db.queue
    if queue and queue.pendingVerification and queue.partySender == member.key
        and queue.partyAccepted == shareKey(id) and queue.mapID == mapID
        and queue.sourceID == sourceID and queue.destinationID == destinationID then
        reply(request, "unverified", queue)
        return
    end
    local source, destination, preview = resolve(request)
    if not source then
        reply(request, destination)
        missed(request, destination)
        return
    end
    if invite or change then
        request.problem = "you were deciding on another flight"
        reply(request, "busy")
        missed(request, "busy")
        return
    end
    local mode = ns.db.partyMode
    local auto = (sessionTrust[member.key] or ns.db.partyTrusted[member.key]) and "you trust them"
        or mode == "all" and "you auto-accept from your party"
        or (mode == "leader" and readable(UnitIsGroupLeader(member.unit)) == true)
            and "you auto-accept from the party leader" or nil
    if auto and not ns.db.queue then
        accept(request, source, destination, nil, auto)
        return
    end
    request.sourceName, request.destinationName = source.name, destination.name
    request.replace, request.previous = ns.db.queue ~= nil, ns.db.queue
    -- Accepting drops our own share, and its joiners keep that flight.
    request.replacesShare = hasJoiners(ns.db.queue)
    request.seconds = estimate(request, preview)
    invite = request
    reply(request, "pending")
    update()
    C_Timer.After(math.max(0, request.expires - GetTime()), function()
        if invite == request then Party.CloseInvite() end
    end)
end

local function clearShared(member, share)
    -- A delayed invitation must not bring a canceled flight back.
    local token = member.key .. ":" .. share
    if seen[token] then return end
    seen[token] = true
    C_Timer.After(lifetime + 3, function() seen[token] = nil end)
    if invite and invite.key == member.key and shareKey(invite.id) == share then Party.CloseInvite() end
    local queue = ns.db.queue
    if not queue or queue.partySender ~= member.key or queue.partyAccepted ~= share or ns.attempt then return end
    -- Do not forward a remote cancellation or dismiss a different sender's
    -- invitation. Its replacement warning no longer applies.
    notices[queue] = nil
    ns.db.queue = nil
    change = nil
    withdraw()
    if invite and invite.previous == queue then invite.previous, invite.replace = nil, false end
    ns.Print(member.name .. " cleared the party flight to " .. queue.destinationName .. ".")
    ns.Refresh()
end

local function updateAccepted(member, share, action)
    if not report or report.share ~= share then return end
    for _, row in ipairs(report.rows) do
        if row.key == member.key then
            -- Live results can overtake an acceptance in transit. A
            -- rejection can also arrive after its legacy clear fallback.
            local holding = awaiting(row) or row.code == "timeout" or row.code == "queued"
                or row.code == "unverified" or row.code == "already"
            if action == "V" and holding then
                row.verified = true
                setStatus(row, "queued")
            elseif action == "N" and (holding or row.code == "cleared") then
                setStatus(row, "rejected", "Not offered")
            elseif action == "D" and holding then
                setStatus(row, "cleared", "Cleared")
            else
                return action == "N" and row.code == "rejected"
            end
            if row.checkElapsed and (action == "V" or action == "N") then
                row.checkElapsed = nil
                if report.autoClosed then
                    local result = action == "V" and "confirmed" or "not offered"
                    ns.Print(member.name .. "'s flight to " .. report.destinationName .. " was " .. result .. ".")
                end
            end
            update()
            return action == "V" or action == "N"
        end
    end
end

local function onMessage(tag, message, channel, sender, ...)
    channel = readable(channel)
    if readable(tag) ~= prefix or (channel ~= "PARTY" and channel ~= "RAID") or type(readable(message)) ~= "string"
        or #message > 96 then return end
    local member = partySender(sender, select(6, ...)) -- CHAT_MSG_ADDON argument 10
    if not member then return end
    local target, original = message:match("^A:([^:]+):(.+)$")
    if target then receipt(member, target, original); return end
    local action, share = message:match("^([XDVN]):(%d+)$")
    if action and validShare(share) then
        if action == "X" then
            clearShared(member, share)
        elseif updateAccepted(member, share, action) then
            send("A:" .. member.key .. ":" .. message)
        end
        return
    end
    local kind, id, data = message:match("^([QRC]):(%d+%.%d+%.%d+)(.*)$")
    if not id then return end
    if kind == "R" then
        if acknowledge(member, id, data:match("^:([a-z]+)$")) then
            send("A:" .. member.key .. ":" .. message)
        end
    elseif kind == "C" and data == "" then
        if invite and invite.key == member.key and invite.id == id then Party.CloseInvite() end
    elseif kind == "Q" and channel == "PARTY" and Party.IsGrouped() then
        -- Auto-accept from "anyone in my party" must never cover a raid.
        local map, source, dest = data:match("^:([1-9]%d*):([1-9]%d*):([1-9]%d*)$")
        if map and #map <= 8 and #source <= 8 and #dest <= 8 then
            receive(member, id, tonumber(map), tonumber(source), tonumber(dest))
        end
    end
end

-- Check the home party or raid by GUID. An instance roster or a partially
-- loaded roster is not proof that the organizer left. Pause departure then.
local function hasOrganizer(key)
    local units, kind = groupUnits()
    if not kind then return nil end
    local own, count = readable(UnitGUID("player")), 0
    for _, unit in ipairs(units) do
        local guid = readable(UnitGUID(unit))
        if guid == key then return true end
        if type(guid) == "string" and guid ~= "" and guid ~= own then count = count + 1 end
    end
    local home, expected = LE_PARTY_CATEGORY_HOME or 1, nil
    if kind == "PARTY" then
        expected = GetNumSubgroupMembers and readable(GetNumSubgroupMembers(home))
    else
        local total = GetNumGroupMembers and readable(GetNumGroupMembers(home))
        expected = type(total) == "number" and total - 1 or nil
    end
    if count > 0 and (type(expected) ~= "number" or count >= expected) then return false end
end

function Party.CheckMembership(left)
    local queue = ns.db.queue
    if not queue or ns.attempt or not (queue.partyShare or queue.partySender) then return true end
    if not IsInGroup then return false end
    local home = readable(IsInGroup(LE_PARTY_CATEGORY_HOME or 1))
    -- During login the home party can appear empty for several seconds.
    -- Never launch a restored shared queue until the populated roster is
    -- checked, and only give up on it after the full grace period.
    if home then restoring = nil end
    if not left and not home and (home == nil or restoring == queue) then return false end
    local gone = left or not home
    if gone and queue.partyShare then
        queue.partyShare, report, change = nil, nil, nil
        update()
    end
    if not queue.partySender then return true end
    if not gone then
        local present = hasOrganizer(queue.partySender)
        if present ~= false then return present end
    end

    -- Disarm first. Only an explicit choice can turn this into a personal
    -- flight. No invitation, reload or late click may bring it back.
    notices[queue] = nil
    ns.db.queue = nil
    Party.QueueChanged()
    local choice = { kind = "left", token = {}, previous = queue, expires = GetTime() + lifetime,
        sourceName = queue.sourceName, destinationName = queue.destinationName }
    change = choice
    ns.Refresh()
    C_Timer.After(lifetime, function()
        if change == choice then change = nil; update() end
    end)
    return false
end

local function rosterChanged(left)
    if left then notices = {} end
    local members = not left and roster() or {}
    Party.CheckMembership(left)
    for key in pairs(sessionTrust) do
        if not members[key] then sessionTrust[key] = nil end
    end
    -- Replace temporary labels as soon as the client exposes names again.
    for key, member in pairs(members) do
        if member.fullName then
            if sessionTrust[key] then sessionTrust[key] = member.fullName end
            if ns.db.partyTrusted[key] then ns.db.partyTrusted[key] = member.fullName end
        end
    end
    if invite then
        local member = members[invite.key]
        if member then invite.sender = member.name else invite = nil end
    end
    if left or not Party.InGroup() then
        report = nil
    elseif report then
        for _, row in ipairs(report.rows) do
            local member = members[row.key]
            if member then
                row.name = member.name
            elseif awaiting(row) or row.code == "queued" or row.code == "unverified" then
                setStatus(row, "left", "Left party")
            end
        end
    end
    syncOptions()
    update()
end

function Party.Init()
    if frame then return end
    local db = ns.db
    if db.queue and (db.queue.partySender or db.queue.partyShare) then restoring = db.queue end
    if not modes[db.partyMode] then db.partyMode = "ask" end
    if type(db.partyTrusted) ~= "table" then db.partyTrusted = {} end
    for key, name in pairs(db.partyTrusted) do
        if type(key) ~= "string" or type(name) ~= "string" or name == "" then db.partyTrusted[key] = nil end
    end
    frame = CreateFrame("Frame")
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        local ok, result = pcall(C_ChatInfo.RegisterAddonMessagePrefix, prefix)
        registered = ok and (result == true or result == 0 or result == 1)
    end
    if registered then frame:RegisterEvent("CHAT_MSG_ADDON") end
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:RegisterEvent("GROUP_LEFT")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            onMessage(...)
        elseif event == "GROUP_LEFT" then
            local category = ...
            if not category or category == (LE_PARTY_CATEGORY_HOME or 1) then rosterChanged(true) end
        elseif event == "GROUP_ROSTER_UPDATE" then
            rosterChanged(false)
        else
            if event == "PLAYER_ENTERING_WORLD" then
                if restoring and not restoreTimer then
                    restoreTimer = true
                    C_Timer.After(restoreGrace, function()
                        restoring = nil
                        Party.CheckMembership()
                    end)
                end
                Party.CheckMembership()
            end
            if invite then
                local request = invite
                local source, reason = resolve(request)
                if not source then
                    Party.CloseInvite(reason)
                    couldNotJoin(request, explain(request, reason))
                end
            end
        end
    end)
end
