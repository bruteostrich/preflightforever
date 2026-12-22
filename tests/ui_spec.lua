-- A strict widget double: unimplemented methods raise errors instead of being
-- silently accepted. These are Frame, Texture, FontString and EditBox methods
-- used by the addon; this exercises construction and callbacks, not rendering.
unpack = unpack or table.unpack
local passed = 0

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function near(actual, expected)
    assert(math.abs(actual - expected) < 0.000001,
        "expected approximately " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, run)
    local ok, err = pcall(run)
    if not ok then error(name .. ": " .. tostring(err), 0) end
    passed = passed + 1
    print("ok - " .. name)
end

local methods = {}
function methods:SetSize(width, height) self.width, self.height = width, height end
function methods:SetWidth(width) self.width = width end
function methods:SetHeight(height) self.height = height end
function methods:GetWidth() return self.width or 0 end
function methods:GetHeight() return self.height or 0 end
function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
function methods:ClearAllPoints() self.points = {} end
function methods:SetAllPoints(relative) self.allPoints = relative or self.parent end
function methods:SetFont(font, size) self.font, self.fontSize = font, size end
function methods:SetJustifyH(value) self.justifyH = value end
function methods:SetJustifyV(value) self.justifyV = value end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetMaxLines(value) self.maxLines = value end
function methods:SetText(value, ...)
    self.text = value
    if self.kind == "Tooltip" then self.lines = {}; self.textColor = { ... } end
    if self.kind == "EditBox" and self.scripts.OnTextChanged then
        self.scripts.OnTextChanged(self, false)
    end
end
function methods:GetText() return self.text or "" end
function methods:SetBackdrop(value) self.backdrop = value end
function methods:SetBackdropColor(...) self.backdropColor = { ... } end
function methods:SetBackdropBorderColor(...) self.borderColor = { ... } end
function methods:SetTexture(value, horizontalWrap, verticalWrap, filter)
    self.texture, self.filter = value, filter
    self.textureAssignments = (self.textureAssignments or 0) + 1
end
function methods:SetAtlas(value) self.atlas = value end
function methods:SetRotation(radians) self.rotation = radians end
function methods:SetHorizTile(value) self.horizontalTile = value end
function methods:SetVertTile(value) self.verticalTile = value end
function methods:IsObjectLoaded() return self.loaded ~= false end
function methods:SetColorTexture(...) self.colorTexture = { ... } end
function methods:SetThickness(value) self.thickness = value end
function methods:SetStartPoint(...) self.startPoint = { ... } end
function methods:SetEndPoint(...) self.endPoint = { ... } end
function methods:SetVertexColor(...) self.vertexColor = { ... } end
function methods:SetTexCoord(...) self.texCoord = { ... } end
function methods:SetHighlightTexture(texture, blend) self.highlight = { texture, blend } end
function methods:SetFrameLevel(value) self.frameLevel = value end
function methods:GetFrameLevel() return self.frameLevel or 1 end
function methods:SetFrameStrata(value) self.strata = value end
function methods:SetScale(value) self.scale = value end
function methods:GetScale() return self.scale or 1 end
function methods:SetResizable(value) self.resizable = value end
function methods:SetResizeBounds(...) self.resizeBounds = { ... } end
function methods:StartSizing(point) self.sizing = point end
function methods:SetNormalTexture(value) self.normalTexture = value end
function methods:RegisterEvent(value) self.events = self.events or {}; self.events[value] = true end
function methods:SetAlpha(value) self.alpha = value end
function methods:GetEffectiveScale()
    return (self.scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1)
end
function methods:GetCenter()
    if self.centerX then return self.centerX, self.centerY end
    local point = self.points[#self.points]
    if point and point[1] == "CENTER" and type(point[2]) == "table" then
        local x, y = point[2]:GetCenter()
        local ratio = point[2]:GetEffectiveScale() / self:GetEffectiveScale()
        return x * ratio + (point[4] or 0), y * ratio + (point[5] or 0)
    end
    return self:GetWidth() / 2, self:GetHeight() / 2
end
function methods:SetMovable(value) self.movable = value end
function methods:SetClampedToScreen(value) self.clamped = value end
function methods:EnableMouse(value) self.mouseEnabled = value end
function methods:SetMotionScriptsWhileDisabled(value) self.motionWhileDisabled = value end
function methods:RegisterForDrag(...) self.dragButtons = { ... } end
function methods:RegisterForClicks(...) self.clickButtons = { ... } end
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving, self.sizing = false, nil end
function methods:SetScript(event, handler)
    assert(handler == nil or type(handler) == "function", "invalid script handler for " .. event)
    self.scripts[event] = handler
end
function methods:Show()
    self.shown = true
    self.showCount = (self.showCount or 0) + 1
end
function methods:Hide()
    local wasShown = self.shown
    self.shown = false
    self.hideCount = (self.hideCount or 0) + 1
    if wasShown and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetShown(value) if value then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:SetEnabled(value) self.enabled = not not value end
function methods:IsEnabled() return self.enabled end
function methods:SetChecked(value) self.checked = not not value end
function methods:GetChecked() return self.checked end
function methods:SetAutoFocus(value) self.autoFocus = value end
function methods:SetMaxLetters(value) self.maxLetters = value end
function methods:ClearFocus() self.focused = false end
function methods:SetScrollChild(value) self.scrollChild = value end
function methods:GetVerticalScroll() return self.verticalScroll or 0 end
function methods:SetVerticalScroll(value) self.verticalScroll = value end
function methods:SetOwner(owner, anchor) self.owner, self.anchor = owner, anchor end
function methods:AddLine(text, ...) self.lines[#self.lines + 1] = { text, ... } end

local function harness(options)
    options = options or {}
    local h = { widgets = {}, names = {}, messages = {}, queued = {}, refreshCount = 0, departCount = 0 }
    local function widget(kind, name, parent, template)
        local item = setmetatable({ kind = kind, objectName = name, parent = parent, template = template,
            scripts = {}, points = {}, lines = {}, children = {}, shown = true, enabled = true }, { __index = methods })
        h.widgets[#h.widgets + 1] = item
        if parent then parent.children[#parent.children + 1] = item end
        if name then h.names[name] = item; _G[name] = item end
        function item:CreateTexture(regionName, layer, templateName, subLevel)
            local region = widget("Texture", regionName, self)
            region.layer, region.subLevel = layer, subLevel
            return region
        end
        function item:CreateLine(regionName, layer)
            local region = widget("Line", regionName, self)
            region.layer = layer
            return region
        end
        function item:CreateFontString(regionName, layer, font)
            local region = widget("FontString", regionName, self, font)
            region.layer = layer
            return region
        end
        return item
    end
    CreateFrame = widget
    UIParent = widget("Frame", "UIParent")
    UIParent:SetSize(1920, 1080)
    UIParent.centerX, UIParent.centerY = 960, 540
    GetPhysicalScreenSize = function() return h.physicalWidth or 1920, h.physicalHeight or 1080 end
    GameTooltip = widget("Tooltip", "GameTooltip")
    GetCoinTextureString = function(copper) return "coins:" .. copper end
    STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
    UISpecialFrames = {}
    h.layer = { layerWidth = 1000, layerHeight = 650, tileWidth = 256, tileHeight = 256 }
    h.textures = {}
    for i = 1, 12 do h.textures[i] = 1000 + i end
    C_Texture = not options.noAtlas and { GetAtlasInfo = function(name)
        if name == "UI-WorldMapArrow" then return { width = 32, height = 32 } end
    end } or nil
    C_Map = {
        GetMapArtLayers = function(mapID)
            h.artMapID = mapID
            return h.layers or (h.layer and { h.layer } or nil)
        end,
        GetMapArtLayerTextures = function(mapID, index)
            h.textureMapID = mapID
            return h.texturesByLayer and h.texturesByLayer[index] or h.textures
        end,
        GetMapArtBackgroundAtlas = function() return h.backgroundAtlas or "AdventureMap_TileBg" end,
    }
    local ns = { db = { maps = {}, learned = {}, autoDepart = true } }
    h.ns = ns
    h.context = { inCombat = false, onTaxi = false, dead = false, money = 500 }
    h.speedFactor, h.lookupCalls = 1, 0
    ns.API = { Context = function() return h.context end,
        GetFlightSpeedFactor = function() return h.speedFactor end,
        Facing = function() return h.facing end }
    assert(loadfile("Timings.lua"))("PreflightForever", ns)
    ns.Timings.Lookup = function(faction, mapID, sourceID, destinationID, route)
        h.lookupCalls = h.lookupCalls + 1
        h.lookupArgs = { faction, mapID, sourceID, destinationID, route }
        return h.databaseDuration, h.databaseSource
    end
    assert(loadfile("Model.lua"))("PreflightForever", ns)
    assert(loadfile("Layout.lua"))("PreflightForever", ns)
    ns.Print = function(message) h.messages[#h.messages + 1] = message end
    ns.Refresh = function()
        h.refreshCount = h.refreshCount + 1
        ns.UI.Render(ns.preview, ns.origin, ns.distance, h.reason)
    end
    ns.Queue = function(node)
        h.queued[#h.queued + 1] = node.id
        if not ns.Model.CanPlan(ns.origin, node) then return end
        ns.db.queue = ns.Model.NewQueue(ns.origin, node, ns.preview.mapID, 100)
        ns.Refresh()
    end
    ns.Cancel = function() ns.db.queue = nil; ns.Refresh() end
    ns.Depart = function() h.departCount = h.departCount + 1 end
    ns.Toggle = function() ns.UI.Toggle() end
    assert(loadfile("UI.lua"))("PreflightForever", ns)
    assert(loadfile("PartyUI.lua"))("PreflightForever", ns)
    ns.UI.Init()
    h.window, h.launcher, h.details = h.names.PreflightPlanner, h.names.PreflightButton, h.names.PreflightDetails
    function h:find(predicate)
        local found = {}
        for _, item in ipairs(self.widgets) do
            if predicate(item) then found[#found + 1] = item end
        end
        return found
    end
    function h:one(predicate)
        local found = self:find(predicate)
        equal(#found, 1)
        return found[1]
    end
    function h:hasText(text)
        local found = self:find(function(item) return item.text == text and item.shown end)
        return #found > 0
    end
    function h:rows()
        return self:find(function(item) return item.kind == "Button" and item.state and item.shown end)
    end
    function h:pins()
        return self:find(function(item) return item.kind == "Button" and item.node and item.icon and item.shown end)
    end
    function h:routeLines()
        return self:find(function(item) return item.kind == "Line" and item.shown end)
    end
    function h:footerHas(text)
        for _, key in ipairs({ "title", "time", "route", "note" }) do
            local label = h.details[key]
            if label and label:GetText():find(text, 1, true) then return true end
        end
        return false
    end
    function h:tooltipHas(text)
        for _, line in ipairs(GameTooltip.lines) do
            if type(line[1]) == "string" and line[1]:find(text, 1, true) then return true end
        end
        return false
    end
    function h:nativeMap()
        self.layer = { layerWidth = 512, layerHeight = 512, tileWidth = 512, tileHeight = 512 }
        self.textures = { 8033753 }
        self.ns.TaxiMap = {
            GetDescriptor = function(mapID)
                equal(mapID, 1415)
                return { mapID = 1463, fileID = 8033753, size = 512 }
            end,
            Project = function(mapID, point)
                equal(mapID, 1415)
                if point.noProjection then return nil end
                return 0.1 + point.x * 0.7, 0.05 + point.y * 0.8
            end,
        }
    end
    function h:idleFooter()
        equal(self.details.title:GetText(), "ROUTE PREVIEW")
        equal(self.details.time:GetText(), "")
        equal(self.details.route:GetText(), "Hover a destination to preview its route and travel time.")
    end
    function h:button(text)
        return self:one(function(item) return item.kind == "Button" and item.text == text end)
    end
    function h:click(item, mouse)
        if item.enabled and item.scripts.OnClick then item.scripts.OnClick(item, mouse or "LeftButton") end
    end
    function h:render()
        self.ns.Refresh()
    end
    function h:preview(known)
        ns.preview = {
            mapID = 1415, mapName = "Eastern Kingdoms", faction = 2,
            player = { x = 0.21, y = 0.22, instanceID = 0, worldX = 1, worldY = 1 },
            nodes = {
                { id = 10, name = "Origin", x = 0.2, y = 0.2, faction = 2, instanceID = 0, worldX = 0, worldY = 0 },
                { id = 20, name = "Centerville", x = 0.8, y = 0.8, faction = 2, instanceID = 0, worldX = 100, worldY = 100 },
                { id = 30, name = "Northwatch", x = 0.4, y = 0.1, faction = 0, instanceID = 0, worldX = 50, worldY = 80 },
            },
        }
        if known ~= false then
            for _, node in ipairs(ns.preview.nodes) do
                node.learned, ns.db.learned[node.id] = true, true
            end
        end
        ns.origin, ns.distance = ns.Model.FindNearest(ns.preview.nodes, ns.preview.player, 2)
        self:render()
    end
    function h:recordRoute(seconds)
        local nodes = ns.preview.nodes
        ns.Model.RecordSnapshot(ns.db, { mapID = 1415, sourceID = 10, nodes = {
            { id = 10, name = "Origin", state = "CURRENT" },
            { id = 30, name = "Northwatch", state = "REACHABLE" },
            { id = 20, name = "Centerville", state = "REACHABLE", route = {
                key = "10:30:20", points = { nodes[1], nodes[3], nodes[2] },
            } },
        } }, 100)
        if seconds then ns.Model.RecordDuration(ns.db, 1415, 10, 20, "10:30:20", seconds, 1) end
    end
    return h
end

test("UI constructs with valid callbacks and an initially hidden planner", function()
    local h = harness()
    equal(h.window:IsShown(), false)
    equal(h.launcher:IsShown(), true)
    equal(UISpecialFrames[1], "PreflightPlanner")
    assert(h.launcher.scripts.OnClick)
    assert(h.window.scripts.OnUpdate)
    equal(h.launcher.movable, true)
    equal(h.launcher.clamped, true)
end)

test("unavailable preview shows a useful state and disables departure", function()
    local h = harness()
    h.reason = "Move outdoors to locate your flight master."
    h:render()
    assert(h:hasText(h.reason))
    assert(h:hasText("Closest flight master unavailable"))
    equal(h:button("Depart now"):IsEnabled(), false)
    equal(h:button("Clear queue"):IsEnabled(), false)
    equal(#h:rows(), 0)
end)

test("missing discovery data leaves points red and explains how to refresh it", function()
    local h = harness()
    h:preview(false)
    h.ns.preview.needsFlightSync = true
    h:render()
    equal(#h:pins(), 3)
    equal(#h:rows(), 0)
    -- The closest point is still the departure (green); nothing else is selectable.
    equal(h.ns.origin, h.ns.preview.nodes[1])
    for _, pin in ipairs(h:pins()) do
        equal(pin:IsEnabled(), false)
        equal(pin.motionWhileDisabled, true)
        local isOrigin = pin.node == h.ns.origin
        equal(pin.icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-" .. (isOrigin and "Green" or "Red"))
        h:click(pin)
        pin.scripts.OnClick(pin)
    end
    equal(#h.queued, 0)
    equal(h.ns.db.queue, nil)
    assert(h:hasText("Open a flight master's map to refresh unavailable discovery data."))
    assert(h:hasText("Closest: Origin (undiscovered)  ~1 yd"))
    assert(h:hasText("EASTERN KINGDOMS"))
end)

test("confirmed preview destinations are selectable before Preflight Forever visits a native map", function()
    local h = harness()
    h:preview()
    h.ns.db.learned, h.ns.db.observed = {}, {}
    h.ns.preview.needsFlightSync = false
    h:render()
    equal(#h:rows(), 2)
    equal(h.ns.origin.id, 10)
    equal(h:rows()[1]:IsEnabled(), true)
    h:click(h:rows()[1])
    equal(h.ns.db.queue.destinationID, 20)
    assert(not h:hasText("Flight discovery data is unavailable"))
end)

test("unverified remote points stay red and disabled with honest footer text", function()
    local h = harness()
    h:preview()
    local node = h.ns.preview.nodes[3]
    node.learned, node.locked, node.unverified = false, true, true
    h:render()
    local pin = h:one(function(item) return item.kind == "Button" and item.icon and item.node == node end)
    equal(pin:IsEnabled(), false)
    equal(pin.icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Red")
    equal(#h:rows(), 1)
    pin.scripts.OnEnter(pin)
    assert(h:footerHas("Unverified flight point"))
    assert(h:footerHas("The remote API cannot confirm this point. Open a flight master's normal map to verify your known destinations."))
    equal(h.lookupCalls, 0)
    pin.scripts.OnClick(pin)
    equal(#h.queued, 0)
end)

test("an API-reported all-unknown map does not claim synchronization is required", function()
    local h = harness()
    h:preview(false)
    h.ns.preview.needsFlightSync = false
    for _, node in ipairs(h.ns.preview.nodes) do node.learned, node.locked = false, true end
    h:render()
    equal(#h:rows(), 0)
    equal(h.ns.origin, h.ns.preview.nodes[1])
    assert(h:hasText("Closest: Origin (undiscovered)  ~1 yd"))
    assert(h:hasText("No known destinations available here."))
    assert(not h:hasText("Open a flight master's map to refresh unavailable discovery data."))
    for _, pin in ipairs(h:pins()) do
        equal(pin:IsEnabled(), false)
        equal(pin.icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-" .. (pin.node == h.ns.origin and "Green" or "Red"))
    end
end)

test("learned routes and undiscovered points get distinct labels", function()
    local h = harness()
    h:preview()
    h.ns.db.maps[1415] = { origins = { [10] = { reachable = { [20] = true } } } }
    h.ns.preview.nodes[3].locked = true
    h:render()
    local rows = h:rows()
    equal(#rows, 1)
    equal(rows[1].node.id, 20)
    equal(rows[1].state.text, "Route seen at this flight master")
    local pin = h:one(function(item) return item.kind == "Button" and item.node and item.icon and item.node.id == 30 end)
    equal(pin:IsEnabled(), false)
    equal(pin.icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Red")
    h:click(pin)
    pin.scripts.OnClick(pin)
    equal(#h.queued, 0)
    pin.scripts.OnEnter(pin)
    assert(h:footerHas("Unknown flight point"))
    equal(h.ns.db.queue, nil)
end)

test("malformed cached route observations retain confirmed known labels", function()
    local h = harness()
    h:preview()
    for _, map in ipairs({ "invalid", { origins = false }, { origins = { [10] = "invalid" } },
        { origins = { [10] = {} } }, { origins = { [10] = { reachable = true } } } }) do
        h.ns.db.maps[1415] = map
        h:render()
        equal(h:rows()[1].state.text, "Known destination")
    end
end)

test("map pins and destination rows queue their own stable destination", function()
    local h = harness()
    h:preview()
    h:click(h:rows()[1])
    equal(h.ns.db.queue.destinationID, 20)
    equal(h.launcher.queued:IsShown(), true)
    equal(h:button("Clear queue"):IsEnabled(), true)
    local target = h:one(function(item) return item.kind == "Button" and item.node
        and item.node.id == 30 and item.icon and item.shown end)
    h:click(target)
    equal(h.ns.db.queue.destinationID, 30)
    equal(target.width, 23)
    equal(h:button("Depart now"):IsEnabled(), false)
end)

local function partyHarness()
    local h = harness()
    h.grouped, h.shares, h.now = true, 0, 100
    GetTime = function() return h.now end
    h.ns.Party = {
        IsGrouped = function() return h.grouped end,
        InGroup = function() return h.grouped or h.raid == true end,
        Share = function() h.shares = h.shares + 1 end,
        GetInvite = function() return h.invite end,
        GetReport = function() return h.report end,
        GetChange = function() return h.change end,
        RespondChange = function(token, action)
            h.changeToken, h.changeAction, h.change = token, action, nil
            h.ns.UI.UpdateParty()
        end,
        Respond = function(token, action)
            h.token, h.action, h.invite = token, action, nil
            h.ns.UI.UpdateParty()
        end,
        DismissReport = function() h.report = nil; h.ns.UI.UpdateParty() end,
    }
    return h
end

test("Queue Party shares only on explicit click and makes room in the queue row", function()
    local h = partyHarness()
    h:preview()
    local share = h:button("Queue Party")
    equal(share:IsShown(), false)
    h:click(h:rows()[1])
    equal(h.shares, 0)
    equal(share:IsShown(), true)
    equal(share:IsEnabled(), true)
    h:click(share)
    equal(h.shares, 1)
    h.ns.db.windowSize = { width = 400, height = 320 }
    h.ns.db.textScale, h.ns.db.uiScale = 1.5, 2
    h.ns.UI.ApplySettings()
    local info = h.ns.UI.GetLayoutDiagnostics()
    local label = h:one(function(item) return item.kind == "FontString" and item:GetText():match("^QUEUED ") end)
    assert(label.points[1][4] + label:GetWidth() < share.points[1][4])
    assert(share.points[1][4] + share:GetWidth() <= info.width - info.padding)
    assert(-share.points[1][5] > info.detailsY + info.detailsHeight)
    assert(-share.points[1][5] + share:GetHeight() < info.controlsY)
    h.grouped = false
    h.ns.UI.UpdateParty()
    equal(share:IsShown(), false)
    near(label:GetWidth(), info.width - 2 * info.padding)
    h.grouped = true
    h.ns.attempt = {}
    h.ns.UI.UpdateParty()
    equal(share:IsEnabled(), false)
    h.ns.Cancel()
    equal(share:IsShown(), false)
end)

test("clear tooltips explain whether clearing also affects the party", function()
    local h = partyHarness()
    h:preview()
    h:click(h:rows()[1])
    local clear = h:button("Clear queue")
    h.ns.db.queue.partyShare = "123"
    for _, item in ipairs({ clear, h.launcher }) do
        item.scripts.OnEnter(item)
        assert(h:tooltipHas("Also clears this flight for party members"))
        item.scripts.OnLeave(item)
    end
    h.ns.db.queue.partyShare, h.ns.db.queue.partyAccepted = nil, "123"
    clear.scripts.OnEnter(clear)
    assert(h:tooltipHas("Only clears your flight"))
    clear.scripts.OnLeave(clear)
end)

test("the accepted party flight labels its departure in the header and on hover", function()
    local h = partyHarness()
    h:preview()
    h.ns.preview.departureInfo, h.ns.distance = { mode = "party-flight" }, nil
    h:render()
    assert(h:hasText("Party departure: Origin"))
    local pin = h:one(function(item) return item.kind == "Button" and item.node == h.ns.origin and item.icon end)
    pin.scripts.OnEnter(pin)
    equal(h.details.time:GetText(), "Party departure")
end)

test("party invites show the exact flight, time, replacement warning and four distinct actions", function()
    local h = partyHarness()
    for text, action in pairs({ Accept = "accept", Decline = "decline", ["Trust for Party"] = "party", ["Always Trust"] = "always" }) do
        h.invite = { token = text, sender = "Traveler", sourceName = "Ironforge", destinationName = "Southshore",
            expires = h.now + 30, seconds = 264.5, replace = true }
        h.ns.UI.UpdateParty()
        local dialog = h.names.PreflightPartyInvite
        equal(h.window:IsShown(), false)
        equal(dialog:IsShown(), true)
        equal(dialog.parent, UIParent)
        equal(dialog.timer:GetText(), "30s")
        h.now = h.now + 5
        dialog.scripts.OnUpdate(dialog, 5)
        equal(dialog.timer:GetText(), "25s")
        assert(dialog.sender:GetText():find("Traveler"))
        equal(dialog.source:GetText(), "From: Ironforge")
        equal(dialog.destination:GetText(), "To: Southshore")
        assert(dialog.notice:GetText():find("4:25") and dialog.notice:GetText():find("replaces"))
        assert(h:hasText("The sender can clear this flight. If either of you leaves the party, it clears unless you keep it."))
        local button = h:button(text)
        button.scripts.OnMouseDown(button)
        h:click(button)
        equal(h.token, text)
        equal(h.action, action)
        equal(dialog:IsShown(), false)
    end
end)

test("a change to a shared route shows both flights and three explicit choices above the planner", function()
    local h = partyHarness()
    h:preview()
    h:click(h:rows()[1])
    h.ns.UI.Show()
    h.report = { sourceName = "Ironforge", destinationName = "Southshore", rows = {} }
    h.ns.UI.UpdateParty()
    local report = h.names.PreflightPartyReport
    for caption, action in pairs({ ["Update party"] = "update", ["Just me"] = "personal", Cancel = "cancel" }) do
        local token = {}
        h.change = { kind = "replace", token = token, oldSourceName = "Ironforge", oldDestinationName = "Southshore",
            sourceName = "Stormwind", destinationName = "Southshore" }
        h.ns.UI.UpdateParty()
        local dialog = h.names.PreflightPartyReplace
        equal(dialog:IsShown(), true)
        equal(dialog.parent, UIParent)
        equal(dialog.strata, "DIALOG")
        equal(h:button("Queue Party"):IsEnabled(), false)
        equal(report:IsShown(), false)
        equal(dialog.previous:GetText(), "Shared: Ironforge > Southshore")
        equal(dialog.route:GetText(), "New: Stormwind > Southshore")
        local button = h:button(caption)
        button.scripts.OnMouseDown(button)
        h:click(button)
        equal(h.changeToken, token)
        equal(h.changeAction, action)
        equal(dialog:IsShown(), false)
        equal(report:IsShown(), true)
        equal(h:button("Queue Party"):IsEnabled(), true)
    end
end)

test("a cleared party flight can be kept or dismissed with the planner closed", function()
    local h = partyHarness()
    h.grouped = false
    h.ns.db.uiScale, h.ns.db.textScale = 1.25, 1.5
    h.ns.UI.ApplySettings()
    for caption, action in pairs({ ["Keep flight"] = "keep", Dismiss = "clear" }) do
        local token = {}
        h.change = { kind = "left", token = token, sourceName = "Darkshire", destinationName = "Stormwind",
            expires = h.now + 30 }
        h.ns.UI.UpdateParty()
        local dialog = h.names.PreflightPartyLeft
        equal(h.window:IsShown(), false)
        equal(dialog:IsShown(), true)
        equal(dialog.parent, UIParent)
        near(dialog:GetScale(), 1.25 * 1.5)
        equal(dialog.route:GetText(), "Darkshire > Stormwind")
        equal(dialog.timer:GetText(), "30s")
        h.now = h.now + 7
        dialog.scripts.OnUpdate(dialog, 7)
        equal(dialog.timer:GetText(), "23s")
        local button = h:button(caption)
        button.scripts.OnMouseDown(button)
        h:click(button)
        equal(h.changeToken, token)
        equal(h.changeAction, action)
        equal(dialog:IsShown(), false)
    end
end)

test("changing or expiring a party decision during a click cannot apply the stale choice", function()
    local h = partyHarness()
    h.change = { kind = "replace", token = {}, oldSourceName = "Ironforge", oldDestinationName = "Southshore",
        sourceName = "Ironforge", destinationName = "Stormwind" }
    h.ns.UI.UpdateParty()
    local update = h:button("Update party")
    update.scripts.OnMouseDown(update)
    h.change.token, h.change.destinationName = {}, "Darkshire"
    h.ns.UI.UpdateParty()
    h:click(update)
    equal(h.changeToken, nil)
    equal(h.names.PreflightPartyReplace.route:GetText(), "New: Ironforge > Darkshire")
    h.change = { kind = "left", token = {}, sourceName = "Ironforge", destinationName = "Southshore", expires = 130 }
    h.ns.UI.UpdateParty()
    equal(h.names.PreflightPartyReplace:IsShown(), false)
    local keep = h:button("Keep flight")
    keep.scripts.OnMouseDown(keep)
    h.now, h.change = 130, nil
    h.ns.UI.UpdateParty()
    h:click(keep)
    equal(h.changeToken, nil)
    equal(h.names.PreflightPartyLeft:IsShown(), false)
end)

test("unverified invites explain the flight master check without hiding the replacement warning", function()
    local h = partyHarness()
    h.invite = { token = "first", sender = "Traveler", sourceName = "Darkshire, Duskwood",
        destinationName = "Stormwind", expires = 130, replace = true, seconds = 251, pendingVerification = true }
    h.ns.UI.UpdateParty()
    local dialog = h.names.PreflightPartyInvite
    equal(dialog.verification:IsShown(), true)
    assert(dialog.verification:GetText():find("verify this route at the flight master"))
    assert(dialog.notice:GetText():find("replaces") and dialog.notice:GetText():find("4:11"))
    local verifyTop = -dialog.verification.points[1][3]
    assert(verifyTop >= -dialog.notice.points[1][3] + dialog.notice:GetHeight())
    assert(verifyTop + dialog.verification:GetHeight() < -h:button("Accept").points[1][3])
    h.invite.pendingVerification = nil
    h.ns.UI.UpdateParty()
    equal(dialog.verification:IsShown(), false)
end)

test("unverified party queues stay red and unavailable for personal selection or sharing", function()
    local h = partyHarness()
    h:preview(false)
    local node = h.ns.preview.nodes[2]
    node.unverified, node.locked = true, true
    local queue = h.ns.Model.NewQueue(h.ns.origin, node, h.ns.preview.mapID, 100)
    queue.partyFlight, queue.pendingVerification = true, true
    h.ns.db.queue = queue
    h:render()
    assert(h:hasText("QUEUED (unverified)  Origin  >  Centerville"))
    local share = h:button("Queue Party")
    equal(share:IsShown(), false)
    equal(share:IsEnabled(), false)
    h:click(share)
    equal(h.shares, 0)
    equal(#h:rows(), 0)
    local pin = h:one(function(item) return item.node == node and item.icon end)
    equal(pin.icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Red")
    equal(pin:IsEnabled(), false)
    h:click(pin)
    equal(#h.queued, 0)
    h.launcher.scripts.OnEnter(h.launcher)
    assert(h:tooltipHas("at the flight master before takeoff"))
    queue.pendingVerification, node.unverified, node.locked, node.learned = nil, nil, false, true
    h:render()
    assert(h:hasText("QUEUED  Origin  >  Centerville"))
    equal(share:IsShown(), true)
    equal(pin:IsEnabled(), true)
end)

test("replacing an invitation during a click cannot grant trust to a different player", function()
    local h = partyHarness()
    h.invite = { token = "first", sender = "Player", sourceName = "Ironforge", destinationName = "Southshore", expires = 130 }
    h.ns.UI.UpdateParty()
    local button = h:button("Always Trust")
    button.scripts.OnMouseDown(button)
    h.invite.token, h.invite.sender = "second", "Other"
    h.ns.UI.UpdateParty()
    h:click(button)
    equal(h.token, nil)
    equal(h.names.PreflightPartyInvite:IsShown(), true)
end)

test("party responses stay readable after closing the planner and yield to an incoming request", function()
    local h = partyHarness()
    h.ns.UI.Show()
    h.report = { sourceName = "Ironforge", destinationName = "Southshore", expires = 130,
        rows = { { name = "Traveler", status = "Awaiting reply", code = "waiting" },
            { name = "Buddy", status = "Out of zone", code = "zone" } } }
    h.ns.UI.UpdateParty()
    h.ns.UI.Hide()
    local report = h.names.PreflightPartyReport
    equal(report:IsShown(), true)
    equal(report.parent, UIParent)
    equal(report.rows[1].status:GetText(), "Awaiting reply")
    equal(report.rows[2].name:GetText(), "Buddy")
    equal(report.rows[3].name:IsShown(), false)
    h.report.rows[1].status, h.report.rows[1].code = "Queued", "queued"
    h.ns.UI.UpdateParty()
    equal(report.rows[1].status:GetText(), "Queued")
    h.invite = { token = "new", sender = "Buddy", sourceName = "Ironforge", destinationName = "Goldshire", expires = 130 }
    h.ns.UI.UpdateParty()
    equal(report:IsShown(), false)
    h.invite = nil
    h.ns.UI.UpdateParty()
    equal(report:IsShown(), true)
    h:click(h:one(function(item) return item.parent == report and item.template == "UIPanelCloseButton" end))
    equal(report:IsShown(), false)
end)

test("map tiles preserve aspect ratio and crop partial final tiles", function()
    local h = harness()
    h:preview()
    local tiles = h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" and item.shown end)
    equal(#tiles, 12)
    local last = tiles[12]
    equal(last.texture, 1012)
    near(last.parent.width, h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(last.parent.height, (h.ns.UI.GetLayoutDiagnostics().mapBoxSize * 0.65))
    near(last.width, 232 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize / 1000))
    near(last.height, 138 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize / 1000))
    near(last.texCoord[2], 232 / 256)
    near(last.texCoord[4], 138 / 256)
    near(last.points[1][4], 768 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize / 1000))
    near(last.points[1][5], -512 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize / 1000))
end)

test("map art draws above the dark panel with the native map background underneath", function()
    local h = harness()
    h.backgroundAtlas = "ContinentBackground"
    h:preview()
    local background = h:one(function(item) return item.atlas == "ContinentBackground" end)
    equal(background.layer, "BACKGROUND")
    equal(background.subLevel, 1)
    equal(background.horizontalTile, true)
    equal(background.verticalTile, true)
    equal(background.shown, true)
    local art = h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" end)
    equal(#art, 12)
    for _, tile in ipairs(art) do
        equal(tile.layer, "ARTWORK")
        equal(tile.filter, "TRILINEAR")
        near(tile.vertexColor[1], 1)
    end
end)

test("missing middle tiles cannot leave a partially black map", function()
    local h = harness()
    h.textures[6] = nil
    h:preview()
    equal(#h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" and item.shown end), 0)
    equal(#h:pins(), 0)
    equal(#h:rows(), 2)
    assert(h:hasText("Map art unavailable; choose a destination from the list."))
end)

test("a complete alternate art layer replaces an incomplete first layer", function()
    local h = harness()
    h.layers = { h.layer, { layerWidth = 1000, layerHeight = 650, tileWidth = 512, tileHeight = 512 } }
    h.texturesByLayer = { { 1001 }, { 2001, 2002, 2003, 2004 } }
    h:preview()
    local art = h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" and item.shown end)
    equal(#art, 4)
    equal(art[4].texture, 2004)
    near(art[4].points[1][4], 512 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize / 1000))
    near(art[4].texCoord[2], 488 / 512)
    near(art[4].texCoord[4], 138 / 512)
    equal(#h:pins(), 3)
end)

test("periodic updates do not reset map texture streaming", function()
    local h = harness()
    h:preview()
    local art = h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" end)
    h:render()
    h:render()
    for _, tile in ipairs(art) do equal(tile.textureAssignments, 1) end
    h.textures[2] = 3030
    h:render()
    equal(art[2].textureAssignments, 2)
    equal(art[2].texture, 3030)
    equal(art[1].textureAssignments, 1)
end)

test("streaming map textures show loading instead of black holes and refresh when ready", function()
    local h = harness()
    h:preview()
    local art = h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" end)
    art[5].loaded = false
    h:render()
    for _, tile in ipairs(art) do equal(tile.shown, true); equal(tile.alpha, 0) end
    equal(#h:pins(), 0)
    equal(#h:rows(), 2)
    assert(h:hasText("Map textures are loading; you can still use the destination list."))
    art[5].loaded = true
    h.window.scripts.OnUpdate(h.window, 0.11)
    for _, tile in ipairs(art) do equal(tile.shown, true); equal(tile.alpha, 1); equal(tile.textureAssignments, 1) end
    equal(#h:pins(), 3)
end)

test("map diagnostics report actual art completeness and loading state without mutable aliases", function()
    local h = harness()
    h:preview()
    local info = h.ns.UI.GetMapDiagnostics()
    equal(info.mapID, 1415)
    equal(info.mode, "ready")
    equal(info.textureCount, 12)
    equal(info.expectedTextures, 12)
    equal(info.loadedTextures, 12)
    equal(info.backgroundAtlas, "AdventureMap_TileBg")
    info.mode = "overwritten"
    equal(h.ns.UI.GetMapDiagnostics().mode, "ready")
    h.textures[7] = nil
    h:render()
    info = h.ns.UI.GetMapDiagnostics()
    equal(info.mode, "unavailable")
    equal(info.textureCount, 11)
    equal(info.expectedTextures, 12)
    assert(info.reason)
    h.textures[7] = 1007
    local art = h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number" end)
    art[1].loaded = false
    h:render()
    info = h.ns.UI.GetMapDiagnostics()
    equal(info.mode, "loading")
    equal(info.loadedTextures, 11)
    equal(info.textureCount, 12)
    h.ns.preview = nil
    h.reason = "Player map is unavailable."
    h:render()
    info = h.ns.UI.GetMapDiagnostics()
    equal(info.mapID, nil)
    equal(info.mode, "unavailable")
    equal(info.textureCount, 0)
    equal(info.expectedTextures, 0)
    equal(info.loadedTextures, 0)
    equal(info.backgroundAtlas, nil)
    equal(info.reason, h.reason)
    local refreshes = h.refreshCount
    h.window.scripts.OnUpdate(h.window, 0.2)
    equal(h.refreshCount, refreshes)
end)

test("missing map art preserves destination list selection", function()
    local h = harness()
    h:preview()
    h.layer = nil
    h:render()
    equal(#h:pins(), 0)
    equal(#h:rows(), 2)
    assert(h:hasText("Map art unavailable; choose a destination from the list."))
    h:click(h:rows()[1])
    equal(h.ns.db.queue.destinationID, 20)
end)

test("empty texture results show the missing-art fallback", function()
    local h = harness()
    h:preview()
    h.textures = {}
    h:render()
    equal(#h:rows(), 2)
    assert(h:hasText("Map art unavailable; choose a destination from the list."))
end)

test("search filters destination rows without treating input as a Lua pattern", function()
    local h = harness()
    h:preview()
    local search = h:one(function(item) return item.kind == "EditBox" end)
    search:SetText("CENTER")
    equal(#h:rows(), 1)
    equal(h:rows()[1].node.id, 20)
    equal(#h:pins(), 3)
    search:SetText("[")
    equal(#h:rows(), 0)
    search:SetText("")
    equal(#h:rows(), 2)
    assert(h:hasText("Search destinations"))
    search.focused = true
    search.scripts.OnEscapePressed(search)
    equal(search.focused, false)
end)

test("search clamps the scroll position after the list shrinks", function()
    local h = harness()
    h:preview()
    local search = h:one(function(item) return item.kind == "EditBox" end)
    local scroll = h:one(function(item) return item.kind == "ScrollFrame" end)
    scroll:SetVerticalScroll(400)
    search:SetText("center")
    equal(scroll:GetVerticalScroll(), 0)
end)

test("manual departure is enabled only at the queued source with a valid fare", function()
    local h = harness()
    h:preview()
    h:click(h:rows()[1])
    local depart = h:button("Depart now")
    equal(depart:IsEnabled(), false)
    h.ns.taxiOpen = true
    h.ns.live = { mapID = 1415, sourceID = 99, nodes = {
        { id = 20, slot = 7, state = "REACHABLE", cost = 100 },
    } }
    h:render()
    equal(depart:IsEnabled(), false)
    h.ns.live.sourceID = 10
    h:render()
    equal(depart:IsEnabled(), true)
    h:click(depart)
    equal(h.departCount, 1)
    h.context.money = 99
    h:render()
    equal(depart:IsEnabled(), false)
    h.context.money = 500
    h.ns.attempt = {}
    h:render()
    equal(depart:IsEnabled(), false)
end)

test("launcher toggles the planner, dragging suppresses click, and right-click clears", function()
    local h = harness()
    h:preview()
    h:click(h.launcher)
    equal(h.window:IsShown(), true)
    h:click(h.launcher)
    equal(h.window:IsShown(), false)
    h.launcher.scripts.OnMouseDown(h.launcher)
    h.launcher.scripts.OnDragStart(h.launcher)
    h.launcher.centerX, h.launcher.centerY = 1000, 600
    h.launcher.scripts.OnDragStop(h.launcher)
    h:click(h.launcher)
    equal(h.window:IsShown(), false)
    near(h.ns.db.buttonPosition.x, 40)
    near(h.ns.db.buttonPosition.y, 60)
    h.launcher.scripts.OnMouseDown(h.launcher)
    h:click(h:rows()[1])
    assert(h.ns.db.queue)
    h:click(h.launcher, "RightButton")
    equal(h.ns.db.queue, nil)
end)

test("reset restores launcher and planner anchors and clears saved positions", function()
    local h = harness()
    h.ns.db.buttonPosition = { x = 25, y = 80 }
    h.ns.db.windowPosition = { x = 90, y = 120 }
    h.ns.UI.ResetPosition()
    equal(h.ns.db.buttonPosition, nil)
    equal(h.ns.db.windowPosition, nil)
    equal(h.launcher.points[1][4], -180)
    equal(h.launcher.points[1][5], -100)
    equal(h.window.points[1][4], 0)
    equal(h.window.points[1][5], 0)
end)

test("destination hover shows both the native tooltip and footer details", function()
    local h = harness()
    h:preview()
    local row = h:rows()[1]
    local tooltipShows = GameTooltip.showCount or 0
    row.scripts.OnEnter(row)
    equal(h.details.title:GetText(), "Centerville")
    equal(GameTooltip:IsShown(), true)
    equal(GameTooltip.owner, row)
    equal(GameTooltip.text, "Centerville")
    assert((GameTooltip.showCount or 0) > tooltipShows)
    row.scripts.OnLeave(row)
    equal(GameTooltip:IsShown(), false)
    h:idleFooter()
    h.launcher.scripts.OnEnter(h.launcher)
    equal(GameTooltip.text, "Preflight Forever")
    equal(GameTooltip:IsShown(), true)
    local check = h:one(function(item) return item.kind == "CheckButton" end)
    check:SetChecked(false)
    check.scripts.OnClick(check)
    equal(h.ns.db.autoDepart, false)
end)

test("native map art projects every pin, player marker, and route into the taxi map", function()
    local h = harness()
    h:nativeMap()
    h:preview()
    h:recordRoute(120)
    h:rows()[1].scripts.OnEnter(h:rows()[1])
    equal(h.artMapID, 1463)
    equal(h.textureMapID, 1463)
    local art = h:one(function(item) return item.kind == "Texture" and item.texture == 8033753 and item.shown end)
    local canvas = art.parent
    near(canvas:GetWidth(), h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(canvas:GetHeight(), h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(art:GetWidth(), h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(art:GetHeight(), h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    equal(#h:find(function(item) return item.kind == "Texture" and type(item.texture) == "number"
        and item.texture >= 1001 and item.texture <= 1012 and item.shown end), 0)

    local positions = {}
    for _, pin in ipairs(h:pins()) do
        local x = (0.1 + pin.node.x * 0.7) * h.ns.UI.GetLayoutDiagnostics().mapBoxSize
        local y = -(0.05 + pin.node.y * 0.8) * h.ns.UI.GetLayoutDiagnostics().mapBoxSize
        near(pin.points[1][4], x)
        near(pin.points[1][5], y)
        positions[pin.node.id] = { x, y }
    end
    for _, pair in ipairs({ { 10, 30 }, { 30, 20 } }) do
        local a, b = positions[pair[1]], positions[pair[2]]
        local matching = h:find(function(item)
            return item.kind == "Line" and item.shown
                and math.abs(item.startPoint[3] - a[1]) < 0.000001
                and math.abs(item.startPoint[4] - a[2]) < 0.000001
                and math.abs(item.endPoint[3] - b[1]) < 0.000001
                and math.abs(item.endPoint[4] - b[2]) < 0.000001
        end)
        assert(#matching > 0, "route hop must connect the projected map pins")
    end
    local arrow = h:one(function(item) return item.kind == "Texture" and item.atlas == "UI-WorldMapArrow" end)
    near(arrow.parent.points[1][4], (0.1 + 0.21 * 0.7) * h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(arrow.parent.points[1][5], -(0.05 + 0.22 * 0.8) * h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    equal(h.ns.preview.mapID, 1415)
    near(h.ns.preview.nodes[2].x, 0.8)
    near(h.ns.preview.nodes[2].y, 0.8)
end)

test("native taxi art uses its verified file when map-layer APIs are unavailable", function()
    local h = harness()
    h:nativeMap()
    C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures = nil, nil
    h:preview()
    local art = h:one(function(item) return item.kind == "Texture" and item.texture == 8033753 and item.shown end)
    near(art:GetWidth(), art:GetHeight())
    equal(#h:pins(), 3)
    equal(h.ns.UI.GetMapDiagnostics().mode, "ready")
end)

test("missing taxi projection hides mismatched markers and routes while preserving the list", function()
    local h = harness()
    h:nativeMap()
    h:preview()
    h:recordRoute(120)
    h.ns.preview.nodes[2].noProjection = true
    h.ns.preview.player.noProjection = true
    h.ns.TaxiMap.Project = function(_, point)
        if point.id == 20 or point.noProjection then return nil end
        return 0.1 + point.x * 0.7, 0.05 + point.y * 0.8
    end
    h:render()
    equal(#h:pins(), 2)
    equal(#h:rows(), 2)
    local arrow = h:one(function(item) return item.kind == "Texture" and item.atlas == "UI-WorldMapArrow" end)
    equal(arrow.parent:IsShown(), false)
    h:rows()[1].scripts.OnEnter(h:rows()[1])
    equal(#h:routeLines(), 0)
    assert(h:footerHas("Route: Origin > Northwatch > Centerville"))
end)

test("native marker colors distinguish departure, known, hovered, queued, and unknown points", function()
    local h = harness()
    h:preview()
    local function pin(id)
        return h:one(function(item) return item.kind == "Button" and item.node and item.icon and item.node.id == id end)
    end
    equal(pin(10).icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Green")
    equal(pin(20).icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-White")
    near(pin(20).icon.vertexColor[1], 1)
    near(pin(20).icon.vertexColor[2], 1)
    near(pin(20).icon.vertexColor[3], 1)
    equal(pin(20).highlight[1], "Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight")
    pin(20).scripts.OnEnter(pin(20))
    near(pin(20).icon.vertexColor[2], 0.78)
    near(pin(20).icon.vertexColor[3], 0.34)
    pin(20).scripts.OnLeave(pin(20))
    near(pin(20).icon.vertexColor[2], 1)
    h:click(pin(20))
    near(pin(20).icon.vertexColor[2], 0.78)
    h.ns.preview.nodes[3].learned = false
    h:render()
    equal(pin(30).icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Red")
    local queue = h.ns.db.queue
    pin(30).scripts.OnEnter(pin(30))
    equal(pin(30).icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Red")
    pin(30).scripts.OnClick(pin(30))
    equal(h.ns.db.queue, queue)
end)

test("route-only intermediate nodes are gray markers that cannot queue a flight", function()
    local h = harness()
    h:nativeMap()
    h:preview()
    h:recordRoute(120)
    table.remove(h.ns.preview.nodes, 3)
    h:render()
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    local marker = h:one(function(item) return item.kind == "Frame" and item.icon
        and item.icon.texture == "Interface\\TaxiFrame\\UI-Taxi-Icon-Nub" and item.shown end)
    equal(marker.scripts.OnClick, nil)
    equal(marker.mouseEnabled, nil)
    near(marker.points[1][4], (0.1 + 0.4 * 0.7) * h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(marker.points[1][5], -(0.05 + 0.1 * 0.8) * h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    equal(#h:rows(), 1)
    equal(#h.queued, 0)
    row.scripts.OnLeave(row)
    equal(marker:IsShown(), false)
end)

test("native tooltip and footer show estimated fare then the current flight master's exact quote", function()
    local h = harness()
    assert(loadfile("Fares.lua"))("PreflightForever", h.ns)
    h.ns.RouteEdgeInfo = { [10] = { [30] = { cost = 100 } }, [30] = { [20] = { cost = 440 } } }
    h:preview()
    h:recordRoute(120)
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    equal(GameTooltip.text, "Centerville")
    near(GameTooltip.textColor[1], 1)
    near(GameTooltip.textColor[2], 0.82)
    equal(GameTooltip.anchor, "ANCHOR_RIGHT")
    assert(h:tooltipHas("Estimated fare: coins:540"))
    assert(h:tooltipHas("Flight time: ~2:00"))
    assert(h:footerHas("Estimated fare: coins:540"))
    assert(h:footerHas("Flight time: ~2m 00s"))
    assert(h:footerHas("Route: Origin > Northwatch > Centerville"))

    h.ns.taxiOpen = true
    h.ns.live = { mapID = 1415, sourceID = 10, nodes = { { id = 20, state = "REACHABLE", cost = 432 } } }
    h:render()
    assert(h:tooltipHas("coins:432"))
    assert(not h:tooltipHas("Estimated fare:"))
    assert(h:footerHas("Fare: coins:432"))
    assert(not h:footerHas("Estimated fare:"))
    h.ns.taxiOpen = false
    h:render()
    assert(h:tooltipHas("Estimated fare: coins:540"))
end)

test("known list excludes the origin and unknown pins stay red despite an old queue", function()
    local h = harness()
    h:preview()
    h.ns.preview.nodes[3].learned = nil
    h.ns.db.learned[30] = nil
    h.ns.db.queue = { sourceID = 10, destinationID = 30, mapID = 1415,
        sourceName = "Origin", destinationName = "Northwatch" }
    h:render()
    equal(#h:rows(), 1)
    equal(h:rows()[1].node.id, 20)
    for _, row in ipairs(h:rows()) do assert(row.node.id ~= 10 and row.node.id ~= 30) end
    local unknown = h:one(function(item) return item.kind == "Button" and item.node and item.icon and item.node.id == 30 end)
    equal(unknown.width, 17)
    equal(unknown:IsEnabled(), false)
    equal(unknown.icon.texture, "Interface\\TaxiFrame\\UI-Taxi-Icon-Red")
end)

test("hover draws each cached hop and directional arrowheads through intermediate stops", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    equal(GameTooltip:IsShown(), true)
    equal(GameTooltip.owner, row)
    equal(h.details.title:GetText(), "Centerville")
    local lines = h:routeLines()
    assert(#lines > 6)
    equal(lines[1].layer, "OVERLAY")
    near(lines[1].startPoint[3], 0.2 * h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(lines[1].startPoint[4], -0.2 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize * 0.65))
    near(lines[1].endPoint[3], 0.4 * h.ns.UI.GetLayoutDiagnostics().mapBoxSize)
    near(lines[1].endPoint[4], -0.1 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize * 0.65))
    local firstDX = lines[1].endPoint[3] - lines[1].startPoint[3]
    local firstDY = lines[1].endPoint[4] - lines[1].startPoint[4]
    -- Each hop has a dark outline and light inner line before its chevrons.
    equal(lines[1].thickness, 3)
    equal(lines[2].thickness, 1)
    for index = 3, 4 do
        local arrow = lines[index]
        equal(arrow.thickness, 2)
        local dx = arrow.endPoint[3] - arrow.startPoint[3]
        local dy = arrow.endPoint[4] - arrow.startPoint[4]
        assert(dx * firstDX + dy * firstDY > 0, "arrowhead points backwards")
    end
    local finalHops = h:find(function(item) return item.kind == "Line" and item.shown
        and math.abs(item.startPoint[3] - 0.4 * h.ns.UI.GetLayoutDiagnostics().mapBoxSize) < 0.000001
        and math.abs(item.startPoint[4] + 0.1 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize * 0.65)) < 0.000001
        and math.abs(item.endPoint[3] - 0.8 * h.ns.UI.GetLayoutDiagnostics().mapBoxSize) < 0.000001
        and math.abs(item.endPoint[4] + 0.8 * (h.ns.UI.GetLayoutDiagnostics().mapBoxSize * 0.65)) < 0.000001 end)
    assert(#finalHops >= 1)
    assert(finalHops[1].thickness > 0)
    assert(h:footerHas("Route: Origin > Northwatch > Centerville"))
    assert(h:footerHas("Flight time: ~2m 00s"))
    assert(h:footerHas("Recorded flight"))
end)

test("database time is labeled and adjusted for the active flight speed perk", function()
    local h = harness()
    h:preview()
    h:recordRoute()
    h.databaseDuration, h.databaseSource, h.speedFactor = 145, "Bundled database estimate", 1.2
    local pin = h:one(function(item) return item.kind == "Button" and item.node and item.icon and item.node.id == 20 end)
    pin.scripts.OnEnter(pin)
    assert(h:footerHas("Flight time: ~2m 01s"))
    assert(h:footerHas("Bundled database estimate"))
    equal(h.lookupArgs[1], 2)
    equal(h.lookupArgs[2], 1415)
    equal(h.lookupArgs[3], 10)
    equal(h.lookupArgs[4], 20)
    equal(h.lookupArgs[5].key, "10:30:20")
    assert(#h:routeLines() > 0)
end)

test("recorded time takes precedence over the database and is speed adjusted", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    h.databaseDuration, h.databaseSource, h.speedFactor = 300, "Database estimate", 1.2
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    equal(h.lookupCalls, 0)
    assert(h:footerHas("Flight time: ~1m 40s"))
    assert(h:footerHas("Recorded flight"))
end)

test("first hover draws estimated bundled hops before any native map has been visited", function()
    local h = harness()
    h:preview()
    local nodes = h.ns.preview.nodes
    local calls = 0
    h.ns.Routes = { Estimate = function(preview, sourceID, destinationID)
        calls = calls + 1
        equal(preview, h.ns.preview)
        equal(sourceID, 10)
        equal(destinationID, 20)
        return { key = "10:30:20", points = { nodes[1], nodes[3], nodes[2] }, estimated = true }
    end }
    equal(next(h.ns.db.maps), nil)
    h.databaseDuration, h.databaseSource = 145, "Bundled database estimate"
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    equal(calls, 1)
    assert(#h:routeLines() > 6)
    assert(h:footerHas("Estimated route: Origin > Northwatch > Centerville"))
    assert(h:footerHas("Flight time: ~2m 25s"))
    equal(h.lookupArgs[5].estimated, true)
    row.scripts.OnLeave(row)
    equal(#h:routeLines(), 0)

    h:recordRoute(120)
    row.scripts.OnEnter(row)
    equal(calls, 1, "native routes should take priority")
    assert(h:footerHas("Route: Origin > Northwatch > Centerville"))
    assert(h:footerHas("Recorded flight"))
    assert(not h:footerHas("Estimated route: Origin > Northwatch > Centerville"))
end)

test("missing route and time show honest guidance without invented arrows", function()
    local h = harness()
    h:preview()
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    equal(#h:routeLines(), 0)
    assert(h:footerHas("Flight time: not recorded yet"))
    assert(h:footerHas("No connected route is available in the bundled data. Open Origin's flight map to record it."))
    h.databaseDuration, h.databaseSource = 99, "Database estimate"
    row.scripts.OnEnter(row)
    assert(h:footerHas("Flight time: ~1m 39s"))
    equal(#h:routeLines(), 0)
end)

test("new knowledge replaces a stale native chain with an estimated route and new timing", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    h.ns.db.learned[40] = true -- A new known point can change the chosen network.
    local nodes = h.ns.preview.nodes
    local estimated = { key = "10:20", points = { nodes[1], nodes[2] }, estimated = true }
    h.ns.Routes = { Estimate = function() return estimated end }
    h.databaseDuration, h.databaseSource = 75, "Updated database estimate"
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    assert(h:footerHas("Estimated route: Origin > Centerville"))
    assert(h:footerHas("Flight time: ~1m 15s"))
    assert(not h:footerHas("Recorded flight"))
    equal(h.lookupArgs[5], estimated)
    assert(#h:routeLines() > 0)
    -- Drawing a new estimate must not rewrite the historical observation.
    equal(h.ns.db.maps[1415].origins[10].routes[20].key, "10:30:20")
    equal(h.ns.db.maps[1415].origins[10].routes[20].duration, 120)
end)

test("a stale capture retains personal timing when the estimated stop chain still matches", function()
    local h = harness()
    h:preview()
    h.ns.db.clientBuild = "old-client"
    h:recordRoute(120)
    h.ns.db.clientBuild = "new-client"
    local nodes = h.ns.preview.nodes
    h.ns.Routes = { Estimate = function()
        return { key = "10:30:20", points = { nodes[1], nodes[3], nodes[2] }, estimated = true }
    end }
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    assert(h:footerHas("Estimated route: Origin > Northwatch > Centerville"))
    assert(h:footerHas("Flight time: ~2m 00s"))
    assert(h:footerHas("Recorded flight"))
    equal(h.lookupCalls, 0)
end)

test("a stale capture without a connected estimate is clearly labeled as previously recorded", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    h.ns.db.learned[40] = true
    h.ns.Routes = { Estimate = function() return nil end }
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    assert(h:footerHas("Previously recorded route: Origin > Northwatch > Centerville"))
    assert(h:footerHas("Revisit this flight master to refresh the recorded route."))
    assert(h:footerHas("Flight time: ~2m 00s"))
    assert(#h:routeLines() > 0)
end)

test("hover remains on the same visible pin through periodic renders", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    h.ns.UI.Show()
    local pin = h:one(function(item) return item.kind == "Button" and item.node and item.icon and item.node.id == 20 end)
    pin.scripts.OnEnter(pin)
    local hidden = pin.hideCount or 0
    local count = #h:routeLines()
    h.window.scripts.OnUpdate(h.window, 2.1)
    equal(pin.hideCount or 0, hidden)
    equal(#h:routeLines(), count)
    equal(h.details.title:GetText(), "Centerville")
    equal(GameTooltip.owner, pin)
    equal(GameTooltip:IsShown(), true)
    assert(h:footerHas("Route: Origin > Northwatch > Centerville"))
end)

test("leaving a node and hiding the planner clear route and footer details", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    h.ns.UI.Show()
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    assert(#h:routeLines() > 0)
    row.scripts.OnLeave(row)
    equal(#h:routeLines(), 0)
    equal(GameTooltip:IsShown(), false)
    h:idleFooter()
    row.scripts.OnEnter(row)
    h.ns.UI.Hide()
    equal(#h:routeLines(), 0)
    equal(GameTooltip:IsShown(), false)
    h:idleFooter()
    h.ns.UI.Show()
    row.scripts.OnEnter(row)
    h.window:Hide() -- Escape invokes the frame's OnHide rather than UI.Hide.
    equal(#h:routeLines(), 0)
    equal(GameTooltip:IsShown(), false)
    h:idleFooter()
end)

test("a filtered or repurposed hover target clears the previous route", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    assert(#h:routeLines() > 0)
    local search = h:one(function(item) return item.kind == "EditBox" end)
    search:SetText("North")
    equal(#h:routeLines(), 0)
    equal(GameTooltip:IsShown(), false)
    h:idleFooter()
    equal(h:rows()[1].node.id, 30)
end)

test("unknown hover clears known route and never looks up a flight time", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    h.ns.preview.nodes[3].learned = false
    h.ns.db.learned[30] = nil
    h:render()
    local unknown = h:one(function(item) return item.kind == "Button" and item.node and item.icon and item.node.id == 30 end)
    local lookups = h.lookupCalls
    unknown.scripts.OnEnter(unknown)
    equal(#h:routeLines(), 0)
    equal(h.lookupCalls, lookups)
    assert(h:footerHas("Unknown flight point"))
    assert(not h:footerHas("Flight time: not recorded yet"))
end)

test("loss of art or preview removes old route lines without leaving stale graphics", function()
    local h = harness()
    h:preview()
    h:recordRoute(120)
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    h.textures = {}
    h:render()
    equal(#h:routeLines(), 0)
    assert(h:footerHas("Flight time: ~2m 00s"))
    h.ns.preview = nil
    h:render()
    equal(#h:routeLines(), 0)
    equal(GameTooltip:IsShown(), false)
    h:idleFooter()
end)

test("player is the world map arrow, turned to the character's facing", function()
    local h = harness()
    local arrow = h:one(function(item) return item.atlas == "UI-WorldMapArrow" end)
    local pin = arrow.parent
    equal(arrow.colorTexture, nil)
    equal(pin.scripts.OnUpdate ~= nil, true)
    h.facing = math.pi / 2
    h:preview()
    equal(pin:IsShown(), true)
    local point = pin.points[#pin.points]
    equal(point[1], "CENTER")
    near(point[4], 0.21 * point[2]:GetWidth())
    near(point[5], -0.22 * point[2]:GetHeight())
    near(arrow.rotation, math.pi / 2)
    h.facing = 2
    pin.scripts.OnUpdate(pin, 0.016)
    near(arrow.rotation, 2)
    h.facing = nil
    pin.scripts.OnUpdate(pin, 0.016)
    near(arrow.rotation, 2)
    h.ns.preview = nil
    h:render()
    equal(pin:IsShown(), false)
end)

test("player arrow falls back to the minimap arrow without the world map atlas", function()
    local h = harness({ noAtlas = true })
    local arrow = h:one(function(item) return item.texture == "Interface\\Minimap\\MinimapArrow" end)
    equal(arrow.atlas, nil)
    h.facing = 1
    h:preview()
    near(arrow.rotation, 1)
end)

test("an undiscovered closest flight point is the departure", function()
    local h = harness()
    h:preview()
    local origin = h.ns.preview.nodes[1]
    origin.learned, origin.locked, h.ns.db.learned[10] = false, true, nil
    h.ns.origin, h.ns.distance = h.ns.Model.FindNearest(h.ns.preview.nodes, h.ns.preview.player, 2)
    equal(h.ns.origin, origin)
    h:render()
    assert(h:hasText("Closest: Origin (undiscovered)  ~" .. math.floor(h.ns.distance + 0.5) .. " yd"))
    local pin = h:one(function(item) return item.kind == "Button" and item.node == origin and item.icon end)
    pin.scripts.OnEnter(pin)
    equal(h.details.time:GetText(), "Closest flight master (undiscovered)")
    assert(h:footerHas("Flights leave from here."))
    pin.scripts.OnLeave(pin)
    -- The real estimator must draw arrows from the undiscovered departure.
    h.ns.RouteEdges = { 10, 20, 500 }
    assert(loadfile("Routes.lua"))("PreflightForever", h.ns)
    local row = h:rows()[1]
    row.scripts.OnEnter(row)
    assert(#h:routeLines() > 0)
    assert(h:footerHas("Estimated route: Origin > Centerville"))
    row.scripts.OnLeave(row)
    h:click(row)
    equal(h.ns.db.queue.sourceID, 10)
end)

test("the button counts down a flight over its dimmed icon", function()
    local h = harness()
    local remaining
    h.ns.Tracker = { Remaining = function() return remaining end }
    local countdown = h.launcher.countdown
    equal(countdown:IsShown(), false)
    h.launcher.scripts.OnUpdate(h.launcher, 0.1)
    equal(countdown:IsShown(), false)
    remaining = 83.2
    h.launcher.scripts.OnUpdate(h.launcher, 0.1)
    equal(countdown:IsShown(), true)
    equal(countdown:GetText(), "1:24")
    near(h.launcher.icon.vertexColor[1], 0.45)
    remaining = 0.2
    h.launcher.scripts.OnUpdate(h.launcher, 0.1)
    equal(countdown:GetText(), "0:01")
    remaining = 0
    h.launcher.scripts.OnUpdate(h.launcher, 0.1)
    equal(countdown:GetText(), "Soon")
    equal(countdown:IsShown(), true)
    near(h.launcher.icon.vertexColor[1], 0.45)
    remaining = nil
    h.launcher.scripts.OnUpdate(h.launcher, 0.1)
    equal(countdown:IsShown(), false)
    near(h.launcher.icon.vertexColor[1], 1)
    remaining = 120
    h.launcher.scripts.OnUpdate(h.launcher, 0.1)
    equal(countdown:GetText(), "2:00")
end)

test("the button shows a wind rider for Horde and a gryphon otherwise", function()
    local gryphon, wyvern = "Interface\\Icons\\Ability_Mount_Gryphon_01", "Interface\\Icons\\Ability_Mount_Wyvern_01"
    local h = harness()
    equal(h.launcher.icon.texture, gryphon)
    h:preview()
    equal(h.launcher.icon.texture, gryphon)
    h.ns.preview.faction = 1
    h:render()
    equal(h.launcher.icon.texture, wyvern)
    GetFileIDFromPath = function() return nil end
    h:render()
    equal(h.launcher.icon.texture, gryphon)
    GetFileIDFromPath = nil
    h.ns.preview = nil
    h.ns.API.Faction = function() return 1 end
    h:render()
    equal(h.launcher.icon.texture, wyvern)
    h.ns.API.Faction = function() return 2 end
    h:render()
    equal(h.launcher.icon.texture, gryphon)
end)

test("zone selection labels map distance and explains unavailable departures", function()
    local h = harness()
    h:preview()
    h.ns.preview.departureInfo = { mode = "zone-distance", zoneMapID = 1418 }
    h.ns.distance = 2100
    h:render()
    assert(h:hasText("Closest: Origin  ~2100 yd (map distance)"))
    h.ns.preview.departureInfo = { mode = "continent-distance", zoneMapID = 1418,
        reason = "No flight master in your current or directly connected zones." }
    h:render()
    assert(h:hasText("Closest: Origin  ~2100 yd (map distance, outside connected zones)"))
    h.ns.origin = nil
    h.ns.preview.departureInfo = { mode = "unavailable", reason = "Your current zone is unavailable." }
    h:render()
    assert(h:hasText("Your current zone is unavailable."))
    for _, row in ipairs(h:rows()) do equal(row:IsEnabled(), false) end
    for _, pin in ipairs(h:pins()) do equal(pin:IsEnabled(), false) end
end)

test("100 percent stays the same physical size across ElvUI root scales", function()
    local h = harness()
    h:preview()
    for _, factor in ipairs({ 0.5, 0.711111, 1, 1.25 }) do
        UIParent:SetScale(factor)
        UIParent:SetSize(1920 * 768 / 1080 / factor, 768 / factor)
        h.ns.UI.ApplySettings()
        local pixelScale = h.window:GetEffectiveScale() * 1080 / 768
        near(pixelScale, 1)
        near(h.window:GetWidth() * pixelScale, 900)
        near(h.window:GetHeight() * pixelScale, 740)
        equal(h:rows()[1].name.fontSize, 16)
        equal(UIParent:GetScale(), factor)
        equal(GameTooltip.scale, nil)
    end
end)

test("addon scale and text size are independent preferences", function()
    local h = harness()
    h:preview()
    h.ns.db.uiScale = 1.25
    h.ns.UI.ApplySettings()
    near(h.window:GetScale(), 1.25)
    equal(h:rows()[1].name.fontSize, 16)
    local rowHeight = h:rows()[1]:GetHeight()
    h.ns.db.textScale = 1.5
    h.ns.UI.ApplySettings()
    near(h.window:GetScale(), 1.25)
    equal(h:rows()[1].name.fontSize, 24)
    assert(h:rows()[1]:GetHeight() > rowHeight)
    assert(h.details.route:GetHeight() >= 3 * 18 * 1.5)
    near(UIParent:GetScale(), 1)
end)

test("resizing changes map geometry while keeping text and route pins aligned", function()
    local h = harness()
    h:nativeMap()
    h:preview()
    h:recordRoute(100)
    local pin = h:pins()[2]
    pin.scripts.OnEnter(pin)
    local before = h.ns.UI.GetLayoutDiagnostics().mapBoxSize
    local grip = h.names.PreflightResizeGrip
    grip.scripts.OnMouseDown(grip, "LeftButton")
    h.window:SetSize(1100, 850)
    h.window.scripts.OnSizeChanged(h.window)
    grip.scripts.OnMouseUp(grip, "LeftButton")
    local box = h.ns.UI.GetLayoutDiagnostics().mapBoxSize
    assert(box > before)
    equal(h.ns.db.windowSize.width, 1100)
    equal(h.ns.db.windowSize.height, 850)
    equal(h:rows()[1].name.fontSize, 16)
    for _, current in ipairs(h:pins()) do
        near(current.points[1][4], (0.1 + current.node.x * 0.7) * box)
        near(current.points[1][5], -(0.05 + current.node.y * 0.8) * box)
    end
    assert(#h:routeLines() > 0)
end)

test("large text keeps footer and controls inside the minimum window", function()
    local h = harness()
    h:preview()
    h.ns.db.textScale = 1.5
    h.ns.db.windowSize = { width = 400, height = 320 }
    h.ns.UI.ApplySettings()
    local info = h.ns.UI.GetLayoutDiagnostics()
    for _, text in ipairs({ "Settings", "Clear queue", "Depart now" }) do
        local control = h:button(text)
        local anchor = control.points[1]
        assert(anchor[4] >= 0 and anchor[4] + control:GetWidth() <= info.width)
        assert(-anchor[5] + control:GetHeight() <= info.height)
    end
    local settings = h:button("Settings")
    local check = h:one(function(item) return item.kind == "CheckButton" end)
    local autoText = h:one(function(item) return item.text == "Auto-depart" end)
    assert(check.points[1][4] + autoText.points[1][4] + autoText:GetWidth() <= settings.points[1][4])
    assert(h.details.note.points[1][5] * -1 + h.details.note:GetHeight() <= h.details:GetHeight())
end)

test("display watcher compensates a later ElvUI change even with launchers hidden", function()
    local h = harness()
    h:preview()
    h.ns.db.showFloatingButton = false
    h.ns.UI.ApplySettings()
    equal(h.launcher:IsShown(), false)
    UIParent:SetScale(0.64)
    UIParent:SetSize(1920 * 768 / 1080 / 0.64, 768 / 0.64)
    local watch = h.names.PreflightDisplayWatch
    watch.scripts.OnUpdate(watch, 0.6)
    near(h.window:GetEffectiveScale() * 1080 / 768, 1)
    equal(h.launcher:IsShown(), false)
    h.ns.UI.Show()
    equal(h.window:IsShown(), true)
end)

test("display shrink fits geometry and preserves the requested size", function()
    local h = harness()
    h:preview()
    h.physicalWidth, h.physicalHeight = 1280, 720
    UIParent:SetSize(1280, 720)
    h.names.PreflightDisplayWatch.scripts.OnEvent(nil, "DISPLAY_SIZE_CHANGED")
    assert(h.window:GetHeight() <= 696)
    equal(h.ns.db.windowSize.height, 740)
    equal(h:rows()[1].name.fontSize, 16)
    h.ns.UI.Hide()
    h.ns.UI.Show()
    assert(h.window:GetHeight() <= 696)
end)

test("layout reset restores access without erasing flight data or behavior preferences", function()
    local h = harness()
    h:preview()
    h:recordRoute(100)
    h:click(h:rows()[1])
    local queue, maps, learned = h.ns.db.queue, h.ns.db.maps, h.ns.db.learned
    h.ns.db.uiScale, h.ns.db.textScale = 1.5, 1.5
    h.ns.db.showFloatingButton, h.ns.db.showMinimapButton = false, false
    h.ns.db.showDestinationTooltips, h.ns.db.autoDepart = false, false
    h.ns.db.windowSize = { width = 1100, height = 850 }
    h.ns.UI.ResetLayout()
    equal(h.ns.db.uiScale, 1)
    equal(h.ns.db.textScale, 1)
    equal(h.window:GetWidth(), 900)
    equal(h.window:GetHeight(), 740)
    equal(h.launcher:IsShown(), true)
    equal(h.ns.db.showMinimapButton, true)
    equal(h.ns.db.queue, queue)
    equal(h.ns.db.maps, maps)
    equal(h.ns.db.learned, learned)
    equal(h.ns.db.showDestinationTooltips, false)
    equal(h.ns.db.autoDepart, false)
end)

test("settings button toggles the standalone settings window", function()
    local h = harness()
    local toggled = 0
    h.ns.Options = { Toggle = function() toggled = toggled + 1 end }
    h:click(h:button("Settings"))
    equal(toggled, 1)
end)

test("the floating button has its own scale, separate from the planner", function()
    local h = harness()
    h:preview()
    h.ns.db.uiScale, h.ns.db.buttonScale = 1.5, 0.75
    h.ns.UI.ApplySettings()
    near(h.window:GetScale(), 1.5)
    near(h.launcher:GetScale(), 0.75)
    h.ns.db.buttonScale = 2
    h.ns.UI.ApplySettings()
    near(h.window:GetScale(), 1.5)
    near(h.launcher:GetScale(), 2)
    h.ns.db.uiScale = 1
    h.ns.UI.ApplySettings()
    near(h.window:GetScale(), 1)
    near(h.launcher:GetScale(), 2)
    h.ns.UI.ResetLayout()
    equal(h.ns.db.buttonScale, 1)
    near(h.launcher:GetScale(), 1)
end)

test("hiding during resize stops sizing and allows later scale changes", function()
    local h = harness()
    h:preview()
    h.ns.UI.Show()
    local grip = h.names.PreflightResizeGrip
    grip.scripts.OnMouseDown(grip, "LeftButton")
    h.window:SetSize(1000, 800)
    h.ns.UI.Hide()
    equal(h.window.sizing, nil)
    equal(h.ns.db.windowSize.width, 1000)
    assert(h.ns.db.windowPosition.physical)
    h.ns.db.uiScale = 1.25
    h.ns.UI.ApplySettings()
    h.ns.UI.Show()
    near(h.window:GetScale(), 1.25)
    equal(h.window.points[1][1], "CENTER")
end)

test("party invites stack only the warnings that apply above the actions", function()
    local h = partyHarness()
    local function top(widget) return -widget.points[1][3] end
    h.invite = { token = "first", sender = "Traveler", sourceName = "Darkshire, Duskwood",
        destinationName = "Stormwind", expires = 130, replace = true, pendingVerification = true, replacesShare = true }
    h.ns.UI.UpdateParty()
    local dialog = h.names.PreflightPartyInvite
    equal(dialog.shared:IsShown(), true)
    equal(dialog.shared:GetText(), "Anyone who joined the flight you shared keeps it.")
    equal(top(dialog.verification), 118)
    equal(top(dialog.shared), 136)
    assert(top(dialog.shared) + dialog.shared:GetHeight() < top(h:button("Accept")))
    local tall = dialog:GetHeight()
    h.invite = { token = "second", sender = "Traveler", sourceName = "Ironforge", destinationName = "Southshore",
        expires = 130, replace = true, replacesShare = true }
    h.ns.UI.UpdateParty()
    equal(dialog.verification:IsShown(), false)
    equal(top(dialog.shared), 118)
    h.invite = { token = "third", sender = "Traveler", sourceName = "Ironforge", destinationName = "Southshore",
        expires = 130 }
    h.ns.UI.UpdateParty()
    equal(dialog.shared:IsShown(), false)
    equal(top(h:button("Accept")), 121)
    equal(top(h:button("Always Trust")), 158)
    equal(dialog:GetHeight(), tall - 36)
    assert(top(dialog.trust) + dialog.trust:GetHeight() <= dialog:GetHeight())
end)

test("the response panel names the zones that can join", function()
    local h = partyHarness()
    h.report = { sourceName = "Darkshire", destinationName = "Stormwind", expires = 130,
        zones = "Duskwood or Stranglethorn Vale", rows = { { name = "Traveler", status = "Not offered", code = "rejected" } } }
    h.ns.UI.UpdateParty()
    local report = h.names.PreflightPartyReport
    equal(report.zones:IsShown(), true)
    equal(report.zones:GetText(), "Can join from: Duskwood or Stranglethorn Vale")
    equal(report.rows[1].status:GetText(), "Not offered")
    -- An acceptance awaiting its route check reads as accepted, in green.
    h.report.rows[2] = { name = "Robin Browning", status = "Accepted (checking route)", code = "unverified" }
    h.ns.UI.UpdateParty()
    equal(report.rows[2].status:GetText(), "Accepted (checking route)")
    equal(report.rows[2].status.textColor[1], 0.4)
    assert(report.rows[2].status:GetWidth() >= 214)
    assert(report.rows[2].status.points[1][2] + report.rows[2].status:GetWidth() <= report:GetWidth() - 20)
    assert(report.rows[2].name.points[1][2] + report.rows[2].name:GetWidth() <= report.rows[2].status.points[1][2])
    h.report.zones = nil
    h.ns.UI.UpdateParty()
    equal(report.zones:IsShown(), false)
end)

test("in a raid Queue Party hides but Clear queue still explains the party effect", function()
    local h = partyHarness()
    h:preview()
    h:click(h:rows()[1])
    h.ns.db.queue.partyShare = "123"
    h.grouped, h.raid = false, true
    h.ns.UI.UpdateParty()
    equal(h:button("Queue Party"):IsShown(), false)
    local clear = h:button("Clear queue")
    clear.scripts.OnEnter(clear)
    assert(h:tooltipHas("Also clears this flight for party members"))
    clear.scripts.OnLeave(clear)
end)

print(string.format("%d UI smoke tests passed", passed))
