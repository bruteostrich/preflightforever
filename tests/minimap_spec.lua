local passed = 0
local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function near(actual, expected)
    assert(type(actual) == "number" and math.abs(actual - expected) < 0.000001,
        "expected approximately " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function test(name, callback)
    local ok, message = pcall(callback)
    assert(ok, name .. ": " .. tostring(message))
    passed = passed + 1
    print("ok - " .. name)
end

local function harness(options)
    options = options or {}
    local h = { frames = {}, layers = {}, masks = {}, opened = 0, optionsOpened = 0, faction = 2, shape = options.shape or "ROUND",
        physicalHeight = 1080, cursorX = 0, cursorY = 0 }
    local methods = {}
    function methods:SetSize(w, v) self.width, self.height = w, v end
    function methods:GetWidth() return self.width end
    function methods:GetHeight() return self.height end
    function methods:SetScale(value) self.scale = value end
    function methods:GetEffectiveScale() return (self.scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1) end
    function methods:GetCenter() return self.centerX or 0, self.centerY or 0 end
    function methods:SetFrameStrata(value) self.strata = value end
    function methods:SetFrameLevel(value) self.level = value end
    function methods:GetFrameLevel() return self.level or 1 end
    function methods:SetClampedToScreen(value) self.clamped = value end
    function methods:RegisterForClicks(...) self.clicks = { ... } end
    function methods:RegisterForDrag(...) self.dragButtons = { ... } end
    function methods:SetHighlightTexture(value) self.highlight = value end
    function methods:SetTexture(value, wrapX, wrapY) self.texture, self.wrapX, self.wrapY = value, wrapX, wrapY end
    function methods:SetAllPoints(region) self.allPoints = region end
    function methods:AddMaskTexture(mask) self.mask = mask end
    function methods:SetMask(path) self.mask = path end
    function methods:SetPoint(...) self.point = { ... } end
    function methods:ClearAllPoints() self.point = nil end
    function methods:SetTexCoord(...) self.texCoords = { ... } end
    function methods:SetScript(event, callback) self.scripts[event] = callback end
    function methods:RegisterEvent(event) self.events[event] = true end
    function methods:Show() self.shown = true end
    function methods:Hide()
        local shown = self.shown
        self.shown = false
        if shown and self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function methods:SetShown(value) if value then self:Show() else self:Hide() end end
    local function create(kind, name, parent)
        local object = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, events = {}, shown = true }, { __index = methods })
        function object:CreateTexture(_, layer)
            local texture = create("Texture", nil, self)
            texture.layer = layer
            h.layers[layer] = texture
            return texture
        end
        if not options.legacyMask then
            function object:CreateMaskTexture()
                local mask = create("MaskTexture", nil, self)
                h.masks[#h.masks + 1] = mask
                return mask
            end
        end
        if kind ~= "Texture" and kind ~= "MaskTexture" then h.frames[#h.frames + 1] = object end
        if name == "PreflightMinimapButton" then h.button = object end
        return object
    end
    CreateFrame = create
    UIParent = create("Root")
    -- UIParent spans 768 base units, adjusted by the UI scale. Physical
    -- screen pixels therefore differ from its unscaled coordinate space.
    UIParent.scale = options.rootScale or 0.71111111111111
    UIParent:SetSize(1365.333333333333 / UIParent.scale, 768 / UIParent.scale)
    h.root = UIParent
    Minimap = nil
    if not options.noMinimap then Minimap = create("Minimap", nil, UIParent) end
    if Minimap then
        Minimap:SetSize(180, 180)
        Minimap.scale = options.mapScale or 1
        Minimap.centerX, Minimap.centerY = 1000, 650
    end
    h.map = Minimap
    GetPhysicalScreenSize = function() return 1920, h.physicalHeight end
    GetCursorPosition = function() return h.cursorX, h.cursorY end
    GetMinimapShape = function() return h.shape end
    GetFileIDFromPath = function() return 123 end
    issecretvalue = nil
    GameTooltip = {
        SetOwner = function(self, owner) self.owner = owner end,
        IsOwned = function(self, owner) return self.owner == owner end,
        SetText = function(self, value) self.title = value; self.lines = {} end,
        AddLine = function(self, value) self.lines[#self.lines + 1] = value end,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
    }
    local ns = { db = options.db or {}, API = { Faction = function() return h.faction end },
        Options = { Toggle = function() h.optionsOpened = h.optionsOpened + 1 end },
        Toggle = function() h.opened = h.opened + 1 end }
    h.ns = ns
    assert(loadfile("Minimap.lua"))("PreflightForever", ns)
    h.launcher = ns.Minimap
    -- Like other minimap buttons, ours must share the minimap's scale.
    function h:matchesMinimapScale()
        near(self.button:GetEffectiveScale(), self.map:GetEffectiveScale())
        near(self.button.width, 32)
    end
    -- GetCursorPosition reports base UI units (effective scale 1), which is
    -- what LibDBIcon divides by Minimap:GetEffectiveScale().
    function h:cursorAtAngle(degrees)
        local scale = self.map:GetEffectiveScale()
        self.cursorX = (self.map.centerX + math.cos(math.rad(degrees)) * 100) * scale
        self.cursorY = (self.map.centerY + math.sin(math.rad(degrees)) * 100) * scale
    end
    function h:click(mouse)
        self.button.scripts.OnMouseDown(self.button)
        self.button.scripts.OnClick(self.button, mouse or "LeftButton")
    end
    return h
end

test("minimap launcher is visible by default and initialization is idempotent", function()
    local h = harness()
    assert(h.launcher.Init())
    assert(h.button.shown and h.button.clamped)
    equal(h.ns.db.minimapAngle, 225)
    local count, original = #h.frames, h.button
    assert(h.launcher.Init())
    equal(#h.frames, count)
    equal(h.button, original)
    h:matchesMinimapScale()
end)

test("one circular mask clips both faction icons and the backing while leaving the rim intact", function()
    local h = harness({ shape = "SQUARE" })
    assert(h.launcher.Init())
    local mask = assert(h.button.icon.mask)
    equal(mask.texture, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
    equal(mask.wrapX, "CLAMPTOBLACKADDITIVE")
    equal(mask.wrapY, "CLAMPTOBLACKADDITIVE")
    equal(mask.allPoints, h.button.icon)
    equal(h.layers.BACKGROUND.mask, mask)
    equal(h.layers.OVERLAY.mask, nil)
    local original = h.button.icon.texture
    h.faction = 1
    h.launcher.ApplySettings()
    h.launcher.Init()
    assert(h.button.icon.texture ~= original)
    equal(h.button.icon.mask, mask)
    equal(#h.masks, 1)
end)

test("legacy texture masks also clip the icon and backing", function()
    local h = harness({ legacyMask = true })
    assert(h.launcher.Init())
    equal(h.button.icon.mask, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
    equal(h.layers.BACKGROUND.mask, h.button.icon.mask)
    equal(h.layers.OVERLAY.mask, nil)
end)

test("icon follows the minimap's scale with WoW and ElvUI scale combinations", function()
    for _, rootScale in ipairs({ 0.5, 0.71111111111111, 1, 1.25 }) do
        for _, mapScale in ipairs({ 0.8, 1, 1.4 }) do
            local h = harness({ rootScale = rootScale, mapScale = mapScale })
            h.launcher.Init()
            h:matchesMinimapScale()
            near(h.root.scale, rootScale)
            near(h.map.scale, mapScale)
            h.ns.db.uiScale = 2
            h.launcher.ApplySettings()
            h:matchesMinimapScale()
        end
    end
end)

test("round map keeps the icon center on its circular edge", function()
    local h = harness({ db = { minimapAngle = 0 } })
    h.launcher.Init()
    near(h.button.point[4], 94)
    near(h.button.point[5], 0)
    h.ns.db.minimapAngle = 45
    h.launcher.ApplySettings()
    near(h.button.point[4], 94 / math.sqrt(2))
    near(h.button.point[5], 94 / math.sqrt(2))
end)

test("ElvUI square map places diagonal icons on corners", function()
    local h = harness({ shape = "SQUARE", db = { minimapAngle = 45 } })
    h.launcher.Init()
    near(h.button.point[4], 94)
    near(h.button.point[5], 94)
    h.map:SetSize(240, 160)
    h.launcher.ApplySettings()
    near(h.button.point[4], 84)
    near(h.button.point[5], 84)
end)

test("partial minimap shapes distinguish rounded and square quadrants", function()
    local h = harness({ shape = "CORNER-TOPLEFT", db = { minimapAngle = 135 } })
    h.launcher.Init()
    near(math.abs(h.button.point[4]), 94 / math.sqrt(2))
    h.ns.db.minimapAngle = 45
    h.launcher.ApplySettings()
    near(h.button.point[4], 94)
    h.shape = "TRICORNER-TOPRIGHT"
    h.launcher.ApplySettings()
    near(h.button.point[4], 94)
    h.shape = "SIDE-TOP"
    h.launcher.ApplySettings()
    near(h.button.point[4], 94 / math.sqrt(2))
end)

test("left click opens planner and right click opens options", function()
    local h = harness()
    h.launcher.Init()
    h:click()
    equal(h.opened, 1)
    equal(h.optionsOpened, 0)
    h:click("RightButton")
    equal(h.optionsOpened, 1)
    equal(h.opened, 1)
end)

test("drag converts base-unit cursor coordinates correctly and cannot click", function()
    local h = harness({ rootScale = 0.6, mapScale = 1.2 })
    h.launcher.Init()
    h:cursorAtAngle(90)
    h.button.scripts.OnMouseDown(h.button)
    h.button.scripts.OnDragStart(h.button)
    near(h.ns.db.minimapAngle, 90)
    h:cursorAtAngle(180)
    h.button.scripts.OnUpdate(h.button, 0.05)
    near(h.ns.db.minimapAngle, 180)
    h.button.scripts.OnDragStop(h.button)
    h.button.scripts.OnClick(h.button, "LeftButton")
    equal(h.opened, 0)
    h:click()
    equal(h.opened, 1)
end)

test("visibility preference survives refresh and does not alter queued travel", function()
    local queue = { destinationID = 20 }
    local h = harness({ db = { showMinimapButton = false, queue = queue } })
    h.launcher.Init()
    equal(h.button.shown, false)
    h.ns.db.showMinimapButton = true
    h.launcher.ApplySettings()
    equal(h.button.shown, true)
    equal(h.ns.db.queue, queue)
end)

test("display and minimap changes reapply size and placement", function()
    local h = harness({ db = { minimapAngle = 0 } })
    h.launcher.Init()
    h.physicalHeight = 1440
    h.root.scale = 0.5
    h.root:SetSize(1365.333333333333 / 0.5, 768 / 0.5)
    h.map:SetSize(240, 240)
    h.button.scripts.OnUpdate(h.button, 0.5)
    h:matchesMinimapScale()
    near(h.button.point[4], 124)
    local eventFrame = h.frames[#h.frames]
    assert(eventFrame.events.UI_SCALE_CHANGED and eventFrame.events.DISPLAY_SIZE_CHANGED)
    eventFrame.scripts.OnEvent(eventFrame, "UI_SCALE_CHANGED")
    h:matchesMinimapScale()
end)

test("only the minimap's own tooltip is hidden on leaving or hiding", function()
    local h = harness()
    h.launcher.Init()
    h.button.scripts.OnEnter(h.button)
    assert(GameTooltip.shown)
    equal(GameTooltip.title, "Preflight Forever")
    equal(#GameTooltip.lines, 3)
    GameTooltip.owner = {}
    h.button.scripts.OnLeave(h.button)
    assert(GameTooltip.shown)
    GameTooltip.owner = h.button
    h.ns.db.showMinimapButton = false
    h.launcher.ApplySettings()
    equal(GameTooltip.shown, false)
end)

test("missing minimap can be initialized later without a loading error", function()
    local h = harness({ noMinimap = true })
    equal(h.launcher.Init(), false)
    equal(h.button, nil)
    Minimap = CreateFrame("Minimap", nil, UIParent)
    Minimap:SetSize(180, 180)
    assert(h.launcher.ApplySettings())
    assert(h.button.shown)
end)

test("malformed angles and unavailable optional APIs have safe defaults", function()
    local h = harness({ db = { minimapAngle = math.huge } })
    GetMinimapShape = function() error("not ready") end
    GetPhysicalScreenSize = nil
    h.launcher.Init()
    equal(h.ns.db.minimapAngle, 225)
    h:matchesMinimapScale()
    h.ns.db.minimapAngle = -90
    h.launcher.ApplySettings()
    equal(h.ns.db.minimapAngle, 270)
    h.faction = 1
    h.launcher.ApplySettings()
    assert(h.button.iconPath:find("Wyvern", 1, true))
    GetFileIDFromPath = function() return nil end
    h.launcher.ApplySettings()
    assert(h.button.iconPath:find("Gryphon", 1, true))
end)

print(string.format("%d minimap launcher tests passed", passed))
