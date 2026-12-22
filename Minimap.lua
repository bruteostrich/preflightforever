local _, ns = ...
local Launcher = {}
ns.Minimap = Launcher
local button, elapsed = nil, 0
local gryphon = "Interface\\Icons\\Ability_Mount_Gryphon_01"
local wyvern = "Interface\\Icons\\Ability_Mount_Wyvern_01"

local function number(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return nil end
    end
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge and value or nil
end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

local function positive(value)
    value = number(value)
    return value and value > 0 and value or nil
end

local function shape()
    local value = call(GetMinimapShape)
    return type(value) == "string" and value or "ROUND"
end

-- GetMinimapShape is a minimap-addon convention. A CORNER shape names its
-- round corner; a TRICORNER shape names its square corner.
local function rounded(mapShape, x, y)
    if mapShape == "SQUARE" then return false end
    local horizontal = x < 0 and "LEFT" or "RIGHT"
    local vertical = y < 0 and "BOTTOM" or "TOP"
    local corner = vertical .. horizontal
    if mapShape:sub(1, 7) == "CORNER-" then return mapShape == "CORNER-" .. corner end
    if mapShape:sub(1, 10) == "TRICORNER-" then return mapShape ~= "TRICORNER-" .. corner end
    if mapShape:sub(1, 5) == "SIDE-" then
        return mapShape == "SIDE-" .. horizontal or mapShape == "SIDE-" .. vertical
    end
    return true
end

-- Like other minimap buttons (LibDBIcon), the button inherits the minimap's
-- scale, so it matches its neighbors at any resolution, UI scale or ElvUI
-- minimap size. Offsets are therefore in the minimap's own coordinates.
local function place()
    if not button or not Minimap or type(ns.db) ~= "table" then return false end
    local width = positive(call(Minimap.GetWidth, Minimap))
    local height = positive(call(Minimap.GetHeight, Minimap))
    if not width or not height then return false end
    local angle = number(ns.db.minimapAngle)
    angle = angle and angle % 360 or 225
    ns.db.minimapAngle = angle
    local dx, dy = math.cos(math.rad(angle)), math.sin(math.rad(angle))
    local rx, ry = width / 2 + 4, height / 2 + 4
    local radius
    if rounded(shape(), dx, dy) then
        radius = 1 / math.sqrt((dx / rx) ^ 2 + (dy / ry) ^ 2)
    else
        local tx = math.abs(dx) > 0.000001 and rx / math.abs(dx) or math.huge
        local ty = math.abs(dy) > 0.000001 and ry / math.abs(dy) or math.huge
        radius = math.min(tx, ty)
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", dx * radius, dy * radius)
    local level = number(call(Minimap.GetFrameLevel, Minimap))
    button:SetFrameLevel((level or 1) + 10)
    return true
end

local function hideTooltip()
    if GameTooltip and button and type(GameTooltip.IsOwned) == "function" and GameTooltip:IsOwned(button) then
        GameTooltip:Hide()
    end
end

local function angleFromCursor()
    if not Minimap then return end
    local cx, cy = call(Minimap.GetCenter, Minimap)
    local px, py = call(GetCursorPosition)
    cx, cy, px, py = number(cx), number(cy), number(px), number(py)
    local mapScale = positive(call(Minimap.GetEffectiveScale, Minimap))
    if not cx or not cy or not px or not py or not mapScale then return end
    -- GetCursorPosition reports base UI units (effective scale 1), not
    -- physical pixels; dividing by the minimap's scale gives its coordinates.
    local dx, dy = px / mapScale - cx, py / mapScale - cy
    if dx == 0 and dy == 0 then return end
    -- atan2 is available in WoW's Lua; retain a portable fallback for tests.
    local radians
    if math.atan2 then radians = math.atan2(dy, dx)
    elseif dx > 0 then radians = math.atan(dy / dx)
    elseif dx < 0 then radians = math.atan(dy / dx) + (dy >= 0 and math.pi or -math.pi)
    else radians = dy > 0 and math.pi / 2 or -math.pi / 2 end
    ns.db.minimapAngle = math.deg(radians) % 360
end

function Launcher.ApplySettings()
    if not button then return Launcher.Init() end
    if type(ns.db) ~= "table" then return false end
    local faction = ns.API and call(ns.API.Faction)
    local icon = gryphon
    if faction == 1 and (type(GetFileIDFromPath) ~= "function" or call(GetFileIDFromPath, wyvern)) then icon = wyvern end
    if button.iconPath ~= icon then
        button.iconPath = icon
        button.icon:SetTexture(icon)
    end
    local ready = place()
    button:SetShown(ns.db.showMinimapButton ~= false and ready)
    return ready
end

function Launcher.Init()
    if button then return Launcher.ApplySettings() end
    if type(ns.db) ~= "table" or not Minimap or type(CreateFrame) ~= "function" then return false end
    button = CreateFrame("Button", "PreflightMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:SetClampedToScreen(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(24, 24)
    background:SetPoint("CENTER")
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(22, 22)
    button.icon:SetPoint("CENTER")
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- The tracking ring doesn't clip the square artwork underneath it.
    -- Share one circular cutout so the larger backdrop can't peek past the icon.
    local circle = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
    if button.CreateMaskTexture and button.icon.AddMaskTexture then
        local mask = button:CreateMaskTexture()
        mask:SetAllPoints(button.icon)
        mask:SetTexture(circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        button.icon:AddMaskTexture(mask)
        background:AddMaskTexture(mask)
    elseif button.icon.SetMask then
        button.icon:SetMask(circle)
        background:SetMask(circle)
    end
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", 0, 0)
    button:SetScript("OnMouseDown", function(self) self.dragged = false end)
    button:SetScript("OnDragStart", function(self)
        self.dragged, self.dragging = true, true
        hideTooltip()
        angleFromCursor()
        place()
    end)
    button:SetScript("OnDragStop", function(self)
        angleFromCursor()
        self.dragging = false
        place()
    end)
    button:SetScript("OnClick", function(self, mouseButton)
        if self.dragged then return end
        if mouseButton == "RightButton" then
            if ns.Options then ns.Options.Toggle() end
        elseif ns.Toggle then ns.Toggle() end
    end)
    button:SetScript("OnEnter", function(self)
        if self.dragging or not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Preflight Forever", 1, 0.82, 0)
        GameTooltip:AddLine("Left-click: open flight planner", 1, 1, 1)
        GameTooltip:AddLine("Right-click: addon settings", 1, 1, 1)
        GameTooltip:AddLine("Drag: move around the minimap", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", hideTooltip)
    button:SetScript("OnHide", function(self) self.dragging = false; hideTooltip() end)
    button:SetScript("OnUpdate", function(self, delta)
        if self.dragging then
            angleFromCursor()
            place()
        else
            elapsed = elapsed + delta
            if elapsed >= 0.5 then elapsed = 0; place() end
        end
    end)
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do events:RegisterEvent(event) end
    events:SetScript("OnEvent", function() Launcher.ApplySettings() end)
    return Launcher.ApplySettings()
end
