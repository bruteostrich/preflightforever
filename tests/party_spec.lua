-- Isolated addon instances. Only the mock server chooses the sender,
-- delivers messages and advances time, including while one client is silent.
local passed = 0
local unpack = table.unpack or unpack
local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, run)
    local ok, err = pcall(run)
    if not ok then error(name .. ": " .. tostring(err), 0) end
    passed = passed + 1
    print("ok - " .. name)
end

local function noop() end
local secret = setmetatable({}, { __tostring = function() error("read a secret name") end })
local function client(server, surname, guid, saved)
    local c = { surname = surname, guid = guid, frames = {}, takes = 0, ns = {}, context = {
        inCombat = false, onTaxi = false, dead = false, money = 5000,
    } }
    local function point(id, name, zone, x)
        return { id = id, name = name, zoneMapID = zone, learned = true, faction = 2,
            instanceID = 0, worldX = x, worldY = 0 }
    end
    c.source = point(6, "Ironforge", 1455, 1)
    c.destination = point(14, "Southshore", 1424, 500)
    c.other = point(99, "Other master", 1455, 50)
    c.preview = { mapID = 1415, faction = 2, nodes = { c.source, c.destination, c.other },
        player = { mapID = 1455, zoneMapID = 1455, instanceID = 0, worldX = 0, worldY = 0 } }
    c.ns.API = {
        GetPlayerZone = function() return c.preview.player.zoneMapID end,
        GetPreview = function() return c.preview end,
        Context = function() return c.context end,
        GetLive = function() return { mapID = 1415, sourceID = 6, nodes = {
            { id = 6, name = "Ironforge", state = "CURRENT", slot = 1 },
            { id = 14, name = "Southshore", state = "REACHABLE", slot = 2, cost = 100 },
        } } end,
        Take = function() c.takes = c.takes + 1; return true end,
    }
    c.ns.UI = { Init = noop, Render = noop, UpdateParty = noop, Show = noop, Hide = noop }
    local function unit(id)
        if id == "player" then return c end
        if id == "party1" then return c.peer end
        return c[id]
    end
    local function name(id)
        if id == "party1" then
            if c.hidePeerName == "blocked" then error("name lookup unavailable") end
            if c.hidePeerName == "missing" then return nil end
            if c.hidePeerName == "secret" then return secret, secret end
            if c.hidePeerName == "surname" then return "Robin", secret end
        end
        if unit(id) then return "Robin", unit(id).surname end
    end
    local function timestamp() return 1800000000 + math.floor(server.now) end
    local env = setmetatable({
        PreflightDB = saved, SlashCmdList = {}, LE_PARTY_CATEGORY_HOME = 1,
        time = timestamp, GetServerTime = timestamp, GetTime = function() return server.now end,
        IsInGroup = function(category) return category ~= 2 and c.peer ~= nil end,
        IsInRaid = function() return server.raid == true end,
        GetNumSubgroupMembers = function()
            local count = 0
            for i = 1, 4 do if unit("party" .. i) then count = count + 1 end end
            return count
        end,
        issecretvalue = function(value) return value == secret end,
        UnitNameUnmodified = name, UnitName = name,
        Ambiguate = function(sender) return (sender:gsub("%-Realm$", "")) end,
        GetUnitName = function(id)
            local first, last = name(id)
            if last == secret then return secret end
            if first then return first .. " " .. last end
        end,
        UnitGUID = function(id) return unit(id) and unit(id).guid end,
        UnitExists = function(id) return unit(id) ~= nil end,
        UnitIsGroupLeader = function(id) return unit(id) == server.leader end,
        IsShiftKeyDown = function() return c.shift == true end,
        C_Timer = { After = function(delay, fn)
            table.insert(server.timers, { at = server.now + delay, run = fn, owner = c })
        end },
        C_ChatInfo = {
            RegisterAddonMessagePrefix = function(prefix) c.prefix = prefix; return 0 end,
            SendAddonMessage = function(prefix, body, channel)
                equal(prefix, c.prefix)
                -- Shared flights stay linked after the party becomes a raid.
                equal(channel, server.raid and "RAID" or "PARTY")
                if c.sent then c.sent[#c.sent + 1] = body end
                if c.sendError and (not c.failPrefix or body:sub(1, 2) == c.failPrefix) then return c.sendError end
                -- WoW reports success even when a packet is lost in transit.
                if c.dropSends or (c.dropMessage and c.dropMessage(body)) then return 0 end
                local packet = { prefix, body, channel, "Robin " .. c.surname, "", 0, 0, "", 0 }
                if server.withGUID then
                    -- CHAT_MSG_ADDON appends senderGUID in slot 10 on the new client.
                    packet[10] = c.guid
                    if c.hideSender then packet[4] = secret end
                end
                table.insert(server.packets, packet)
                return 0
            end,
        },
        CreateFrame = function()
            local frame = { registered = {} }
            function frame:RegisterEvent(event) self.registered[event] = true end
            function frame:UnregisterEvent(event) self.registered[event] = nil end
            function frame:SetScript(event, fn) self[event] = fn end
            table.insert(c.frames, frame)
            return frame
        end,
    }, { __index = _G })
    env._G = env
    function c:debug()
        local messages = {}
        env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) messages[#messages + 1] = text end }
        env.SlashCmdList.PREFLIGHT("debug")
        return table.concat(messages, "\n")
    end
    function c:listen()
        local messages = {}
        env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) messages[#messages + 1] = text end }
        return messages
    end
    function c:event(event, ...)
        for _, f in ipairs(self.frames) do
            if f.registered[event] then f:OnEvent(event, ...) end
        end
    end
    function c:respond(action)
        local offer = assert(self.ns.Party.GetInvite(), "missing invitation")
        self.ns.Party.Respond(offer.token, action)
        server:deliver()
    end
    function c:start(setupAPI)
        local files = { "Model.lua", "ZoneConnections.lua", "Party.lua", "Main.lua" }
        if setupAPI then
            setupAPI(self, env, server.leader == self)
            table.insert(files, 2, "API.lua")
        end
        for _, file in ipairs(files) do
            local chunk = assert(loadfile(file, "t", env))
            if setfenv then setfenv(chunk, env) end
            chunk("PreflightForever", self.ns)
        end
        self:event("ADDON_LOADED", "PreflightForever")
        self:event("PLAYER_LOGIN")
        self:event("PLAYER_ENTERING_WORLD")
    end
    return c
end

local function party(setupAPI)
    local server = { now = 100, timers = {}, packets = {}, extra = {} }
    local a = client(server, "Green", "Player-4400-00A00101")
    local b = client(server, "Blue", "Player-4400-00A00102")
    a.peer, b.peer, server.leader = b, a, a
    a:start(setupAPI)
    b:start(setupAPI)
    function server:deliver()
        local delivered = 0
        while #self.packets > 0 do
            delivered = delivered + 1
            -- A full party can send compatibility replies and receipts in one batch.
            assert(delivered <= 32, "message loop")
            local packet = table.remove(self.packets, 1)
            for _, who in ipairs({ a, b }) do who:event("CHAT_MSG_ADDON", unpack(packet)) end
            for _, who in ipairs(self.extra) do who:event("CHAT_MSG_ADDON", unpack(packet)) end
        end
    end
    function server:share()
        a.ns.Queue(a.destination)
        equal(#self.packets, 0)
        a.ns.Party.Share()
        local sent = assert(self.packets[1], "missing shared flight")
        self:deliver()
        return sent
    end
    function server:status()
        return assert(a.ns.Party.GetReport(), "missing sender report").rows[1].code
    end
    function server:advance(seconds)
        local untilTime = self.now + seconds
        while true do
            table.sort(self.timers, function(x, y) return x.at < y.at end)
            if not self.timers[1] or self.timers[1].at > untilTime then break end
            local timer = table.remove(self.timers, 1)
            self.now = timer.at
            if timer.owner == a or timer.owner == b or timer.owner.active then timer.run() end
        end
        self.now = untilTime
        self:deliver()
    end
    function server:reloadRecipient(setup)
        b = client(self, b.surname, b.guid, b.ns.db)
        a.peer, b.peer = b, a
        if setup then setup(b) end
        b:start(setupAPI)
        return b
    end
    function server:reloadSender(setup)
        local previous = a
        a = client(self, previous.surname, previous.guid, previous.ns.db)
        if self.leader == previous then self.leader = a end
        a.peer, b.peer = b, a
        if setup then setup(a) end
        a:start(setupAPI)
        return a
    end
    return server, a, b
end

-- Exercise the actual map and discovery adapter on both clients. Remote
-- positives are unreliable on Forever. A visit to Booty Bay confirms
-- Stormwind for this character and leaves Darkshire undiscovered.
local function stranglethornAPI(who, env, sender)
    local function vector(x, y) return { x = x, y = y } end
    local function node(id, name, y, slot, state)
        return { nodeID = id, name = name, faction = 2, position = vector(0.5, y),
            isUndiscovered = false, slotIndex = slot, state = state }
    end
    local points = {
        node(19, "Booty Bay, Stranglethorn", 0.9, 1, 0),
        node(12, "Darkshire, Duskwood", 0.5, 2, 2),
        node(2, "Stormwind, Elwynn", 0.3, 3, 1),
    }
    who.taxiNodes = points
    env.CreateVector2D = vector
    env.UnitFactionGroup = function() return "Alliance" end
    env.InCombatLockdown, env.UnitIsDeadOrGhost = noop, noop
    env.UnitOnTaxi = function() return who.context.onTaxi end
    env.GetMoney = function() return who.context.money end
    env.TaxiNodeCost = function() return 300 end
    env.TakeTaxiNode = function(slot)
        who.takes, who.lastSlot = who.takes + 1, slot
        who.context.onTaxi = true
    end
    env.GetTaxiMapID = function() return 1463 end
    env.C_Map = {
        GetBestMapForUnit = function() return who.zone or 1434 end,
        GetMapInfo = function(id)
            if id == 1415 then return { mapID = id, mapType = 2, name = "Eastern Kingdoms" } end
            return { mapID = id, mapType = 3, parentMapID = 1415 }
        end,
        GetPlayerMapPosition = function() return vector(0.5, sender and 0.55 or 0.89) end,
        GetWorldPosFromMapPos = function(_, position) return 0, position end,
        GetMapPosFromWorldPos = function(_, position, map) return map, position end,
    }
    env.C_TaxiMap = {
        GetTaxiNodesForMap = function(map) if map == 1415 then return points end end,
        GetAllTaxiNodes = function(map) if map == 1463 then return points end end,
    }
end

local function visitBootyBay(server, who)
    who:event("TAXIMAP_OPENED")
    server:advance(0.2)
    who:event("TAXIMAP_CLOSED")
    equal(who.ns.db.observed[2], who.taxiNodes[3].state == 1)
    equal(who.ns.db.observed[12], false)
end

local function stranglethornParty()
    local s, a, b = party(stranglethornAPI)
    a.ns.db.observed[2] = true
    a.ns.Refresh()
    equal(a.ns.preview.player.zoneMapID, 1434)
    equal(b.ns.preview.player.zoneMapID, 1434)
    equal(a.ns.origin.id, 12)
    equal(a.ns.origin.zoneMapID, 1431)
    equal(b.ns.origin.id, 19)
    a.destination = a.ns.preview.nodes[1]
    equal(a.destination.id, 2)
    return s, a, b
end

test("a new Stranglethorn recipient can queue an unverified flight from Darkshire without learning it", function()
    local s, a, b = stranglethornParty()
    equal(next(b.ns.db.maps), nil)
    equal(b.ns.preview.nodes[1].id, 2)
    equal(b.ns.preview.nodes[1].unverified, true)
    equal(b.ns.Queue(b.ns.preview.nodes[1]), nil)
    s:share()
    equal(s:status(), "pending")
    equal(b.ns.Party.GetInvite().sourceName, "Darkshire, Duskwood")
    equal(b.ns.db.queue, nil)
    b:respond("accept")
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted (checking route)")
    equal(b.ns.db.queue.sourceID, 12)
    equal(b.ns.db.queue.destinationID, 2)
    equal(b.ns.db.queue.pendingVerification, true)
    assert(a:debug():find("extra zone 1434", 1, true))
    assert(b:debug():find("local zone 1434, departure zone 1431, extra zone 1434", 1, true))
    equal(b.ns.origin.id, 12)
    equal(b.ns.preview.nodes[1].unverified, true)
    equal(b.ns.db.learned[2], nil)
    equal(b.ns.db.observed[2], nil)
    equal(b.ns.Queue(b.ns.preview.nodes[1]), nil)
    equal(b.ns.db.queue.pendingVerification, true)
end)

local function openDarkshire(server, who, state)
    who.zone = 1431
    who.taxiNodes[1].state, who.taxiNodes[2].state, who.taxiNodes[3].state = 1, 0, state
    who:event("ZONE_CHANGED_NEW_AREA")
    who:event("TAXIMAP_OPENED")
    server:advance(0.2)
end

test("acceptance recovers from send failures and silent losses without reapplying the player's choice", function()
    for _, create in ipairs({ party, stranglethornParty }) do
        for _, failure in ipairs({ "sendError", "dropSends" }) do
            local s, a, b = create()
            s:share()
            b[failure] = 3
            b:respond("always")
            local queue = assert(b.ns.db.queue)
            equal(s:status(), "pending")
            equal(#b.ns.Party.GetTrusted(), 1)
            b.ns.Party.Revoke(a.guid)
            b[failure] = nil
            s:advance(2)
            equal(s:status(), create == party and "queued" or "unverified")
            b.sent = {}
            s:advance(6)
            equal(#b.sent, 0)
            equal(b.ns.db.queue, queue)
            equal(#b.ns.Party.GetTrusted(), 0)
            equal(b.ns.Party.GetInvite(), nil)
            equal(b.takes, 0)
        end
    end
end)

test("the legacy queued fallback cannot suppress a retry of the lost unverified status", function()
    local s, a, b = stranglethornParty()
    s:share()
    b.dropMessage = function(body) return body:match(":unverified$") end
    b:respond("accept")
    equal(s:status(), "queued")
    b.dropMessage = nil
    s:advance(2)
    equal(s:status(), "unverified")
    s:advance(12)
    assert(a.ns.Party.GetReport())
    openDarkshire(s, b, 2)
    equal(s:status(), "rejected")
    equal(b.takes, 0)
end)

test("a live route result delivered before the acceptance takes precedence over the delayed reply", function()
    for _, state in ipairs({ 1, 2 }) do
        local s, _, b = stranglethornParty()
        s:share()
        b.ns.Party.Respond(b.ns.Party.GetInvite().token, "accept")
        local delayed = s.packets
        assert(#delayed > 0)
        s.packets = {}
        equal(s:status(), "pending")
        openDarkshire(s, b, state)
        local final = state == 1 and "queued" or "rejected"
        equal(s:status(), final)
        s.packets = delayed
        s:deliver()
        s:advance(6)
        equal(s:status(), final)
        equal(b.ns.db.queue, nil)
        equal(b.takes, state == 1 and 1 or 0)
    end
end)

test("a lost acknowledgement can be sent again without duplicating the accepted queue", function()
    local s, a, b = party()
    s:share()
    a.dropSends = true
    b:respond("accept")
    local queue = assert(b.ns.db.queue)
    equal(s:status(), "queued")
    a.dropSends, b.sent = false, {}
    s:advance(2)
    assert(#b.sent > 0, "recipient should retry the unacknowledged reply")
    b.sent = {}
    s:advance(6)
    equal(#b.sent, 0)
    equal(s:status(), "queued")
    equal(b.ns.db.queue, queue)
    equal(b.takes, 0)
end)

test("clearing or replacing a queue stops retries for its lost acceptance", function()
    for _, action in ipairs({ "clear", "replace", "sender clear" }) do
        local s, a, b = party()
        s:share()
        b.dropSends, b.sent = true, {}
        b:respond("accept")
        local original = assert(b.sent[1])
        b.dropSends = false
        local replacement
        if action == "clear" then b.ns.Cancel()
        elseif action == "replace" then replacement = assert(b.ns.Queue(b.other))
        else a.ns.Cancel() end
        s:deliver()
        b.sent = {}
        s:advance(8)
        for _, message in ipairs(b.sent) do assert(message ~= original, "obsolete acceptance sent") end
        equal(b.ns.db.queue, replacement)
        if action ~= "sender clear" then assert(s:status() ~= "queued") end
        equal(b.takes, 0)
    end
end)

test("the flight master's result can be retried after takeoff or rejection consumes the queue", function()
    for _, state in ipairs({ 1, 2 }) do
        for _, failure in ipairs({ "sendError", "dropSends" }) do
            local s, _, b = stranglethornParty()
            s:share()
            b:respond("accept")
            s:advance(45) -- Route verification can outlive the invitation.
            b[failure] = 3
            openDarkshire(s, b, state)
            equal(s:status(), "unverified")
            equal(b.ns.db.queue, nil)
            b[failure] = nil
            s:advance(2)
            equal(s:status(), state == 1 and "queued" or "rejected")
            b.sent = {}
            s:advance(6)
            equal(#b.sent, 0)
            equal(b.takes, state == 1 and 1 or 0)
            equal(b.ns.db.queue, nil)
        end
    end
end)

test("an unverified party flight departs only from Darkshire after a live offer", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    visitBootyBay(s, b)
    equal(b.takes, 0)
    equal(b.ns.db.queue.pendingVerification, true)
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted (checking route)")
    openDarkshire(s, b, 1)
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted")
    equal(b.takes, 1)
    equal(b.lastSlot, 3)
    equal(b.ns.db.observed[2], true)
    equal(b.ns.db.queue, nil)
end)

test("an explicit rejection at Darkshire clears the unverified queue without takeoff", function()
    local s, a, b = stranglethornParty()
    b.ns.Party.SetMode("all")
    s:share()
    openDarkshire(s, b, 2)
    equal(b.takes, 0)
    equal(b.ns.db.queue, nil)
    equal(b.ns.db.observed[2], false)
    equal(a.ns.Party.GetReport().rows[1].status, "Not offered")
end)

test("verification at Darkshire still respects fare, Shift and manual departure", function()
    for _, mode in ipairs({ "fare", "manual", "shift" }) do
        local s, _, b = stranglethornParty()
        s:share()
        b:respond("accept")
        if mode == "fare" then b.context.money = 100 end
        if mode == "manual" then b.ns.db.autoDepart = false end
        if mode == "shift" then b.shift = true end
        openDarkshire(s, b, 1)
        equal(b.takes, 0)
        equal(b.ns.db.queue.pendingVerification, nil)
        equal(b.ns.db.observed[2], true)
        b.context.money = 500
        b.ns.Depart()
        equal(b.takes, 1)
        equal(b.lastSlot, 3)
    end
end)

test("a pending party flight survives reload without granting discovery or permission to re-share", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    for pass = 1, 2 do
        if pass == 2 then b = s:reloadRecipient() end
        equal(b.ns.db.queue.pendingVerification, true)
        equal(b.ns.db.queue.sourceID, 12)
        equal(b.ns.db.queue.destinationID, 2)
        equal(b.ns.origin.id, 12)
        equal(b.ns.db.observed[2], nil)
        equal(b.ns.db.learned[2], nil)
        equal(b.ns.preview.nodes[1].unverified, true)
        b.ns.Party.Share()
        equal(#s.packets, 0)
        equal(b.ns.Party.GetReport(), nil)
    end
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("after reload only Darkshire can verify the pending flight despite another master's answer", function()
    for _, elsewhere in ipairs({ 1, 2 }) do
        local s, _, b = stranglethornParty()
        s:share()
        b:respond("accept")
        local share = b.ns.db.queue.partyAccepted
        b.taxiNodes[3].state = elsewhere
        visitBootyBay(s, b)
        b = s:reloadRecipient()
        equal(b.ns.db.observed[2], elsewhere == 1)
        equal(b.ns.db.queue.pendingVerification, true)
        equal(b.ns.db.queue.sourceID, 12)
        equal(b.ns.db.queue.partyAccepted, share)
        b.ns.Party.Share()
        equal(#s.packets, 0)
        equal(b.takes, 0)
        equal(s:status(), "unverified")
        -- Darkshire's answer contradicts Booty Bay's in both cases.
        openDarkshire(s, b, elsewhere == 1 and 2 or 1)
        equal(b.ns.db.queue, nil)
        equal(b.takes, elsewhere == 1 and 0 or 1)
        equal(s:status(), elsewhere == 1 and "rejected" or "queued")
    end
end)

test("keeping the unverified flight after leaving still requires verification across reload", function()
    local s, _, b = stranglethornParty()
    s:share()
    b:respond("accept")
    b.peer = nil
    b:event("GROUP_LEFT", 1)
    equal(b.ns.db.queue, nil)
    b.ns.Party.RespondChange(b.ns.Party.GetChange().token, "keep")
    b = s:reloadRecipient(function(who) who.peer = nil end)
    equal(b.ns.Party.GetChange(), nil)
    equal(b.ns.db.queue.partySender, nil)
    equal(b.ns.db.queue.partyAccepted, nil)
    equal(b.ns.db.queue.pendingVerification, true)
    equal(b.ns.db.learned[2], nil)
    visitBootyBay(s, b)
    equal(b.takes, 0)
    equal(b.ns.db.queue.pendingVerification, true)
    openDarkshire(s, b, 1)
    equal(b.takes, 1)
    equal(b.ns.db.queue, nil)
end)

test("auto-accept queues an unverified route for the exact master without starting a flight", function()
    local s, a, b = stranglethornParty()
    b.ns.Party.SetMode("leader")
    s:share()
    equal(b.ns.Party.GetInvite(), nil)
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted (checking route)")
    equal(b.ns.db.queue.pendingVerification, true)
    equal(b.ns.db.queue.sourceID, 12)
    equal(b.ns.db.learned[2], nil)
    equal(b.takes, 0)
    b.ns.Cancel()
    s:deliver()
    equal(a.ns.Party.GetReport().rows[1].status, "Cleared")
end)

test("a native or remote undiscovered destination cannot be queued as merely unverified", function()
    for _, source in ipairs({ "native", "remote" }) do
        local s, _, b = stranglethornParty()
        b.ns.Party.SetMode("all")
        if source == "native" then
            b.taxiNodes[3].state = 2
            visitBootyBay(s, b)
            equal(b.ns.db.observed[2], false)
        else
            b.taxiNodes[3].isUndiscovered = true
            b.ns.Refresh()
            equal(b.ns.preview.nodes[1].remoteKnown, false)
        end
        equal(b.ns.preview.nodes[1].unverified, false)
        s:share()
        equal(s:status(), "unknown")
        equal(b.ns.Party.GetInvite(), nil)
        equal(b.ns.db.queue, nil)
    end
end)

test("an existing flight map record prevents accepting an unverified destination missing from that record", function()
    local s, _, b = stranglethornParty()
    -- The remote node exists, but Booty Bay's taxi map has no slot for it.
    b.taxiNodes[3].slotIndex = nil
    b:event("TAXIMAP_OPENED")
    s:advance(0.2)
    b:event("TAXIMAP_CLOSED")
    assert(b.ns.db.maps[1415].origins[19])
    equal(b.ns.preview.nodes[1].unverified, true)
    s:share()
    equal(s:status(), "unknown")
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
end)

test("a verified destination can be shared from undiscovered Darkshire even when Booty Bay is closer", function()
    local s, _, b = stranglethornParty()
    visitBootyBay(s, b)
    s:share()
    equal(b.ns.Party.GetInvite().sourceName, "Darkshire, Duskwood")
    b:respond("accept")
    equal(s:status(), "queued")
    equal(b.ns.db.queue.sourceID, 12)
    equal(b.ns.db.queue.destinationID, 2)
    assert(not b.ns.db.queue.pendingVerification)
    equal(b.ns.origin.id, 12)
    equal(b.ns.origin.learned, false)
    equal(b.ns.departureInfo.mode, "party-flight")
end)

test("fresh Stranglethorn previews take priority over missing or stale separate zone reads", function()
    for _, who in ipairs({ "sender", "recipient" }) do
        for _, read in ipairs({ noop, function() return 1455 end }) do
            local s, a, b = stranglethornParty()
            visitBootyBay(s, b)
            b.ns.Party.SetMode("all")
            local character = who == "sender" and a or b
            character.ns.API.GetPlayerZone = read
            s:share()
            equal(s:status(), "queued")
            equal(b.ns.db.queue.sourceID, 12)
        end
    end
end)

test("a momentary preview failure still shares the freshly selected nearest departure in the same zone", function()
    local s, a, b = stranglethornParty()
    visitBootyBay(s, b)
    a.ns.Queue(a.destination)
    a.ns.API.GetPreview = noop
    a.ns.Party.Share()
    s:deliver()
    equal(s:status(), "pending")
    b:respond("accept")
    equal(b.ns.db.queue.sourceID, 12)
end)

test("lost position cannot extend eligibility after a zone change or the last nearest result expires", function()
    for _, reason in ipairs({ "moved", "expired", "missing" }) do
        local s, a, b = stranglethornParty()
        visitBootyBay(s, b)
        a.ns.Queue(a.destination)
        a.ns.API.GetPreview = noop
        if reason == "moved" then a.ns.API.GetPlayerZone = function() return 1455 end
        elseif reason == "missing" then a.ns.API.GetPlayerZone = noop
        else s:advance(5) end
        a.ns.Party.Share()
        s:deliver()
        equal(s:status(), "zone")
        equal(b.ns.Party.GetInvite(), nil)
        equal(b.ns.db.queue, nil)
    end
end)

local function fullParty()
    local s, a, b = party()
    local c = client(s, "Red", "Player-4400-00A00103")
    local d = client(s, "White", "Player-4400-00A00104")
    local silent = { surname = "Grey", guid = "Player-4400-00A00105" }
    a.party2, a.party3, a.party4 = c, d, silent
    b.party2, b.party3, b.party4 = c, d, silent
    c.peer, c.party2, c.party3, c.party4 = a, b, d, silent
    d.peer, d.party2, d.party3, d.party4 = a, b, c, silent
    s.extra = { c, d }
    for _, who in ipairs(s.extra) do who.active = true; who:start() end
    return s, a, b, c, d
end

-- Both masters are in zones bordering Dun Morogh. The sender is closest to Ironforge, while
-- the recipient is farther east and would normally depart from Thelsamar.
local function dunMorogh(who, x)
    local player = who.preview.player
    player.zoneMapID, player.mapID, player.worldX = 1426, 1426, x
    who.other.id, who.other.name, who.other.zoneMapID = 8, "Thelsamar", 1432
end

local function borderParty()
    local s, a, b = party()
    dunMorogh(a, 0)
    dunMorogh(b, 51)
    a.ns.Refresh()
    b.ns.Refresh()
    equal(a.ns.origin.id, 6)
    equal(b.ns.origin.id, 8)
    return s, a, b
end

-- Thorium Point to Lakeshire has two possible connections. The recipient
-- can know the shortcut through Morgan's Vigil even when the sender doesn't.
local function timedParty()
    local s, a, b = party()
    for _, file in ipairs({ "Timings.lua", "RoutesData.lua", "Routes.lua" }) do
        assert(loadfile(file))("PreflightForever", b.ns)
    end
    for _, player in ipairs({ a, b }) do
        player.source.id, player.source.name, player.source.zoneMapID = 74, "Thorium Point", 1427
        player.destination.id, player.destination.name, player.destination.zoneMapID = 5, "Lakeshire", 1433
        player.preview.player.zoneMapID = 1427
        player.preview.nodes = { player.source, player.destination,
            { id = 6, name = "Ironforge" }, { id = 2, name = "Stormwind" },
            { id = 71, name = "Morgan's Vigil" } }
        for index, node in ipairs(player.preview.nodes) do
            node.x, node.y, node.instanceID = index / 10, 0.5, 0
            node.learned = node.id ~= 71 or player == b
        end
        player.ns.Refresh()
        equal(player.ns.origin.id, 74)
    end
    return s, b
end

local function timedVisit(b, shortcut, seconds)
    local nodes = b.preview.nodes
    local points = shortcut and { nodes[1], nodes[5], nodes[2] }
        or { nodes[1], nodes[3], nodes[4], nodes[2] }
    local key = shortcut and "74:71:5" or "74:6:2:5"
    local live = { mapID = 1415, sourceID = 74, nodes = {} }
    for i, point in ipairs(points) do
        live.nodes[i] = { id = point.id, name = point.name, state = i == 1 and "CURRENT" or "REACHABLE" }
    end
    live.nodes[#points].route = { key = key, points = points }
    assert(b.ns.Model.RecordSnapshot(b.ns.db, live, 100))
    assert(b.ns.Model.RecordDuration(b.ns.db, 1415, 74, 5, key, seconds, 1))
end

test("party time uses the recipient's known connections before the first native route", function()
    local s, b = timedParty()
    equal(b.ns.Model.GetRoute(b.ns.db, 1415, 74, 5), nil)
    s:share()
    equal(b.ns.Party.GetInvite().seconds, 160) -- 96s to Morgan's Vigil, then 64s to Lakeshire.
end)

test("a newly discovered shortcut replaces a stale measured party time", function()
    local s, b = timedParty()
    timedVisit(b, false, 415)
    b.ns.db.learned[71] = true
    assert(b.ns.Model.GetRoute(b.ns.db, 1415, 74, 5).stale)
    s:share()
    local route, seconds = b.ns.Timings.Preview(b.ns.db, b.preview, 74, 5)
    equal(route.key, "74:71:5")
    equal(seconds, 160)
    equal(b.ns.Party.GetInvite().seconds, seconds)
end)

test("party time uses a matching personal measurement and applies the recipient's speed once", function()
    local s, b = timedParty()
    timedVisit(b, true, 157.5)
    b.ns.API.GetFlightSpeedFactor = function() return 1.2 end
    s:share()
    equal(b.ns.Party.GetInvite().seconds, 132)
end)

test("a sender in Dun Morogh can share nearby Ironforge with a member closer to Thelsamar", function()
    local s, a, b = borderParty()
    b.ns.db.observed[14] = true
    s:share()
    equal(s:status(), "pending")
    equal(b.ns.Party.GetInvite().sourceName, "Ironforge")
    b:respond("accept")
    equal(s:status(), "queued")
    equal(b.ns.db.queue.sourceID, 6)
    equal(b.ns.db.queue.destinationID, 14)
    equal(b.ns.origin.id, 6)
    equal(b.ns.departureInfo.mode, "party-flight")
    b = s:reloadRecipient(function(who) dunMorogh(who, 51) end)
    equal(b.ns.origin.id, 6)
    equal(b.ns.departureInfo.mode, "party-flight")
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(b.ns.origin.id, 8)
end)

test("clients on 0.7.0 can still read the original route fields of a border invitation", function()
    local s = borderParty()
    local packet = s:share()
    equal(packet[1], "PreflightF1")
    assert(#packet[2] <= 96)
    local map, origin, destination = packet[2]:match("^Q:%d+%.%d+%.%d+:(%d+):(%d+):(%d+)$")
    equal(map, "1415")
    equal(origin, "6")
    equal(destination, "14")
end)

test("auto-accept across a border includes the sender's zone and the master's zone only", function()
    local s, a, b, c, d = fullParty()
    dunMorogh(a, 0)
    dunMorogh(b, 51)
    a.ns.Refresh()
    b.ns.Refresh()
    -- Red remains in Ironforge. White is in Loch Modan, which also borders Dun Morogh.
    d.preview.player.mapID, d.preview.player.zoneMapID = 1432, 1432
    for _, who in ipairs({ b, c, d }) do who.ns.Party.SetMode("all") end
    s:share()
    for _, who in ipairs({ b, c }) do
        equal(who.ns.Party.GetInvite(), nil)
        equal(who.ns.db.queue.sourceID, 6)
        equal(who.ns.origin.id, 6)
        equal(who.ns.departureInfo.mode, "party-flight")
    end
    equal(d.ns.Party.GetInvite(), nil)
    equal(d.ns.db.queue, nil)
    local statuses = {}
    for _, row in ipairs(a.ns.Party.GetReport().rows) do statuses[row.key] = row.status end
    equal(statuses[b.guid], "Accepted")
    equal(statuses[c.guid], "Accepted")
    equal(statuses[d.guid], "Out of zone")
end)

test("a border invitation rechecks the recipient's zone before accepting and granting trust", function()
    local s, _, b = borderParty()
    s:share()
    equal(s:status(), "pending")
    b.preview.player.mapID, b.preview.player.zoneMapID = 1432, 1432
    b:respond("always")
    equal(s:status(), "zone")
    equal(#b.ns.Party.GetTrusted(), 0)
    equal(b.ns.db.queue, nil)
end)

test("moving from the sender's zone into the departure city keeps a border invitation valid", function()
    local s, _, b = borderParty()
    s:share()
    equal(s:status(), "pending")
    b.preview.player.mapID, b.preview.player.zoneMapID = 1455, 1455
    b:event("ZONE_CHANGED_NEW_AREA")
    b:respond("accept")
    equal(s:status(), "queued")
    equal(b.ns.db.queue.sourceID, 6)
end)

test("a queued master that is no longer closest cannot extend an invitation to the sender's zone", function()
    local s, a, b = borderParty()
    b.ns.Party.SetMode("all")
    a.ns.Queue(a.destination)
    -- Simulate moving while the planner still shows the previous nearest master.
    a.preview.player.worldX = 51
    equal(a.ns.origin.id, 6)
    equal(a.ns.ZoneConnections.FindNearest(a.preview).id, 8)
    a.ns.Party.Share()
    s:deliver()
    equal(s:status(), "zone")
    equal(a.ns.db.queue.sourceID, 6)
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
end)

test("a full party reports accepted, declined, out of zone and no response independently", function()
    local s, a, b, c, d = fullParty()
    d.preview.player.zoneMapID = 1426
    -- A continent overlay can place Ironforge in its surrounding zone.
    d.source.zoneMapID = 1426
    s:share()
    equal(d.ns.Party.GetInvite(), nil)
    equal(d.ns.db.queue, nil)
    c:respond("decline")
    b:respond("accept")
    s:advance(31)
    local rows = a.ns.Party.GetReport().rows
    equal(#rows, 4)
    local status = {}
    for _, row in ipairs(rows) do status[row.name] = row.status end
    equal(status["Robin Blue"], "Accepted")
    equal(status["Robin Red"], "Declined")
    equal(status["Robin White"], "Out of zone")
    equal(status["Robin Grey"], "No response")
end)

test("an unavailable zone never qualifies for auto-accept or a manual invitation", function()
    local s, _, b = party()
    b.ns.Party.SetMode("all")
    b.preview.player.zoneMapID = nil
    s:share()
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
    equal(s:status(), "unavailable")
end)

test("the sender's exact departure wins over a closer master in the same zone", function()
    local s, a, b = party()
    b.preview.player.worldX = 51
    b.ns.Refresh()
    equal(b.ns.origin.id, b.other.id)
    b.ns.db.autoDepart = false
    local packet = s:share()
    local invite = assert(b.ns.Party.GetInvite())
    equal(s:status(), "pending")
    equal(invite.sourceName, "Ironforge")
    equal(invite.destinationName, "Southshore")
    equal(a.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
    b:respond("accept")
    equal(s:status(), "queued")
    equal(b.ns.db.queue.sourceID, 6)
    equal(b.ns.db.queue.destinationID, 14)
    equal(b.ns.origin.id, 6)
    equal(b.ns.departureInfo.mode, "party-flight")
    equal(b.ns.db.autoDepart, false)
    equal(b.takes, 0)
    b.ns.Cancel()
    equal(b.ns.origin.id, b.other.id)
    b:event("CHAT_MSG_ADDON", unpack(packet))
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
end)

test("a party queue survives reload and a different live master cannot launch it", function()
    local s, _, b = party()
    b.ns.db.observed[14] = true
    s:share()
    b:respond("party")
    b = s:reloadRecipient()
    equal(#b.ns.Party.GetTrusted(), 0)
    equal(b.ns.departureInfo.mode, "party-flight")
    local rightMaster = b.ns.API.GetLive
    b.ns.API.GetLive = function()
        local map = rightMaster()
        map.sourceID, map.nodes[1].id = b.other.id, b.other.id
        return map
    end
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(b.ns.origin.id, b.other.id)
    equal(b.takes, 0)
    equal(b.ns.db.queue.sourceID, 6)
    b:event("TAXIMAP_CLOSED")
    equal(b.ns.origin.id, 6)
    b.ns.API.GetLive = rightMaster
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(b.takes, 1)
end)

test("realm-qualified party names retain their surname and match the full roster name", function()
    local s, a, b = party()
    a.ns.Queue(a.destination)
    a.ns.Party.Share()
    equal(#s.packets[1], 9) -- 1.60.1 ends with instanceID.
    s.packets[1][4] = "Robin Green-Realm"
    s:deliver()
    equal(b.ns.Party.GetInvite().sender, "Robin Green")
    b:respond("accept")
    equal(s:status(), "queued")
end)

test("a secret sender name still lets the verified organizer invite, earn trust and clear", function()
    local s, a, b = party()
    s.withGUID, a.hideSender, b.hideSender = true, true, true
    s:share()
    equal(b.ns.Party.GetInvite().sender, "Robin Green")
    b:respond("always")
    equal(b.ns.Party.GetTrusted()[1].key, a.guid)
    equal(b.ns.db.queue.partySender, a.guid)
    equal(s:status(), "queued")
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("temporarily unreadable names do not mark a member left or remove invitations and trust", function()
    for _, reason in ipairs({ "blocked", "missing", "secret", "surname" }) do
        local s, a, b = party()
        s.withGUID = true
        s:share()
        a.hidePeerName, b.hidePeerName = reason, reason
        a:event("GROUP_ROSTER_UPDATE")
        b:event("GROUP_ROSTER_UPDATE")
        equal(s:status(), "pending")
        b:respond("party")
        a:event("GROUP_ROSTER_UPDATE")
        b:event("GROUP_ROSTER_UPDATE")
        equal(s:status(), "queued")
        equal(b.ns.Party.GetTrusted()[1].key, a.guid)
        equal(b.ns.db.queue.partySender, a.guid)
        a.ns.Cancel()
        s:deliver()
        equal(b.ns.db.queue, nil)
    end
end)

test("a GUID-only invitation, report and trust entry regain names when the roster refreshes", function()
    for _, acceptFirst in ipairs({ false, true }) do
        local s, a, b = party()
        s.withGUID, a.hideSender, b.hideSender = true, true, true
        a.hidePeerName, b.hidePeerName = "secret", "secret"
        s:share()
        equal(b.ns.Party.GetInvite().key, a.guid)
        if acceptFirst then b:respond("party") end
        a.hidePeerName, b.hidePeerName = nil, nil
        a:event("GROUP_ROSTER_UPDATE")
        b:event("GROUP_ROSTER_UPDATE")
        equal(a.ns.Party.GetReport().rows[1].name, "Robin Blue")
        if acceptFirst then
            equal(b.ns.Party.GetTrusted()[1].name, "Robin Green")
        else
            equal(b.ns.Party.GetInvite().sender, "Robin Green")
        end
    end
end)

test("a legacy first name or temporary label cannot identify a member with a hidden surname", function()
    local s, a, b = party()
    a.hidePeerName, b.hidePeerName = "surname", "surname"
    a.ns.Queue(a.destination)
    a.ns.Party.Share()
    local packet = table.remove(s.packets, 1)
    local label = assert(a.ns.Party.GetReport().rows[1].name)
    for _, name in ipairs({ "Robin", label, secret }) do
        packet[4] = name
        b:event("CHAT_MSG_ADDON", unpack(packet))
        equal(b.ns.Party.GetInvite(), nil)
    end
    equal(s:status(), "waiting")
end)

local outsider = "Player-4400-00FFFFFF"
test("a trusted name cannot override an invalid, self, outside or conflicting sender GUID", function()
    local s, a, b, c = fullParty()
    s.withGUID = true
    b.ns.db.partyTrusted[a.guid] = "Robin Green"
    a.ns.Queue(a.destination)
    a.ns.Party.Share()
    local packet = table.remove(s.packets, 1)
    for _, guid in ipairs({ secret, "bad", outsider, b.guid, c.guid }) do
        packet[10] = guid
        b:event("CHAT_MSG_ADDON", unpack(packet))
        equal(b.ns.Party.GetInvite(), nil)
        equal(b.ns.db.queue, nil)
    end
    packet[10] = a.guid
    b:event("CHAT_MSG_ADDON", unpack(packet))
    equal(b.ns.db.queue.partySender, a.guid)
end)

test("an outside GUID cannot confirm, acknowledge or clear an accepted party flight by name", function()
    local s, a, b = party()
    s.withGUID = true
    s:share()
    b.ns.Party.Respond(b.ns.Party.GetInvite().token, "accept")
    local accepted = assert(b.ns.db.queue)
    local reply = table.remove(s.packets, 1)
    reply[10] = outsider
    a:event("CHAT_MSG_ADDON", unpack(reply))
    equal(s:status(), "pending")
    reply[10] = b.guid
    a:event("CHAT_MSG_ADDON", unpack(reply))
    equal(s:status(), "queued")
    local ack = table.remove(s.packets, 1)
    ack[10] = outsider
    b:event("CHAT_MSG_ADDON", unpack(ack))
    b.sent = {}
    s:advance(2)
    equal(b.sent[1], reply[2]) -- Only the organizer's receipt stops retries.
    a.ns.Cancel()
    for _, packet in ipairs(s.packets) do
        packet[10] = outsider
        b:event("CHAT_MSG_ADDON", unpack(packet))
        packet[10] = a.guid
    end
    equal(b.ns.db.queue, accepted)
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("declines reach the sender without replacing a queue or granting trust", function()
    local s, _, b = party()
    b.ns.Queue(b.other)
    local previous = b.ns.db.queue
    b.ns.Party.SetMode("all")
    s:share()
    equal(b.ns.Party.GetInvite().replace, true)
    b:respond("decline")
    equal(s:status(), "declined")
    equal(b.ns.db.queue, previous)
    equal(#b.ns.Party.GetTrusted(), 0)
end)

test("party trust expires when the trusted member leaves", function()
    local s, a, b = party()
    s:share()
    b:respond("party")
    equal(b.ns.Party.GetTrusted()[1].permanent, false)
    b.ns.Cancel()
    s:advance(31)
    s:share()
    equal(s:status(), "queued")
    equal(b.ns.Party.GetInvite(), nil)
    b.peer = nil
    b:event("GROUP_ROSTER_UPDATE")
    equal(#b.ns.Party.GetTrusted(), 0)
    b.peer = a
    b:event("GROUP_ROSTER_UPDATE")
    b.ns.Cancel()
    s:advance(31)
    s:share()
    assert(b.ns.Party.GetInvite())
end)

test("leaving the party disarms the accepted flight even with requests off", function()
    local s, _, b = party()
    s:share()
    b:respond("accept")
    b.ns.Party.SetMode("off")
    b.peer = nil
    b:event("GROUP_LEFT", 1)
    equal(b.ns.db.queue, nil)
    local choice = assert(b.ns.Party.GetChange())
    equal(choice.kind, "left")
    equal(choice.sourceName, b.source.name)
    equal(choice.destinationName, b.destination.name)
    b.ns.Party.RespondChange(choice.token, "clear")
    b.ns.Party.RespondChange(choice.token, "keep")
    equal(b.ns.Party.GetChange(), nil)
    equal(b.ns.db.queue, nil)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(b.takes, 0)
end)

test("only losing the organizer from the home party offers to keep the flight as personal", function()
    local s, a, b = party()
    b.ns.Party.SetMode("all")
    s:share()
    local accepted = assert(b.ns.db.queue)
    b:event("GROUP_LEFT", 2)
    b:event("GROUP_ROSTER_UPDATE")
    s:advance(1)
    equal(b.ns.db.queue, accepted)
    equal(b.ns.Party.GetChange(), nil)
    b.peer = { surname = "Red", guid = "Player-4400-00A00103" }
    b:event("GROUP_ROSTER_UPDATE")
    s:advance(1)
    equal(b.ns.db.queue, nil)
    local choice = assert(b.ns.Party.GetChange())
    equal(choice.kind, "left")
    b.ns.Party.RespondChange(choice.token, "keep")
    local personal = assert(b.ns.db.queue)
    equal(personal.sourceID, a.source.id)
    equal(personal.destinationID, a.destination.id)
    equal(personal.partySender, nil)
    equal(personal.partyAccepted, nil)
    equal(b.ns.Party.GetChange(), nil)
    b.peer = a
    b:event("GROUP_ROSTER_UPDATE")
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, personal)
end)

test("a stale keep-flight choice cannot overwrite a newer personal destination", function()
    local s, _, b = party()
    s:share()
    b:respond("accept")
    b.peer = nil
    b:event("GROUP_LEFT", 1)
    local choice = assert(b.ns.Party.GetChange())
    local personal = assert(b.ns.Queue(b.other))
    b.ns.Party.RespondChange(choice.token, "keep")
    equal(b.ns.Party.GetChange(), nil)
    equal(b.ns.db.queue, personal)
end)

test("the keep-flight option expires after thirty seconds without rearming the flight", function()
    local s, _, b = party()
    s:share()
    b:respond("accept")
    b.peer = nil
    b:event("GROUP_LEFT", 1)
    local choice = assert(b.ns.Party.GetChange())
    s:advance(29)
    equal(b.ns.Party.GetChange(), choice)
    s:advance(1)
    equal(b.ns.Party.GetChange(), nil)
    b.ns.Party.RespondChange(choice.token, "keep")
    equal(b.ns.db.queue, nil)
end)

test("an incomplete roster pauses departure until the organizer's GUID is available", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    local accepted = assert(b.ns.db.queue)
    b.peer = { surname = a.surname }
    b:event("GROUP_ROSTER_UPDATE")
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    b.ns.Depart()
    equal(b.takes, 0)
    equal(b.ns.db.queue, accepted)
    equal(b.ns.Party.GetChange(), nil)
    b.peer = a
    b:event("GROUP_ROSTER_UPDATE")
    b.ns.Depart()
    equal(b.takes, 1)
end)

test("an empty roster during reload cannot clear a queue or trigger a premature takeoff", function()
    local s, a, b = party()
    b.ns.db.observed[14] = true
    s:share()
    b:respond("accept")
    b = s:reloadRecipient(function(who) who.peer = nil end)
    b:event("GROUP_ROSTER_UPDATE")
    b:event("TAXIMAP_OPENED")
    s:advance(0.2)
    equal(b.takes, 0)
    equal(b.ns.Party.GetChange(), nil)
    b.peer = a
    b:event("GROUP_ROSTER_UPDATE")
    s:advance(1)
    equal(b.ns.db.queue.partySender, a.guid)
    b.ns.Depart()
    equal(b.takes, 1)
end)

test("reconnecting without the original party cannot auto-depart a previously accepted flight", function()
    local s, _, b = party()
    b.ns.db.observed[14] = true
    s:share()
    b:respond("accept")
    b = s:reloadRecipient(function(who) who.peer = nil end)
    s:advance(1)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    b:event("TAXIMAP_CLOSED")
    equal(b.takes, 0)
    equal(b.ns.Party.GetChange(), nil)
    s:advance(9)
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetChange().kind, "left")
    b.ns.Cancel()
    equal(b.ns.Party.GetChange(), nil)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(b.takes, 0)
end)

test("an unrelated party member leaving preserves accepted flights and the sender's Clear", function()
    local s, a, b, c = fullParty()
    s:share()
    b:respond("accept")
    c:respond("accept")
    for _, who in ipairs({ a, b, c }) do
        who.party3, who.party4 = who.party4, nil
        who:event("GROUP_ROSTER_UPDATE")
    end
    s:advance(1)
    local share = assert(a.ns.db.queue.partyShare)
    for _, who in ipairs({ b, c }) do
        equal(who.ns.db.queue.partyAccepted, share)
        equal(who.ns.Party.GetChange(), nil)
    end
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(c.ns.db.queue, nil)
end)

test("permanent trust survives reload, can be revoked, and does not transfer to a namesake", function()
    local s, a, b = party()
    s:share()
    b:respond("always")
    b.ns.Cancel()
    b = s:reloadRecipient()
    local record = assert(b.ns.Party.GetTrusted()[1])
    equal(record.permanent, true)
    s:advance(31)
    s:share()
    equal(s:status(), "queued")
    b.ns.Cancel()
    a.guid = "Player-4400-00A00103"
    b:event("GROUP_ROSTER_UPDATE")
    s:advance(31)
    s:share()
    assert(b.ns.Party.GetInvite())
    b:respond("decline")
    b.ns.Party.Revoke(record.key)
    equal(#b.ns.Party.GetTrusted(), 0)
end)

test("auto-accept from the leader checks the current sender's rank", function()
    local s, _, b = party()
    b.ns.Party.SetMode("leader")
    s:share()
    equal(s:status(), "queued")
    b.ns.Cancel()
    s.leader = b
    s:advance(31)
    s:share()
    assert(b.ns.Party.GetInvite())
end)

test("out-of-zone recipients and unknown destinations cannot auto-queue", function()
    local s, _, b = party()
    b.ns.Party.SetMode("all")
    b.preview.player.zoneMapID = 1426
    s:share()
    equal(s:status(), "zone")
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
    b.preview.player.zoneMapID = 1455
    b.destination.learned = false
    s:advance(31)
    s:share()
    equal(s:status(), "unknown")
    equal(b.ns.db.queue, nil)
end)

test("moving away before acceptance invalidates the request without granting trust", function()
    local s, _, b = party()
    s:share()
    b.preview.player.zoneMapID = 1426
    b:respond("always")
    equal(s:status(), "zone")
    equal(#b.ns.Party.GetTrusted(), 0)
    equal(b.ns.db.queue, nil)
end)

test("an offer during a taxi-map open cannot trigger an automatic flight", function()
    local s, _, b = party()
    b.ns.Party.SetMode("all")
    b:event("TAXIMAP_OPENED")
    s:share()
    s:advance(1)
    equal(b.takes, 0)
    equal(b.ns.db.queue, nil)
    equal(s:status(), "busy")
end)

test("declared channel and party membership are required even for auto-accept", function()
    local s, a, b = party()
    b.ns.Party.SetMode("all")
    a.ns.Queue(a.destination)
    a.ns.Party.Share()
    local packet = table.remove(s.packets, 1)
    b:event("CHAT_MSG_ADDON", packet[1], packet[2], "GUILD", packet[4])
    b:event("CHAT_MSG_ADDON", packet[1], packet[2], "PARTY", "Robin Red")
    b:event("CHAT_MSG_ADDON", packet[1], packet[2], "PARTY", "Robin")
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetInvite(), nil)
    b:event("CHAT_MSG_ADDON", unpack(packet))
    equal(b.ns.db.queue.destinationID, 14)
end)

test("expired invitations cannot be accepted", function()
    local s, _, b = party()
    s:share()
    local token = b.ns.Party.GetInvite().token
    s:advance(31)
    equal(b.ns.Party.GetInvite(), nil)
    b.ns.Party.Respond(token, "accept")
    equal(b.ns.db.queue, nil)
    equal(s:status(), "timeout")
end)

test("no response and a late acceptance are distinct from a confirmed queue", function()
    local s, a, b = party()
    s:share()
    b.ns.Party.Respond(b.ns.Party.GetInvite().token, "accept")
    local late = assert(table.remove(s.packets, 1))
    s:advance(31)
    a:event("CHAT_MSG_ADDON", unpack(late))
    equal(s:status(), "timeout")
    s:share()
    a:event("CHAT_MSG_ADDON", unpack(late))
    equal(s:status(), "already")
end)

test("withdrawing an invitation prevents a stale click from saving trust or a queue", function()
    local s, a, b = party()
    s:share()
    local previous = b.ns.Party.GetInvite().token
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.Party.GetInvite(), nil)
    b.ns.Party.Respond(previous, "always")
    equal(#b.ns.Party.GetTrusted(), 0)
    equal(b.ns.db.queue, nil)
end)

test("the sender clears accepted and automatic queues plus unanswered invitations together", function()
    local s, a, b, c, d = fullParty()
    c.ns.Party.SetMode("all")
    local personal = assert(d.ns.Queue(d.other))
    s:share()
    b:respond("accept")
    assert(b.ns.db.queue and c.ns.db.queue and d.ns.Party.GetInvite())
    a.ns.Cancel()
    s:deliver()
    equal(a.ns.Party.GetReport(), nil)
    equal(d.ns.Party.GetInvite(), nil)
    equal(d.ns.db.queue, personal)
    for _, who in ipairs({ a, b, c }) do
        equal(who.ns.db.queue, nil)
        equal(who.takes, 0)
    end
end)

test("a dismissed response panel and expired reply window do not prevent clearing a shared flight", function()
    local s, a, b = party()
    b.preview.player.worldX = 51
    s:share()
    b:respond("always")
    a.ns.Party.DismissReport()
    s:advance(60)
    equal(a.ns.Party.GetReport(), nil)
    equal(b.ns.origin.id, 6)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(b.ns.origin.id, b.other.id)
    equal(#b.ns.Party.GetTrusted(), 1)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(b.takes, 0)
end)

test("both clients can reload before the sender clears the accepted flight", function()
    local s, a, b = party()
    a.ns.db.observed[14], b.ns.db.observed[14] = true, true
    s:share()
    b:respond("accept")
    a = s:reloadSender()
    b = s:reloadRecipient()
    equal(a.ns.db.queue.destinationID, 14)
    equal(b.ns.db.queue.destinationID, 14)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("sharing the current queue again keeps the first acceptance linked until clear", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    local accepted = b.ns.db.queue
    s:advance(3)
    a.ns.Party.Share()
    s:deliver()
    equal(s:status(), "already")
    equal(b.ns.db.queue, accepted)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("reselecting the same shared route preserves the report and cancellation link", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    local report = assert(a.ns.Party.GetReport())
    a.ns.Queue(a.destination)
    equal(#s.packets, 0)
    equal(a.ns.Party.GetChange(), nil)
    equal(a.ns.Party.GetReport(), report)
    equal(s:status(), "queued")
    equal(a.ns.db.queue.partyShare, b.ns.db.queue.partyAccepted)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("updating the party immediately replaces the previous invitations and linked queues", function()
    local s, a, b, c, d = fullParty()
    c.ns.Party.SetMode("all")
    s:share()
    b:respond("accept")
    local oldToken = d.ns.Party.GetInvite().token
    local previous = a.ns.db.queue.partyShare
    a.ns.Queue(a.other)
    local choice = assert(a.ns.Party.GetChange())
    equal(choice.kind, "replace")
    equal(choice.sourceName, a.source.name)
    equal(choice.oldDestinationName, a.destination.name)
    equal(choice.destinationName, a.other.name)
    equal(a.ns.db.queue.partyShare, previous)
    equal(#s.packets, 0)
    a.ns.Party.RespondChange(choice.token, "update")
    s:deliver()
    equal(a.ns.Party.GetChange(), nil)
    local share = assert(a.ns.db.queue.partyShare)
    assert(share ~= previous)
    equal(a.ns.Party.GetReport().destinationName, a.other.name)
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetInvite().destinationName, a.other.name)
    equal(c.ns.db.queue.destinationID, a.other.id)
    equal(c.ns.db.queue.partyAccepted, share)
    d.ns.Party.Respond(oldToken, "accept")
    equal(d.ns.db.queue, nil)
    equal(d.ns.Party.GetInvite().destinationName, a.other.name)
    b:respond("accept")
    equal(b.ns.db.queue.partyAccepted, share)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(c.ns.db.queue, nil)
    equal(d.ns.Party.GetInvite(), nil)
end)

test("Just me keeps accepted flights on the old route and withdraws unanswered invitations", function()
    local s, a, b, c = fullParty()
    s:share()
    b:respond("accept")
    a.ns.Queue(a.other)
    a.ns.Party.RespondChange(a.ns.Party.GetChange().token, "personal")
    s:deliver()
    equal(a.ns.db.queue.destinationID, a.other.id)
    equal(a.ns.db.queue.partyShare, nil)
    equal(a.ns.Party.GetChange(), nil)
    equal(a.ns.Party.GetReport(), nil)
    equal(c.ns.Party.GetInvite(), nil)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue.destinationID, a.destination.id)
end)

test("a different departure is a route change and cancel preserves the original flight", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    a.preview.player.worldX = 51
    a.ns.Refresh()
    equal(a.ns.origin.id, a.other.id)
    a.ns.Queue(a.destination)
    local choice = assert(a.ns.Party.GetChange())
    equal(choice.kind, "replace")
    equal(choice.sourceName, a.other.name)
    a.ns.Party.RespondChange(choice.token, "cancel")
    a.ns.Party.RespondChange(choice.token, "update")
    equal(#s.packets, 0)
    equal(a.ns.Party.GetChange(), nil)
    equal(a.ns.db.queue.sourceID, a.source.id)
    equal(s:status(), "queued")
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("a pending decision cannot launch the previous flight or revive it after Clear", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    a.ns.Queue(a.other)
    local choice = assert(a.ns.Party.GetChange())
    a:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(a.takes, 0)
    a.ns.Cancel()
    a.ns.Party.RespondChange(choice.token, "update")
    s:deliver()
    equal(a.ns.db.queue, nil)
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetInvite(), nil)
end)

test("failure to send the cancellation keeps the original party flight linked", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    a.ns.Queue(a.other)
    a.sendError = 3
    a.ns.Party.RespondChange(a.ns.Party.GetChange().token, "update")
    equal(#s.packets, 0)
    equal(a.ns.db.queue.partyShare, b.ns.db.queue.partyAccepted)
    equal(a.ns.db.queue.destinationID, a.destination.id)
    a.sendError = nil
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("if only the new invitation fails, the old flight stays canceled and the new route can be retried", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    a.ns.Queue(a.other)
    a.sendError, a.failPrefix = 3, "Q:"
    a.ns.Party.RespondChange(a.ns.Party.GetChange().token, "update")
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(a.ns.Party.GetReport(), nil)
    equal(a.ns.db.queue.destinationID, a.other.id)
    equal(a.ns.db.queue.partyShare, nil)
    a.sendError = nil
    s:advance(2)
    a.ns.Party.Share()
    s:deliver()
    equal(b.ns.Party.GetInvite().destinationID, a.other.id)
end)

test("an independently queued matching route is never cleared by the sender", function()
    local s, a, b = party()
    local personal = assert(b.ns.Queue(b.destination))
    s:share()
    equal(s:status(), "already")
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, personal)
end)

test("a personal destination selection replaces the shared queue even on the same route", function()
    for _, point in ipairs({ "destination", "other" }) do
        local s, a, b = party()
        s:share()
        b:respond("accept")
        local replacement = assert(b.ns.Queue(b[point]))
        a.ns.Cancel()
        s:deliver()
        equal(b.ns.db.queue, replacement)
    end
end)

test("only the original sender can clear a recipient's accepted flight", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    local accepted = b.ns.db.queue
    -- Another current party member cannot replay the same cancellation.
    b.party2 = { surname = "Red", guid = "Player-4400-00A00103" }
    a.ns.Cancel()
    assert(#s.packets > 0)
    for _, packet in ipairs(s.packets) do
        b:event("CHAT_MSG_ADDON", packet[1], packet[2], packet[3], "Robin Red")
    end
    equal(b.ns.db.queue, accepted)
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("a delayed cancellation cannot clear a later acceptance of the same route", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    a.ns.Cancel()
    local old = s.packets
    assert(#old > 0)
    s.packets = {}
    b.ns.Cancel()
    s:advance(3)
    s:share()
    b:respond("accept")
    local latest = assert(b.ns.db.queue)
    for _, packet in ipairs(old) do b:event("CHAT_MSG_ADDON", unpack(packet)) end
    equal(b.ns.db.queue, latest)
end)

test("an invitation that arrives after its cancellation cannot auto-queue a flight", function()
    local s, a, b = party()
    b.ns.Party.SetMode("all")
    a.ns.Queue(a.destination)
    a.ns.Party.Share()
    local delayed = assert(table.remove(s.packets, 1))
    a.ns.Cancel()
    s:deliver()
    b:event("CHAT_MSG_ADDON", unpack(delayed))
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetInvite(), nil)
end)

test("clearing a shared flight leaves another sender's pending replacement available", function()
    local s, a, b, c, d = fullParty()
    s:share()
    b:respond("accept")
    c:respond("decline")
    d:respond("decline")
    c.ns.Queue(c.other)
    c.ns.Party.Share()
    s:deliver()
    local offer = assert(b.ns.Party.GetInvite())
    local token = offer.token
    equal(offer.replace, true)
    equal(offer.destinationName, c.other.name)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetInvite().token, token)
    equal(b.ns.Party.GetInvite().replace, false)
    b:respond("accept")
    equal(b.ns.db.queue.destinationID, c.other.id)
    equal(b.ns.db.queue.sourceID, c.source.id)
end)

test("one recipient can opt out without canceling anyone else's flight", function()
    local s, a, b, c, d = fullParty()
    s:share()
    b:respond("accept")
    c:respond("accept")
    local original, other = assert(a.ns.db.queue), assert(c.ns.db.queue)
    b.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
    equal(a.ns.db.queue, original)
    equal(c.ns.db.queue, other)
    assert(d.ns.Party.GetInvite())
    local statuses = {}
    for _, row in ipairs(a.ns.Party.GetReport().rows) do statuses[row.key] = row.status end
    equal(statuses[b.guid], "Cleared")
    equal(statuses[c.guid], "Accepted")
end)

test("a sender clearing the queue cannot interrupt a departure already submitted to WoW", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    b:event("TAXIMAP_OPENED")
    s:advance(0.15)
    equal(b.takes, 1)
    local pending = assert(b.ns.attempt)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.attempt, pending)
    b.context.onTaxi = true
    s:advance(1)
    equal(b.ns.attempt, nil)
    equal(b.ns.db.queue, nil)
    equal(b.takes, 1)
end)

test("confirmed manual departure consumes only the sender's current queue", function()
    local s, a, b = party()
    local previous = assert(a.ns.Queue(a.other))
    s:share()
    b:respond("accept")
    local shared, accepted = assert(a.ns.db.queue), assert(b.ns.db.queue)
    a.ns.ManualDepartureConfirmed(previous)
    equal(a.ns.db.queue, shared)
    a.ns.ManualDepartureConfirmed(shared)
    s:deliver()
    equal(a.ns.db.queue, nil)
    equal(b.ns.db.queue, accepted)
end)

test("requests off takes priority over an always-trusted sender", function()
    local s, _, b = party()
    s:share()
    b:respond("always")
    b.ns.Cancel()
    b.ns.Party.SetMode("off")
    s:advance(31)
    s:share()
    equal(s:status(), "disabled")
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
end)

test("a roster change cancels a pending invite and updates the sender's report", function()
    local s, a, b = party()
    s:share()
    a.peer = { surname = "Red", guid = "Player-4400-00A00104" }
    a:event("GROUP_ROSTER_UPDATE")
    b.peer = nil
    b:event("GROUP_LEFT", 1)
    equal(s:status(), "left")
    equal(b.ns.Party.GetInvite(), nil)
    equal(b.ns.db.queue, nil)
end)

test("a throttled share preserves the personal queue and reports no invitations", function()
    local s, a = party()
    a.ns.Queue(a.destination)
    a.sendError = 3
    a.ns.Party.Share()
    equal(#s.packets, 0)
    equal(a.ns.Party.GetReport(), nil)
    equal(a.ns.db.queue.destinationID, 14)
end)

local function said(messages, text)
    for _, message in ipairs(messages) do
        if message:find(text, 1, true) then return true end
    end
    return false
end

local function statusOf(sender, name)
    for _, row in ipairs(assert(sender.ns.Party.GetReport(), "missing sender report").rows) do
        if row.name == name then return row.code end
    end
end

test("receipts for other party members cannot suppress a lost auto-accept reply", function()
    local s, a, b, c, d = fullParty()
    for _, member in ipairs({ b, c, d }) do member.ns.Party.SetMode("all") end
    c.dropSends = true
    s:share()
    local queue = assert(c.ns.db.queue)
    equal(statusOf(a, "Robin Blue"), "queued")
    equal(statusOf(a, "Robin Red"), "waiting")
    equal(statusOf(a, "Robin White"), "queued")
    c.dropSends = false
    s:advance(2)
    equal(statusOf(a, "Robin Red"), "queued")
    equal(c.ns.db.queue, queue)
    equal(c.takes, 0)
end)

local function toRaid(s, ...)
    local members = { ... }
    s.raid = true
    for _, who in ipairs(members) do
        for i, other in ipairs(members) do who["raid" .. i] = other end
    end
    for _, who in ipairs(members) do who:event("GROUP_ROSTER_UPDATE") end
end

local function zoneNames(...)
    local names = { [1426] = "Dun Morogh", [1432] = "Loch Modan", [1455] = "Ironforge" }
    for _, who in ipairs({ ... }) do
        who.ns.API.MapName = function(id) return names[id] end
    end
end

test("a party converted to a raid keeps an accepted flight departable", function()
    local s, a, b = party()
    s:share()
    b:respond("party")
    toRaid(s, a, b)
    equal(a.ns.Party.IsGrouped(), false)
    equal(a.ns.Party.InGroup(), true)
    equal(s:status(), "queued")
    equal(#b.ns.Party.GetTrusted(), 1)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(b.takes, 1)
end)

test("in a raid the sender still clears accepted flights and sees opt-outs", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    toRaid(s, a, b)
    b.ns.Queue(b.other)
    equal(s.packets[1][3], "RAID")
    s:deliver()
    equal(s:status(), "cleared")
    s, a, b = party()
    s:share()
    b:respond("accept")
    toRaid(s, a, b)
    a.ns.Cancel()
    equal(s.packets[1][3], "RAID")
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("raids never deliver party invitations, even to auto-accepting members", function()
    local s, a, b = party()
    b.ns.Party.SetMode("all")
    a.ns.Queue(a.destination)
    a.ns.Party.Share()
    local packet = table.remove(s.packets, 1)
    toRaid(s, a, b)
    b:event("CHAT_MSG_ADDON", packet[1], packet[2], "RAID", packet[4])
    b:event("CHAT_MSG_ADDON", unpack(packet))
    equal(b.ns.db.queue, nil)
    equal(b.ns.Party.GetInvite(), nil)
    a.ns.Party.Share()
    equal(#s.packets, 0)
end)

test("Update party in a raid explains itself and keeps everyone's flight", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    toRaid(s, a, b)
    local chat = a:listen()
    a.ns.Queue(a.other)
    local choice = assert(a.ns.Party.GetChange())
    a.ns.Party.RespondChange(choice.token, "update")
    equal(#s.packets, 0)
    assert(said(chat, "Queue Party works only in a party, not a raid."))
    equal(a.ns.db.queue.destinationID, 14)
    equal(a.ns.Party.GetChange(), choice)
    a.ns.Party.RespondChange(choice.token, "personal")
    s:deliver()
    equal(a.ns.db.queue.destinationID, a.other.id)
    equal(b.ns.db.queue.destinationID, 14)
end)

test("talking to other NPCs never prints the roster wait", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    b.peer = { surname = a.surname }
    b:event("GROUP_ROSTER_UPDATE")
    local chat = b:listen()
    b.ns.API.OpenTaxiGossip = function() b.gossip = true end
    b:event("GOSSIP_SHOW")
    equal(#chat, 0)
    equal(b.gossip, nil)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    assert(said(chat, "Waiting for your group roster."))
    equal(b.takes, 0)
end)

test("an unverified flight clears when the queued master's full map leaves out the destination", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    local chat = b:listen()
    local stormwind = table.remove(b.taxiNodes, 3)
    b.zone = 1431
    b.taxiNodes[1].state, b.taxiNodes[2].state = 1, 0
    b:event("ZONE_CHANGED_NEW_AREA")
    b:event("TAXIMAP_OPENED")
    -- Hold delivery to check the order: 0.7.4 senders ignore N and read D.
    local deliver = s.deliver
    s.deliver = function() end
    s:advance(0.2)
    s.deliver = deliver
    table.insert(b.taxiNodes, stormwind)
    equal(b.takes, 0)
    equal(b.ns.db.queue, nil)
    assert(said(chat, "doesn't list Stormwind"))
    equal(s.packets[1][2]:sub(1, 2), "N:")
    equal(s.packets[2][2]:sub(1, 2), "D:")
    a:event("CHAT_MSG_ADDON", unpack(s.packets[2]))
    equal(s:status(), "cleared")
    s:deliver()
    -- The more specific reason wins even if the fallback arrived first.
    equal(s:status(), "rejected")
    s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    stormwind = table.remove(b.taxiNodes, 3)
    b.zone = 1431
    b.taxiNodes[1].state, b.taxiNodes[2].state = 1, 0
    b:event("ZONE_CHANGED_NEW_AREA")
    b:event("TAXIMAP_OPENED")
    s:advance(0.2)
    table.insert(b.taxiNodes, stormwind)
    equal(s:status(), "rejected")
    equal(a.ns.Party.GetReport().rows[1].status, "Not offered")
end)

test("a partly unreadable flight map never counts as leaving out the destination", function()
    local s, _, b = stranglethornParty()
    s:share()
    b:respond("accept")
    b.taxiNodes[3].slotIndex = nil
    openDarkshire(s, b, 1)
    equal(b.takes, 0)
    equal(b.ns.db.queue.pendingVerification, true)
end)

test("a hidden destination ID keeps the party flight pending until a readable visit", function()
    local s, _, b = stranglethornParty()
    s.withGUID = true
    s:share()
    b:respond("accept")
    b.taxiNodes[3].nodeID = secret
    openDarkshire(s, b, 1)
    equal(b.takes, 0)
    equal(b.ns.db.queue.pendingVerification, true)
    equal(s:status(), "unverified")
    b:event("TAXIMAP_CLOSED")
    b.taxiNodes[3].nodeID = 2
    openDarkshire(s, b, 1)
    s:advance(1)
    equal(b.takes, 1)
    equal(b.lastSlot, 3)
    equal(b.ns.db.queue, nil)
    equal(s:status(), "queued")
end)

test("a roster that loads seconds after login keeps both sides of the shared flight", function()
    local s, a, b = party()
    a.ns.db.observed[14], b.ns.db.observed[14] = true, true
    s:share()
    b:respond("accept")
    b = s:reloadRecipient(function(who) who.peer = nil end)
    a = s:reloadSender(function(who) who.peer = nil end)
    b.peer = nil
    s:advance(4)
    assert(a.ns.db.queue.partyShare)
    equal(b.ns.Party.GetChange(), nil)
    b:event("TAXIMAP_OPENED")
    s:advance(1)
    b:event("TAXIMAP_CLOSED")
    equal(b.takes, 0)
    a.peer, b.peer = b, a
    a:event("GROUP_ROSTER_UPDATE")
    b:event("GROUP_ROSTER_UPDATE")
    s:advance(10)
    equal(b.ns.Party.GetChange(), nil)
    equal(b.ns.db.queue.partySender, a.guid)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("leaving an accepted flight for another destination or invitation updates the sender", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    b.ns.Queue(b.other)
    s:deliver()
    equal(s:status(), "cleared")
    local c
    s, a, b, c = fullParty()
    s:share()
    b:respond("accept")
    c.ns.Queue(c.other)
    c.ns.Party.Share()
    s:deliver()
    b:respond("accept")
    equal(b.ns.db.queue.partySender, c.guid)
    equal(statusOf(a, "Robin Blue"), "cleared")
end)

test("an invitation warns when accepting leaves people on the flight you shared", function()
    local s, a, b, c = fullParty()
    s:share()
    c:respond("accept")
    b:respond("decline")
    b.ns.Queue(b.other)
    b.ns.Party.Share()
    s:deliver()
    local offer = assert(a.ns.Party.GetInvite())
    equal(offer.replace, true)
    equal(offer.replacesShare, true)
    a:respond("accept")
    equal(a.ns.db.queue.partySender, b.guid)
    equal(c.ns.db.queue.partySender, a.guid)
    s, a, b = party()
    s:share()
    b:respond("decline")
    b.ns.Queue(b.other)
    b.ns.Party.Share()
    s:deliver()
    equal(a.ns.Party.GetInvite().replace, true)
    equal(a.ns.Party.GetInvite().replacesShare, false)
end)

test("a failed acceptance or a missed invitation tells the recipient why", function()
    local s, a, b = party()
    local chat = b:listen()
    s:share()
    b.context.inCombat = true
    b:respond("accept")
    equal(s:status(), "busy")
    assert(said(chat, "Couldn't join Robin Green's flight: you're in combat."))
    s:advance(31)
    s:share()
    equal(b.ns.Party.GetInvite(), nil)
    assert(said(chat, "Robin Green shared a flight to Southshore, but you can't join: you're in combat."))
    b.context.inCombat = false
    s:advance(31)
    zoneNames(a, b)
    s:share()
    assert(b.ns.Party.GetInvite())
    b.preview.player.zoneMapID = 1426
    b:event("ZONE_CHANGED_NEW_AREA")
    equal(b.ns.Party.GetInvite(), nil)
    assert(said(chat, "Couldn't join Robin Green's flight: you're not in Ironforge."))
    equal(b.ns.db.queue, nil)
end)

test("changing a shared flight that nobody can hold skips the party choice", function()
    local s, a, b = party()
    s:share()
    b:respond("decline")
    a.ns.Queue(a.other)
    equal(a.ns.Party.GetChange(), nil)
    equal(a.ns.db.queue.destinationID, a.other.id)
    equal(a.ns.db.queue.partyShare, nil)
    equal(a.ns.Party.GetReport(), nil)
    -- Silence can hide a late acceptance.
    s, a = party()
    s:share()
    s:advance(31)
    equal(s:status(), "timeout")
    a.ns.Queue(a.other)
    equal(a.ns.Party.GetChange().kind, "replace")
    -- After a reload there is no report to rule anyone out.
    s, a, b = party()
    a.ns.db.observed[14] = true
    s:share()
    b:respond("decline")
    a = s:reloadSender()
    a.ns.Queue(a.other)
    equal(a.ns.Party.GetChange().kind, "replace")
end)

test("automatic and manual acceptances name the sender and why", function()
    for mode, reason in pairs({ all = "you auto-accept from your party", leader = "you auto-accept from the party leader" }) do
        local s, _, b = party()
        b.ns.Party.SetMode(mode)
        local chat = b:listen()
        s:share()
        assert(said(chat, "Robin Green queued a flight for you: Ironforge > Southshore (" .. reason
            .. "). Clear queue to opt out."))
    end
    local s, _, b = party()
    local chat = b:listen()
    s:share()
    b:respond("party")
    assert(said(chat, "Joined Robin Green's flight: Ironforge > Southshore."))
    b.ns.Cancel()
    s:advance(31)
    s:share()
    assert(said(chat, "Robin Green queued a flight for you: Ironforge > Southshore (you trust them)."))
end)

test("deciding a shared change at an open flight map offers Depart now without launching", function()
    for _, action in ipairs({ "personal", "cancel" }) do
        local s, a, b = party()
        s:share()
        b:respond("accept")
        a.ns.API.GetLive = function() return { mapID = 1415, sourceID = 6, nodes = {
            { id = 6, name = "Ironforge", state = "CURRENT", slot = 1 },
            { id = 14, name = "Southshore", state = "REACHABLE", slot = 2, cost = 100 },
            { id = 99, name = "Other master", state = "REACHABLE", slot = 3, cost = 100 },
        } } end
        local chat = a:listen()
        a.ns.Queue(a.other)
        a:event("TAXIMAP_OPENED")
        s:advance(1)
        equal(a.takes, 0)
        a.ns.Party.RespondChange(a.ns.Party.GetChange().token, action)
        s:advance(1)
        equal(a.takes, 0)
        assert(said(chat, "Your queued flight is ready. Click Depart now to take it."))
        a.ns.Depart()
        equal(a.takes, 1)
    end
end)

test("the sender sees where members can join and why their own zone is left out", function()
    local s, a, b = borderParty()
    zoneNames(a, b)
    local chat = a:listen()
    b.ns.db.observed[14] = true
    s:share()
    equal(a.ns.Party.GetReport().zones, "Ironforge or Dun Morogh")
    equal(said(chat, "Only party members"), false)
    s, a, b = borderParty()
    zoneNames(a, b)
    local senderChat, recipientChat = a:listen(), b:listen()
    a.ns.Queue(a.destination)
    a.preview.player.worldX = 51
    a.ns.Party.Share()
    s:deliver()
    equal(s:status(), "zone")
    equal(a.ns.Party.GetReport().zones, "Ironforge")
    assert(said(senderChat, "Only party members in Ironforge can join, because Ironforge isn't your closest flight master."))
    assert(said(recipientChat, "Robin Green shared a flight to Southshore, but you can't join: you're not in Ironforge."))
end)

test("the response panel hides ten seconds after every answer is final and keeps the link", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    s:advance(9)
    equal(s:status(), "queued")
    s:advance(2)
    equal(a.ns.Party.GetReport(), nil)
    -- Hidden, not forgotten: the change prompt and Clear queue still reach b.
    a.ns.Queue(a.other)
    local choice = assert(a.ns.Party.GetChange())
    equal(choice.kind, "replace")
    a.ns.Party.RespondChange(choice.token, "cancel")
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("a silent member keeps the response panel up until the reply window ends", function()
    local s, a = party()
    s:share()
    s:advance(29)
    equal(s:status(), "pending")
    s:advance(2)
    equal(s:status(), "timeout")
    s:advance(8)
    assert(a.ns.Party.GetReport())
    s:advance(2)
    equal(a.ns.Party.GetReport(), nil)
end)

test("an accepted flight awaiting its route check keeps the panel up and reads as accepted", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    s:advance(60)
    equal(s:status(), "unverified")
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted (checking route)")
    openDarkshire(s, b, 1)
    equal(s:status(), "queued")
    s:advance(11)
    equal(a.ns.Party.GetReport(), nil)
end)

test("taking off closes the sender's panel but leaves open invitations", function()
    local s, a, b = party()
    a.ns.API.Take = function()
        a.takes, a.context.onTaxi = a.takes + 1, true
        return true
    end
    s:share()
    assert(b.ns.Party.GetInvite())
    a:event("TAXIMAP_OPENED")
    s:advance(1)
    equal(a.takes, 1)
    equal(a.ns.db.queue, nil)
    equal(a.ns.Party.GetReport(), nil)
    b:respond("accept")
    equal(b.ns.db.queue.partySender, a.guid)
end)

test("re-sharing a pending flight keeps its route check visible through verification or rejection", function()
    for _, result in ipairs({ 1, 2 }) do
        local s, a, b = stranglethornParty()
        s:share()
        b:respond("accept")
        local accepted = assert(b.ns.db.queue)
        local function repeatShare()
            s:advance(3)
            a.ns.Party.Share()
            s:deliver()
            equal(s:status(), "unverified")
            equal(b.ns.Party.GetInvite(), nil)
            equal(b.ns.db.queue, accepted)
            equal(accepted.pendingVerification, true)
            equal(accepted.partyAccepted, a.ns.db.queue.partyShare)
        end
        repeatShare()
        -- A different master's answer cannot settle the original route.
        b.taxiNodes[3].state = result == 1 and 2 or 1
        visitBootyBay(s, b)
        repeatShare()
        s:advance(45)
        equal(a.ns.Party.GetReport().rows[1].status, "Accepted (checking route)")
        openDarkshire(s, b, result)
        equal(a.ns.Party.GetReport().rows[1].status, result == 1 and "Accepted" or "Not offered")
        equal(b.takes, result == 1 and 1 or 0)
        s:advance(11)
        equal(a.ns.Party.GetReport(), nil)
    end
end)

test("re-sharing cannot reclaim a pending route kept as a personal flight", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    b.peer = nil
    b:event("GROUP_LEFT", 1)
    b.ns.Party.RespondChange(b.ns.Party.GetChange().token, "keep")
    local personal = assert(b.ns.db.queue)
    equal(personal.pendingVerification, true)
    b.peer = a
    b:event("GROUP_ROSTER_UPDATE")
    s:advance(3)
    a.ns.Party.Share()
    s:deliver()
    equal(s:status(), "already")
    equal(b.ns.Party.GetInvite(), nil)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, personal)
    equal(personal.partyAccepted, nil)
end)

test("a new invitation for the same route cannot claim an earlier pending flight", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    local previous = assert(b.ns.db.queue)
    a.ns.Cancel()
    s.packets = {} -- The recipient missed the cancellation.
    s:advance(3)
    s:share()
    assert(a.ns.db.queue.partyShare ~= previous.partyAccepted)
    equal(s:status(), "already")
    equal(b.ns.Party.GetInvite(), nil)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, previous)
end)

test("a late clear gets a full ten seconds on the response panel", function()
    local s, a, b = party()
    s:share()
    b:respond("accept")
    s:advance(9)
    b.ns.Cancel()
    s:deliver()
    equal(s:status(), "cleared")
    s:advance(9)
    equal(s:status(), "cleared")
    s:advance(1)
    equal(a.ns.Party.GetReport(), nil)
end)

test("unchanged roster updates and repeated replies do not extend the response panel", function()
    local s, a, b = party()
    s:share()
    b.ns.Party.Respond(b.ns.Party.GetInvite().token, "accept")
    local reply = assert(s.packets[1])
    s:deliver()
    s:advance(9)
    a:event("GROUP_ROSTER_UPDATE")
    a:event("CHAT_MSG_ADDON", unpack(reply))
    s:deliver()
    equal(s:status(), "queued")
    s:advance(1)
    equal(a.ns.Party.GetReport(), nil)
end)

test("an unanswered route check releases the panel but keeps the original queue linked", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    local accepted = b.ns.db.queue
    s:advance(119)
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted (checking route)")
    s:advance(1)
    equal(a.ns.Party.GetReport().rows[1].status, "Accepted (no update)")
    s:advance(9)
    assert(a.ns.Party.GetReport())
    s:advance(1)
    equal(a.ns.Party.GetReport(), nil)
    equal(b.ns.db.queue, accepted)
    equal(accepted.pendingVerification, true)
    a.ns.Cancel()
    s:deliver()
    equal(b.ns.db.queue, nil)
end)

test("a route verdict after automatic dismissal reaches chat once and never reopens the panel", function()
    for _, state in ipairs({ 1, 2 }) do
        local s, a, b = stranglethornParty()
        s:share()
        b:respond("accept")
        s:advance(131)
        local messages = a:listen()
        a.dropSends = true -- Force the same verification to arrive twice.
        openDarkshire(s, b, state)
        a.dropSends = false
        s:advance(2)
        equal(#messages, 1)
        assert(said(messages, state == 1 and "was confirmed" or "was not offered"))
        equal(a.ns.Party.GetReport(), nil)
        equal(b.takes, state == 1 and 1 or 0)
    end
end)

test("a complete outage during verification has a finite retry and display budget", function()
    local s, a, b = stranglethornParty()
    s:share()
    b:respond("accept")
    b.dropSends, b.sent = true, {}
    openDarkshire(s, b, 1)
    s:advance(140)
    equal(b.takes, 1)
    equal(b.ns.db.queue, nil)
    equal(#b.sent, 4)
    equal(a.ns.Party.GetReport(), nil)
end)

test("a different member cannot acknowledge the organizer's missing receipt", function()
    local s, a, b, c = fullParty()
    s:share()
    b.ns.Party.Respond(b.ns.Party.GetInvite().token, "accept")
    local acceptance = table.remove(s.packets, 1)
    a:event("CHAT_MSG_ADDON", unpack(acceptance))
    local ack = assert(table.remove(s.packets, 1))
    assert(#ack[2] <= 96 and ack[2]:match("^A:"))
    b:event("CHAT_MSG_ADDON", ack[1], ack[2], "PARTY", "Robin " .. c.surname)
    b.sent = {}
    s:advance(2)
    equal(#b.sent, 1)
    equal(b.sent[1], acceptance[2])
    s:advance(6)
    equal(#b.sent, 1)
end)

print(string.format("%d party invitation tests passed", passed))
