local _, ns = ...
local Options = {}
ns.Options = Options
local panel, category, syncControls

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

function Options.Sync()
    if syncControls then syncControls() end
end

local function partySettings(content, text)
    text(546, "Party flight requests", "GameFontNormalLarge")
    local instructions = text(572, "You can join from the flight master's zone or from the sender's zone if that master is their closest. You always confirm before replacing a different flight.")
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
        local y = 572 + math.ceil(instructions:GetStringHeight()) + 12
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

function Options.Init()
    if category then return true end
    if not ns.db or not Settings or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
        or type(Settings.RegisterAddOnCategory) ~= "function" then return false end
    if ns.Layout then ns.Layout.Normalize(ns.db) end

    panel = CreateFrame("Frame", "PreflightOptionsPanel", UIParent)
    panel:Hide()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Preflight Forever")

    local description = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    description:SetPoint("TOPLEFT", 16, -46)
    description:SetPoint("TOPRIGHT", -24, -46)
    description:SetJustifyH("LEFT")
    description:SetText("Settings are saved for this character and take effect immediately.")

    -- The settings page stays at the game's normal scale. Only Preflight's
    -- own planner/launcher receive the addon scale, never UIParent or ElvUI.
    local scroll = CreateFrame("ScrollFrame", "PreflightOptionsScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -82)
    scroll:SetPoint("BOTTOMRIGHT", -38, 16)
    local content = CreateFrame("Frame", "PreflightOptionsContent", scroll)
    content:SetSize(540, 534)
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

    slider("uiScale", "PreflightOptionsUIScaleSlider", "Addon UI scale", 0, 75, 200)
    text(70, "100% uses a consistent on-screen size. Preflight scale is independent of WoW and ElvUI; their settings are unchanged.", "GameFontHighlight", 44)
    local scaleNotice = text(114, "", "GameFontNormalSmall", 16)
    scaleNotice:Hide()
    slider("textScale", "PreflightOptionsTextScaleSlider", "Planner text size", 150, 100, 150)
    text(220, "Enlarge list and detail text separately from the window. Drag the planner's lower-right corner to resize its layout.", "GameFontHighlight", 44)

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

    checkbox("showDestinationTooltips", "PreflightOptionsTooltipCheck", "Show destination tooltips", 274)
    checkbox("showFloatingButton", "PreflightOptionsFloatingCheck", "Show floating button", 312)
    checkbox("showMinimapButton", "PreflightOptionsMinimapCheck", "Show minimap button", 350)
    text(390, "Bottom details remain visible without tooltips. You can always type /pf to open the planner, even with both buttons hidden.", "GameFontHighlight", 44)

    local function button(name, caption, x, width, callback)
        local control = CreateFrame("Button", name, content, "UIPanelButtonTemplate")
        control:SetPoint("TOPLEFT", x, -448)
        control:SetSize(width, 28)
        control:SetText(caption)
        control:SetScript("OnClick", callback)
        return control
    end
    button("PreflightOptionsOpenPlanner", "Open planner", 0, 140, function() ns.UI.Show() end)
    button("PreflightOptionsResetLayout", "Reset layout", 154, 140, function()
        ns.UI.ResetLayout()
        Options.Sync()
    end)
    text(488, "Reset restores size, text, positions and visible launcher buttons. Your queued flight, learned paths and recorded times are preserved.", "GameFontHighlightSmall", 42)
    local syncParty = ns.Party and partySettings(content, text)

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
    syncControls = function()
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
    panel:SetScript("OnShow", syncControls)
    syncControls()

    category = Settings.RegisterCanvasLayoutCategory(panel, "Preflight Forever")
    Settings.RegisterAddOnCategory(category)
    return true
end

function Options.Open()
    if not Options.Init() or type(Settings.OpenToCategory) ~= "function" then
        ns.Print("Addon options are not available yet. Try again after loading into the world.")
        return false
    end
    Settings.OpenToCategory(category:GetID())
    return true
end
