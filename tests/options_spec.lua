local passed = 0
local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function near(actual, expected)
    assert(type(actual) == "number" and math.abs(actual - expected) < 0.000001,
        "expected approximately " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function test(name, callback)
    local ok, err = pcall(callback)
    assert(ok, name .. ": " .. tostring(err))
    passed = passed + 1
    print("ok - " .. name)
end

local function harness(db)
    local h = { names = {}, widgets = {}, applied = 0, opened = 0, resets = 0,
        registered = 0, messages = {}, globalScaleWrites = 0, inheritedResizeCalls = 0 }
    local methods = {}
    function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function methods:SetSize(w, ht) self.width, self.height = w, ht end
    function methods:SetWidth(w) self.width = w end
    function methods:SetHeight(ht) self.height = ht end
    function methods:GetWidth() return self.width or (self.kind == "ScrollFrame" and 540 or 0) end
    function methods:SetText(value) self.text = value end
    function methods:SetJustifyH(value) self.justifyH = value end
    function methods:SetJustifyV(value) self.justifyV = value end
    function methods:SetHitRectInsets(...) self.hitRect = {...} end
    function methods:SetScrollChild(child) self.scrollChild = child end
    function methods:SetMinMaxValues(minimum, maximum) self.minimum, self.maximum = minimum, maximum end
    function methods:SetValueStep(step) self.step = step end
    function methods:SetObeyStepOnDrag(obey) self.obey = obey end
    function methods:SetChecked(checked) self.checked = checked end
    function methods:GetChecked() return self.checked end
    function methods:SetScript(event, callback) self.scripts[event] = callback end
    function methods:HookScript(event, callback)
        local previous = self.scripts[event]
        self.scripts[event] = function(...)
            if previous then previous(...) end
            callback(...)
        end
    end
    function methods:SetValue(value)
        self.value = value
        if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, value) end
    end
    function methods:Hide() self.shown = false end
    function methods:Show()
        self.shown = true
        if self.scripts.OnShow then self.scripts.OnShow(self) end
    end
    local function widget(kind, name, parent, template)
        local self = setmetatable({ kind = kind, name = name, parent = parent,
            template = template, points = {}, scripts = {}, shown = true }, { __index = methods })
        if name then h.names[name] = self end
        h.widgets[#h.widgets + 1] = self
        function self:CreateFontString(fontName, layer, font)
            local label = widget("FontString", fontName, self, font)
            label.layer = layer
            return label
        end
        if kind == "ScrollFrame" then
            self.scripts.OnSizeChanged = function() h.inheritedResizeCalls = h.inheritedResizeCalls + 1 end
        end
        return self
    end
    CreateFrame = widget
    UIParent = widget("Frame", "UIParent")
    UIParent.scale = 0.64
    UIParent.SetScale = function() h.globalScaleWrites = h.globalScaleWrites + 1; error("Changed global UI scale") end
    SetCVar = function() error("Changed a game setting") end
    local ns = { db = db or {}, UI = {} }
    ns.UI.ApplySettings = function() h.applied = h.applied + 1 end
    ns.UI.GetLayoutDiagnostics = function() return h.fit end
    ns.UI.Show = function() h.opened = h.opened + 1 end
    ns.UI.ResetLayout = function()
        h.resets = h.resets + 1
        ns.db.uiScale, ns.db.textScale = 1, 1
        ns.db.showFloatingButton, ns.db.showMinimapButton = true, true
    end
    ns.Print = function(message) h.messages[#h.messages + 1] = message end
    Settings = {
        RegisterCanvasLayoutCategory = function(panel, name)
            h.registered = h.registered + 1
            equal(name, "Preflight Forever")
            h.panel = panel
            return { GetID = function() return 77 end }
        end,
        RegisterAddOnCategory = function(category) h.category = category end,
        OpenToCategory = function(id) h.categoryOpened = id end,
    }
    h.settings = Settings
    assert(loadfile("Layout.lua"))("PreflightForever", ns)
    assert(loadfile("Options.lua"))("PreflightForever", ns)
    h.ns, h.O = ns, ns.Options
    function h:init()
        assert(self.O.Init())
        self.scale = self.names.PreflightOptionsUIScaleSlider
        self.text = self.names.PreflightOptionsTextScaleSlider
    end
    function h:click(name, checked)
        local control = assert(self.names[name])
        if checked ~= nil then control.checked = checked end
        control.scripts.OnClick(control)
    end
    return h
end

test("options initialize native sliders without applying settings or changing global scale", function()
    local queue, learned = { sourceID = 10 }, { [20] = true }
    local h = harness({ queue = queue, learned = learned })
    h:init()
    equal(h.registered, 1)
    equal(h.applied, 0)
    equal(h.globalScaleWrites, 0)
    equal(UIParent.scale, 0.64)
    equal(h.ns.db.queue, queue)
    equal(h.ns.db.learned, learned)
    equal(h.panel.shown, false)
    equal(h.scale.template, "UISliderTemplate")
    equal(h.scale.minimum, 75)
    equal(h.scale.maximum, 200)
    equal(h.scale.step, 5)
    equal(h.scale.obey, true)
    equal(h.scale.valueText.text, "100%")
    equal(h.text.minimum, 100)
    equal(h.text.maximum, 150)
    equal(h.names.PreflightOptionsTooltipCheck.checked, true)
    equal(h.names.PreflightOptionsFloatingCheck.checked, true)
    equal(h.names.PreflightOptionsMinimapCheck.checked, true)
    assert(h.O.Init())
    equal(h.registered, 1)
end)

test("addon scale applies a stepped percentage once and clamps slider input", function()
    local h = harness()
    h:init()
    h.scale:SetValue(133)
    near(h.ns.db.uiScale, 1.35)
    equal(h.scale.value, 135)
    equal(h.scale.valueText.text, "135%")
    equal(h.applied, 1)
    h.scale:SetValue(135)
    equal(h.applied, 1)
    h.scale:SetValue(999)
    equal(h.ns.db.uiScale, 2)
    h.scale:SetValue(-1)
    equal(h.ns.db.uiScale, 0.75)
    h.scale:SetValue(0 / 0)
    equal(h.ns.db.uiScale, 1)
    equal(h.scale.valueText.text, "100%")
    equal(h.globalScaleWrites, 0)
end)

test("text-size changes remain independent of the addon scale", function()
    local h = harness({ uiScale = 1.35 })
    h:init()
    h.text:SetValue(124)
    equal(h.ns.db.textScale, 1.25)
    equal(h.text.valueText.text, "125%")
    near(h.ns.db.uiScale, 1.35)
    equal(h.applied, 1)
    h.text:SetValue(999)
    equal(h.ns.db.textScale, 1.5)
    h.text:SetValue(-5)
    equal(h.ns.db.textScale, 1)
    h.text:SetValue(math.huge)
    equal(h.ns.db.textScale, 1)
end)

test("invalid saved display settings are normalized before being shown", function()
    local h = harness({ uiScale = math.huge, textScale = "large",
        showFloatingButton = "no", showMinimapButton = {}, showDestinationTooltips = false })
    h:init()
    equal(h.ns.db.uiScale, 1)
    equal(h.ns.db.textScale, 1)
    equal(h.scale.value, 100)
    equal(h.text.value, 100)
    equal(h.names.PreflightOptionsTooltipCheck.checked, false)
    equal(h.names.PreflightOptionsFloatingCheck.checked, true)
    equal(h.names.PreflightOptionsMinimapCheck.checked, true)
    equal(h.applied, 0)
end)

test("launcher and tooltip toggles persist independently and apply immediately", function()
    local h = harness()
    h:init()
    for _, setting in ipairs({
        { "PreflightOptionsTooltipCheck", "showDestinationTooltips" },
        { "PreflightOptionsFloatingCheck", "showFloatingButton" },
        { "PreflightOptionsMinimapCheck", "showMinimapButton" },
    }) do
        local before = h.applied
        h:click(setting[1], false)
        equal(h.ns.db[setting[2]], false)
        equal(h.applied, before + 1)
    end
    h:click("PreflightOptionsMinimapCheck", true)
    equal(h.ns.db.showMinimapButton, true)
    equal(h.ns.db.showFloatingButton, false)
    equal(h.ns.db.showDestinationTooltips, false)
end)

test("showing options reflects existing settings without triggering a refresh", function()
    local h = harness()
    h:init()
    h.ns.db.uiScale, h.ns.db.textScale = 1.55, 1.4
    h.ns.db.showMinimapButton = false
    h.panel:Show()
    equal(h.scale.value, 155)
    equal(h.scale.valueText.text, "155%")
    equal(h.text.value, 140)
    equal(h.names.PreflightOptionsMinimapCheck.checked, false)
    equal(h.applied, 0)
end)

test("screen-fit notice reports the applied scale without changing the requested slider", function()
    local h = harness({ uiScale = 2 })
    h.fit = { capped = true, effectiveScale = 1.75, requestedScale = 2 }
    h:init()
    local notice
    for _, item in ipairs(h.widgets) do
        if item.text == "Screen fit: 175% (requested 200%)" then notice = item end
    end
    assert(notice and notice.shown)
    equal(h.ns.db.uiScale, 2)
    equal(h.scale.value, 200)
    equal(h.scale.valueText.text, "200%")
    equal(h.applied, 0)
    h.fit.capped = false
    h.O.Sync()
    equal(notice.shown, false)
    equal(notice.text, "")
    equal(h.scale.value, 200)
    equal(h.ns.db.uiScale, 2)
end)

test("uncapped and unavailable layout diagnostics do not show a screen-fit notice", function()
    local h = harness()
    h:init()
    for _, item in ipairs(h.widgets) do
        assert(not (item.shown and type(item.text) == "string" and item.text:find("Screen fit:", 1, true)))
    end
    h.fit = { capped = true, effectiveScale = 0 / 0, requestedScale = 2 }
    h.O.Sync()
    for _, item in ipairs(h.widgets) do
        assert(not (item.shown and type(item.text) == "string" and item.text:find("Screen fit:", 1, true)))
    end
end)

test("layout reset uses the UI reset and synchronizes controls without touching flight data", function()
    local queue, learned = { sourceID = 10 }, { [20] = true }
    local h = harness({ queue = queue, learned = learned, uiScale = 1.5, textScale = 1.4 })
    h:init()
    h:click("PreflightOptionsResetLayout")
    equal(h.resets, 1)
    equal(h.scale.value, 100)
    equal(h.text.value, 100)
    equal(h.ns.db.queue, queue)
    equal(h.ns.db.learned, learned)
    equal(h.applied, 0)
end)

test("open-planner button and category navigation use their own entry points", function()
    local h = harness()
    h:init()
    h:click("PreflightOptionsOpenPlanner")
    equal(h.opened, 1)
    assert(h.O.Open())
    equal(h.categoryOpened, 77)
    equal(h.registered, 1)
    equal(h.applied, 0)
end)

test("a missing settings API can recover later without creating duplicate panels", function()
    local h = harness()
    Settings = nil
    equal(h.O.Init(), false)
    equal(h.O.Open(), false)
    equal(h.registered, 0)
    equal(#h.messages, 1)
    Settings = h.settings
    assert(h.O.Open())
    equal(h.registered, 1)
    equal(h.categoryOpened, 77)
end)

test("scrollable options content adjusts its width and preserves inherited scroll behavior", function()
    local h = harness()
    h:init()
    local scroll = h.names.PreflightOptionsScroll
    local content = h.names.PreflightOptionsContent
    equal(scroll.template, "UIPanelScrollFrameTemplate")
    equal(scroll.scrollChild, content)
    assert(content.height >= 506)
    scroll.width = 420
    scroll.scripts.OnSizeChanged(scroll, 420, 220)
    equal(h.inheritedResizeCalls, 1)
    equal(content.width, 416)
    equal(h.scale.width, 328)
    equal(h.text.width, 328)
end)

print(string.format("%d addon options tests passed", passed))

