local _, ns = ...
local Party = {}
ns.Party = Party

-- Versioned, party-only messages. Q carries the three stable flight IDs,
-- R acknowledges that request, and C withdraws an unanswered invitation.
-- X clears a shared queue, D reports a local clear, V confirms a live route.
local prefix, lifetime = "PreflightF1", 30
local frame, registered, invite, report, change, restoring
local recentDeparture, lastSent, lastReceived
local sessionTrust, seen = {}, {}
local sequence, nextShare = 0, 0
local modes = { ask = true, leader = true, all = true, off = true }
local replies = {
    pending = "Deciding", queued = "Accepted", unverified = "Queued (unverified)", already = "Already queued",
    declined = "Declined", unknown = "Unknown destination", zone = "Out of zone",
    busy = "Busy", unavailable = "Unavailable", disabled = "Requests off",
}

local function update()
    if ns.UI.UpdateParty then ns.UI.UpdateParty() end
end

local function syncOptions()
    if ns.Options then ns.Options.Sync() end
end

local function readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

function Party.IsGrouped()
    local home = LE_PARTY_CATEGORY_HOME or 1
    return IsInGroup and IsInRaid and IsInGroup(home) and not IsInRaid(home)
        and not IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2)
end

-- In Forever the second result is the surname. A shared first name never
-- establishes identity. Use only the roster's GUID for saved trust.
local function roster()
    local members = {}
    if not Party.IsGrouped() then return members end
    for i = 1, 4 do
        local unit = "party" .. i
        local key = readable(UnitGUID(unit))
        if type(key) == "string" and key ~= "" then
            local first, last = (UnitNameUnmodified or UnitName)(unit)
            first, last = readable(first), readable(last)
            if type(first) == "string" and first ~= "" then
                local name = first
                if type(last) == "string" and last ~= "" then name = name .. " " .. last end
                members[key] = { key = key, name = name, unit = unit }
            end
        end
    end
    return members
end

local function partySender(sender)
    local match
    -- Some chat clients append a realm. Keep the full character name even
    -- when normalizing the realm, since first names alone are ambiguous.
    local normalized = Ambiguate and readable(Ambiguate(sender, "none"))
    for _, member in pairs(roster()) do
        if sender == member.name or sender == member.name:gsub(" ", "-")
            or (normalized == member.name and member.name:find(" ", 1, true)) then
            if match then return nil end
            match = member
        end
    end
    return match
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
    if not registered or not Party.IsGrouped() then return false end
    local ok, result, detail = pcall(C_ChatInfo.SendAddonMessage, prefix, message, "PARTY")
    if not ok then return false end
    if detail ~= nil then result = detail end
    return result == 0 or result == true
end

local function reply(request, code)
    -- Older senders ignore the new status and understand only "queued".
    local notified
    if code == "unverified" then
        notified = send("R:" .. request.id .. ":unverified")
        code = "queued"
    end
    if not send("R:" .. request.id .. ":" .. code) and code == "queued" and not notified then
        ns.Print("Flight queued, but your party could not be notified.")
    end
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

function Party.ClearQueue(queue)
    if not Party.IsGrouped() then return end
    if queue.partyShare and not send("X:" .. queue.partyShare) then
        ns.Print("Could not send the cancellation. Party members may still have the flight queued.")
    end
    if queue.partyAccepted and roster()[queue.partySender] then
        send("D:" .. queue.partyAccepted)
    end
end

function Party.Verified(queue)
    if queue.partyAccepted and roster()[queue.partySender] then
        send("V:" .. queue.partyAccepted)
    end
end

function Party.QueueChanged()
    change = nil
    withdraw()
    Party.CloseInvite("busy")
    update()
end

function Party.Departed()
    change = nil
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
        else
            update()
        end
        return
    end
    if action == "cancel" or choice.previous ~= ns.db.queue or ns.attempt then
        change = nil
        update()
        return
    end
    if action == "update" then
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
    end
end

local function setStatus(row, code, label)
    row.code, row.status = code, label or replies[code]
end

local function awaiting(row)
    return row.code == "waiting" or row.code == "pending"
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
    local outgoing = { id = id, share = share, rows = rows, expires = GetTime() + lifetime,
        sourceName = queue.sourceName, destinationName = queue.destinationName }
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
        if row.key == member.key and awaiting(row) then
            setStatus(row, code)
            update()
            return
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
    if ns.db.partyMode == "off" then return nil, "disabled" end
    local zone = ns.ZoneConnections.GetNodeZone(request.sourceID)
    local preview = ns.API.GetPreview(ns.db)
    request.localZone = preview and preview.player and preview.player.zoneMapID
    request.departureZone = zone
    if not validZone(request.localZone) then return nil, "unavailable" end
    if preview.mapID ~= request.mapID then return nil, "zone" end
    local source, destination
    for _, node in ipairs(preview.nodes) do
        if node.id == request.sourceID then source = node end
        if node.id == request.destinationID then destination = node end
    end
    if not source or source.transition or source.special then return nil, "unavailable" end
    local departure = zone or source.zoneMapID
    request.departureZone = departure
    if not departure and not request.partyZone then return nil, "unavailable" end
    if not eligibleZone(request.localZone, departure, request.partyZone) then return nil, "zone" end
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
    if ns.taxiOpen or ns.attempt or context.inCombat ~= false or context.onTaxi ~= false
        or context.dead ~= false then return nil, "busy" end
    return source, destination, preview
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

local function accept(request, source, destination, action)
    local queue = ns.QueueFrom(source, destination, request.mapID, request)
    if not queue then
        reply(request, "unavailable")
        return
    end
    queue.partySender, queue.partyAccepted = request.key, shareKey(request.id)
    if action == "always" then
        ns.db.partyTrusted[request.key] = request.sender
        sessionTrust[request.key] = nil
    elseif action == "party" and not ns.db.partyTrusted[request.key] then
        sessionTrust[request.key] = request.sender
    end
    reply(request, queue.pendingVerification and "unverified" or "queued")
    syncOptions()
end

function Party.Respond(token, action)
    if not invite or invite.token ~= token then return end
    local request = invite
    if GetTime() >= request.expires or not roster()[request.key] then Party.CloseInvite(); return end
    if action == "decline" then Party.CloseInvite("declined"); return end
    if action ~= "accept" and action ~= "party" and action ~= "always" then return end
    local source, destination = resolve(request)
    if not source then Party.CloseInvite(destination); return end
    if request.previous ~= ns.db.queue then Party.CloseInvite("busy"); return end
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
    local source, destination, preview = resolve(request)
    if not source then reply(request, destination); return end
    if invite or change then reply(request, "busy"); return end
    local mode = ns.db.partyMode
    local auto = sessionTrust[member.key] or ns.db.partyTrusted[member.key] or mode == "all"
        or (mode == "leader" and readable(UnitIsGroupLeader(member.unit)) == true)
    if auto and not ns.db.queue then
        accept(request, source, destination)
        return
    end
    request.sourceName, request.destinationName = source.name, destination.name
    request.replace, request.previous = ns.db.queue ~= nil, ns.db.queue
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
            if action == "V" and row.code == "unverified" then
                setStatus(row, "queued")
            elseif action == "D" and (row.code == "queued" or row.code == "unverified" or row.code == "already") then
                setStatus(row, "cleared", "Cleared")
            else
                return
            end
            update()
            return
        end
    end
end

local function onMessage(tag, message, channel, sender)
    if readable(tag) ~= prefix or readable(channel) ~= "PARTY" or type(readable(message)) ~= "string"
        or #message > 96 or type(readable(sender)) ~= "string" then return end
    local member = partySender(sender)
    if not member then return end
    local action, share = message:match("^([XDV]):(%d+)$")
    if action and validShare(share) then
        if action == "X" then clearShared(member, share) else updateAccepted(member, share, action) end
        return
    end
    local kind, id, data = message:match("^([QRC]):(%d+%.%d+%.%d+)(.*)$")
    if not id then return end
    if kind == "R" then
        acknowledge(member, id, data:match("^:([a-z]+)$"))
    elseif kind == "C" and data == "" then
        if invite and invite.key == member.key and invite.id == id then Party.CloseInvite() end
    elseif kind == "Q" then
        local map, source, dest = data:match("^:([1-9]%d*):([1-9]%d*):([1-9]%d*)$")
        if map and #map <= 8 and #source <= 8 and #dest <= 8 then
            receive(member, id, tonumber(map), tonumber(source), tonumber(dest))
        end
    end
end

-- Check the home party by GUID. An instance roster or a partially loaded
-- roster is not proof that the organizer left. Pause departure in that case.
local function hasOrganizer(key)
    if not Party.IsGrouped() then return nil end
    local count = 0
    for i = 1, 4 do
        local guid = readable(UnitGUID("party" .. i))
        if guid == key then return true end
        if type(guid) == "string" and guid ~= "" then count = count + 1 end
    end
    local expected = GetNumSubgroupMembers and readable(GetNumSubgroupMembers(LE_PARTY_CATEGORY_HOME or 1))
    if count > 0 and (not expected or count >= expected) then return false end
end

function Party.CheckMembership(left)
    local queue = ns.db.queue
    if not queue or ns.attempt or not (queue.partyShare or queue.partySender) then return true end
    if not IsInGroup then return false end
    local home = readable(IsInGroup(LE_PARTY_CATEGORY_HOME or 1))
    -- During login the home party can briefly appear empty. Never launch
    -- a restored shared queue until we have checked the populated roster.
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
    local members = not left and roster() or {}
    Party.CheckMembership(left)
    for key in pairs(sessionTrust) do
        if not members[key] then sessionTrust[key] = nil end
    end
    if invite and not members[invite.key] then invite = nil end
    if left or not Party.IsGrouped() then
        report = nil
    elseif report then
        for _, row in ipairs(report.rows) do
            if not members[row.key] and (awaiting(row) or row.code == "queued" or row.code == "unverified") then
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
                if restoring then
                    C_Timer.After(0.5, function()
                        restoring = nil
                        Party.CheckMembership()
                    end)
                end
                Party.CheckMembership()
            end
            if invite then
                local source, reason = resolve(invite)
                if not source then Party.CloseInvite(reason) end
            end
        end
    end)
end
