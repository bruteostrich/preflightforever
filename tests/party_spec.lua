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
        if unit(id) then return "Robin", unit(id).surname end
    end
    local function timestamp() return 1800000000 + math.floor(server.now) end
    local env = setmetatable({
        PreflightDB = saved, SlashCmdList = {}, LE_PARTY_CATEGORY_HOME = 1,
        time = timestamp, GetServerTime = timestamp, GetTime = function() return server.now end,
        IsInGroup = function(category) return category ~= 2 and c.peer ~= nil end,
        IsInRaid = function() return server.raid == true end,
        GetNumSubgroupMembers = function() return c.peer and 1 or 0 end,
        UnitNameUnmodified = name, UnitName = name,
        Ambiguate = function(sender) return (sender:gsub("%-Realm$", "")) end,
        GetUnitName = function(id) if unit(id) then return "Robin " .. unit(id).surname end end,
        UnitGUID = function(id) return unit(id) and unit(id).guid end,
        UnitExists = function(id) return unit(id) ~= nil end,
        UnitIsGroupLeader = function(id) return unit(id) == server.leader end,
        IsShiftKeyDown = function() return false end,
        C_Timer = { After = function(delay, fn)
            table.insert(server.timers, { at = server.now + delay, run = fn, owner = c })
        end },
        C_ChatInfo = {
            RegisterAddonMessagePrefix = function(prefix) c.prefix = prefix; return 0 end,
            SendAddonMessage = function(prefix, body, channel)
                equal(prefix, c.prefix)
                equal(channel, "PARTY")
                if c.sendError then return c.sendError end
                table.insert(server.packets, { prefix, body, channel, "Robin " .. c.surname })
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
    function c:start()
        for _, file in ipairs({ "Model.lua", "ZoneConnections.lua", "Party.lua", "Main.lua" }) do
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

local function party()
    local server = { now = 100, timers = {}, packets = {}, extra = {} }
    local a = client(server, "Green", "Player-4400-00A00101")
    local b = client(server, "Blue", "Player-4400-00A00102")
    a.peer, b.peer, server.leader = b, a, a
    a:start()
    b:start()
    function server:deliver()
        local delivered = 0
        while #self.packets > 0 do
            delivered = delivered + 1
            assert(delivered <= 10, "message loop")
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
        b:start()
        return b
    end
    function server:reloadSender()
        local previous = a
        a = client(self, previous.surname, previous.guid, previous.ns.db)
        if self.leader == previous then self.leader = a end
        a.peer, b.peer = b, a
        a:start()
        return a
    end
    return server, a, b
end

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
    d.ns.API.GetPreview = function() error("an out-of-zone invitation should skip the taxi lookup") end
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
    s.packets[1][4] = "Robin Green-Realm"
    s:deliver()
    equal(b.ns.Party.GetInvite().sender, "Robin Green")
    b:respond("accept")
    equal(s:status(), "queued")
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

print(string.format("%d party invitation tests passed", passed))
