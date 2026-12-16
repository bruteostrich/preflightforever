local _, ns = ...
local Options = {}
ns.Options = Options
local panel, category, window
local syncers = {}

local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function percentage(value, minimum, maximum)
    if not finite(value) then value = 100 end
    return math.max(minimum, math.min(maximum, math.floor(value / 5 + 0.5) * 5))
end

local function apply()
    if ns.UI and ns.UI.ApplySettings then ns.UI.ApplySettings() end
end

-- The game's AddOns page and the standalone window each own their widgets.
-- Every change refreshes both, so neither shows a stale value.
function Options.Sync()
    for _, sync in ipairs(syncers) do sync() end
end

local function partySettings(content, text, top)
    text(top, "Party flight requests", "GameFontNormalLarge")
    local instructions = text(top + 26, "You can join from the flight master's zone or from the sender's zone if that master is their closest. You always confirm before replacing a different flight.")
    local choices, rows = {}, {}
    local function choice(mode, caption)
        local control = CreateFrame("CheckButton", nil, content, "UIRadioButtonTemplate")
        control:SetSize(18, 18)
        local label = control:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("LEFT", control, "RIGHT", 6, 0)
        label:SetText(caption)
        control:SetScript("OnClick", function(self)
            -- A selected radio button cannot be unchecked on its own.
            self:SetChecked(true)
            ns.Party.SetMode(mode)
        end)
        choices[#choices + 1] = { control = control, mode = mode }
    end
    choice("ask", "Ask unless I trust the sender")
    choice("leader", "Auto-accept from the party leader")
    choice("all", "Auto-accept from anyone in my party")
    choice("off", "Off, including trusted players")

    local heading = text(0, "Trusted players", "GameFontNormalLarge")
    local trustHelp = text(0, "Party trust ends when either of you leaves the party or you reload or log out. Always Trust lasts until you revoke it and only applies while grouped.")
    local empty = text(0, "No trusted players yet.", "GameFontHighlightSmall")

    local function newRow()
        local row = CreateFrame("Frame", nil, content)
        local name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        name:SetJustifyH("LEFT")
        name:SetPoint("TOPLEFT", 0, -3)
        local scope = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        scope:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
        local revoke = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        revoke:SetSize(84, 26)
        revoke:SetPoint("RIGHT", -6, 0)
        revoke:SetText("Revoke")
        revoke:SetScript("OnClick", function()
            if row.key then ns.Party.Revoke(row.key) end
        end)
        row.playerName, row.scope = name, scope
        return row
    end

    return function(width)
        -- Measure the wrapped instructions after the scroll frame changes width.
        local y = top + 26 + math.ceil(instructions:GetStringHeight()) + 12
        for _, item in ipairs(choices) do
            item.control:SetPoint("TOPLEFT", 0, -y)
            item.control:SetHitRectInsets(0, 24 - width, -4, -4)
            item.control:SetChecked(item.mode == (ns.db.partyMode or "ask"))
            y = y + 28
        end
        heading:SetPoint("TOPLEFT", 0, -y - 12)
        trustHelp:SetPoint("TOPLEFT", 0, -y - 38)
        y = y + 38 + math.ceil(trustHelp:GetStringHeight()) + 12
        local players = ns.Party.GetTrusted()
        if #players == 0 then
            empty:SetPoint("TOPLEFT", 0, -y)
            empty:Show()
            y = y + 20
        else
            empty:Hide()
        end
        for i, player in ipairs(players) do
            local row = rows[i] or newRow()
            rows[i], row.key = row, player.key
            row:SetPoint("TOPLEFT", 0, -y)
            row.playerName:SetWidth(width - 104)
            row.playerName:SetText(player.name)
            row.scope:SetText(player.permanent and "Always trusted" or "This party only")
            local height = math.max(42, math.ceil(row.playerName:GetStringHeight()) + 26)
            row:SetSize(width, height)
            row:Show()
            y = y + height
        end
        for i = #players + 1, #rows do
            rows[i].key = nil
            rows[i]:Hide()
        end
        content:SetHeight(y + 14)
    end
end

-- Build one complete copy of the settings inside container. Widget names
-- start with prefix, so both copies can exist at once.
local function build(container, prefix)
    if ns.Layout then ns.Layout.Normalize(ns.db) end

    local title = container:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Preflight Forever")

    local description = container:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    description:SetPoint("TOPLEFT", 16, -46)
    description:SetPoint("TOPRIGHT", -24, -46)
    description:SetJustifyH("LEFT")
    description:SetText("Settings are saved for this character and take effect immediately.")

    -- Settings stay at the game's normal scale. Only Preflight's own planner
    -- and launcher receive the addon scales, never UIParent or ElvUI.
    local scroll = CreateFrame("ScrollFrame", prefix .. "Scroll", container, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -82)
    scroll:SetPoint("BOTTOMRIGHT", -38, 16)
    local content = CreateFrame("Frame", prefix .. "Content", scroll)
    content:SetSize(540, 654)
    scroll:SetScrollChild(content)

    local wrapping, sliders, checks = {}, {}, {}
    local syncing = false
    local function text(y, value, style, height)
        local label = content:CreateFontString(nil, "ARTWORK", style or "GameFontHighlight")
        label:SetPoint("TOPLEFT", 0, -y)
        label:SetJustifyH("LEFT")
        label:SetJustifyV("TOP")
        label:SetWidth(530)
        if height then label:SetHeight(height) end
        label:SetText(value)
        wrapping[#wrapping + 1] = label
        return label
    end

    local function slider(key, name, caption, y, minimum, maximum)
        local heading = text(y, caption, "GameFontNormal")
        heading:SetWidth(300)
        local control = CreateFrame("Slider", name, content, "UISliderTemplate")
        control:SetPoint("TOPLEFT", 4, -(y + 30))
        control:SetSize(420, 18)
        control:SetMinMaxValues(minimum, maximum)
        control:SetValueStep(5)
        control:SetObeyStepOnDrag(true)
        local valueText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        valueText:SetPoint("LEFT", control, "RIGHT", 16, 0)
        valueText:SetWidth(60)
        valueText:SetJustifyH("LEFT")
        local low = control:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        low:SetPoint("TOPLEFT", control, "BOTTOMLEFT", 0, -4)
        low:SetText(minimum .. "%")
        local high = control:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        high:SetPoint("TOPRIGHT", control, "BOTTOMRIGHT", 0, -4)
        high:SetText(maximum .. "%")
        control.valueText = valueText
        control:SetScript("OnValueChanged", function(self, value)
            if syncing then return end
            local selected = percentage(value, minimum, maximum)
            syncing = true
            self:SetValue(selected)
            valueText:SetText(selected .. "%")
            syncing = false
            if ns.db[key] ~= selected / 100 then
                ns.db[key] = selected / 100
                apply()
            end
        end)
        sliders[#sliders + 1] = { control = control, key = key, minimum = minimum, maximum = maximum }
        return control
    end

    slider("uiScale", prefix .. "UIScaleSlider", "Planner scale", 0, 75, 200)
    text(70, "Sizes the planner and party flight windows. 100% uses a consistent on-screen size, independent of WoW and ElvUI scaling.", "GameFontHighlight", 44)
    local scaleNotice = text(114, "", "GameFontNormalSmall", 16)
    scaleNotice:Hide()
    slider("textScale", prefix .. "TextScaleSlider", "Planner text size", 150, 100, 150)
    text(220, "Enlarge list and detail text separately from the window. Drag the planner's lower-right corner to resize its layout.", "GameFontHighlight", 44)
    slider("buttonScale", prefix .. "ButtonScaleSlider", "Floating button scale", 274, 75, 200)
    text(344, "Sizes only the floating gryphon button. The minimap button follows your minimap's size.", "GameFontHighlight", 44)

    local function checkbox(key, name, caption, y)
        local control = CreateFrame("CheckButton", name, content, "UICheckButtonTemplate")
        control:SetPoint("TOPLEFT", -4, -y)
        control:SetSize(28, 28)
        control:SetHitRectInsets(0, -270, 0, 0)
        local label = control:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("LEFT", control, "RIGHT", 2, 0)
        label:SetText(caption)
        control:SetScript("OnClick", function(self)
            ns.db[key] = self:GetChecked() == true
            apply()
        end)
        checks[#checks + 1] = { control = control, key = key }
    end

    checkbox("showDestinationTooltips", prefix .. "TooltipCheck", "Show destination tooltips", 394)
    checkbox("showFloatingButton", prefix .. "FloatingCheck", "Show floating button", 432)
    checkbox("showMinimapButton", prefix .. "MinimapCheck", "Show minimap button", 470)
    text(510, "Bottom details remain visible without tooltips. You can always type /pf to open the planner, even with both buttons hidden.", "GameFontHighlight", 44)

    local function button(name, caption, x, width, callback)
        local control = CreateFrame("Button", name, content, "UIPanelButtonTemplate")
        control:SetPoint("TOPLEFT", x, -568)
        control:SetSize(width, 28)
        control:SetText(caption)
        control:SetScript("OnClick", callback)
        return control
    end
    button(prefix .. "OpenPlanner", "Open planner", 0, 140, function() ns.UI.Show() end)
    button(prefix .. "ResetLayout", "Reset layout", 154, 140, function()
        ns.UI.ResetLayout()
        Options.Sync()
    end)
    text(608, "Reset restores sizes, scales, text, positions and visible launcher buttons. Your queued flight, learned paths and recorded times are preserved.", "GameFontHighlightSmall", 42)
    local syncParty = ns.Party and partySettings(content, text, 666)

    local function resizeContent()
        local width = scroll:GetWidth()
        if not finite(width) or width <= 0 then width = 544 end
        width = math.max(280, width - 4)
        content:SetWidth(width)
        for _, label in ipairs(wrapping) do label:SetWidth(width - 8) end
        for _, item in ipairs(sliders) do item.control:SetWidth(math.max(180, math.min(420, width - 88))) end
        if syncParty then syncParty(width) end
    end
    scroll:HookScript("OnSizeChanged", resizeContent)
    local function sync()
        if ns.Layout then ns.Layout.Normalize(ns.db) end
        syncing = true
        for _, item in ipairs(sliders) do
            local value = finite(ns.db[item.key]) and ns.db[item.key] * 100 or 100
            value = math.max(item.minimum, math.min(item.maximum, value))
            item.control:SetValue(value)
            item.control.valueText:SetText(math.floor(value + 0.5) .. "%")
        end
        for _, item in ipairs(checks) do item.control:SetChecked(ns.db[item.key] ~= false) end
        local fit = ns.UI and ns.UI.GetLayoutDiagnostics and ns.UI.GetLayoutDiagnostics()
        if type(fit) == "table" and fit.capped and finite(fit.effectiveScale) and finite(fit.requestedScale) then
            scaleNotice:SetText(string.format("Screen fit: %d%% (requested %d%%)",
                math.floor(fit.effectiveScale * 100 + 0.5), math.floor(fit.requestedScale * 100 + 0.5)))
            scaleNotice:Show()
        else
            scaleNotice:SetText("")
            scaleNotice:Hide()
        end
        syncing = false
        resizeContent()
    end
    container:SetScript("OnShow", sync)
    syncers[#syncers + 1] = sync
    sync()
end

-- Registers the page under the game's Options > AddOns. The standalone
-- window does not depend on it, so a missing Settings API is retried later.
function Options.Init()
    if category then return true end
    if not ns.db or not Settings or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
        or type(Settings.RegisterAddOnCategory) ~= "function" then return false end
    panel = CreateFrame("Frame", "PreflightOptionsPanel", UIParent)
    panel:Hide()
    build(panel, "PreflightOptions")
    category = Settings.RegisterCanvasLayoutCategory(panel, "Preflight Forever")
    Settings.RegisterAddOnCategory(category)
    return true
end

local function place(frame)
    frame:ClearAllPoints()
    local saved = ns.db.settingsPosition
    if type(saved) == "table" and type(saved.point) == "string" and type(saved.relativePoint) == "string"
        and finite(saved.x) and finite(saved.y) then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- A plain movable window. WoW's own settings window returns to the game
-- menu when closed, so it takes two Escapes; this one closes with one.
local function createWindow()
    local frame = CreateFrame("Frame", "PreflightSettingsWindow", UIParent, "BackdropTemplate")
    frame:Hide()
    frame:SetSize(620, 640)
    frame:SetFrameStrata("DIALOG")
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 },
    })
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint(1)
        if point then
            ns.db.settingsPosition = { point = point, relativePoint = relativePoint, x = x, y = y }
        end
    end)
    place(frame)
    build(frame, "PreflightSettings")
    local close = CreateFrame("Button", "PreflightSettingsClose", frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() frame:Hide() end)
    if type(UISpecialFrames) == "table" then
        UISpecialFrames[#UISpecialFrames + 1] = "PreflightSettingsWindow"
    end
    return frame
end

function Options.Open()
    if not ns.db then return false end
    Options.Init()
    window = window or createWindow()
    window:Show()
    return true
end

function Options.Toggle()
    if window and window:IsShown() then
        window:Hide()
        return true
    end
    return Options.Open()
end

function Options.ResetPosition()
    ns.db.settingsPosition = nil
    if window then place(window) end
end
