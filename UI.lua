local _, ns = ...
local UI = {}
ns.UI = UI
local window, launcher, canvas, list, scroll, search, originText, queueText, statusText
local autoCheck, depart, cancel, mapTitle, emptyText, playerPin, playerArrow, emptyListText, mapBackground
local details
local title, destinations, searchHint, autoLabel, settingsButton, partyButton, resizeGrip
local layout, layoutBusy, resizing, dragging
local fontEntries = {}
local pins, rows, tiles, routeLines, routePins = {}, {}, {}, {}, {}
local hoveredWidget, hoveredID, hasMapArt
local taxiDescriptor, activeMapID
local mapWaiting = false
local mapDiagnostics = { mode = "not-opened" }
local mapWidth, mapHeight = 628, 628
local gold = { 1, 0.78, 0.34 }
local green = { 0.35, 0.9, 0.58 }
local grey = { 0.68, 0.71, 0.76 }
local red = { 1, 0.18, 0.16 }
local defaultStatus = "Green: departure   Gray: known   Gold: destination   Red: unknown or unverified"
local taxiIcons = {
    known = "Interface\\TaxiFrame\\UI-Taxi-Icon-White",
    current = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green",
    unknown = "Interface\\TaxiFrame\\UI-Taxi-Icon-Red",
    intermediate = "Interface\\TaxiFrame\\UI-Taxi-Icon-Nub",
}

local function label(parent, size, color)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetFont(STANDARD_TEXT_FONT, size)
    text:SetJustifyH("LEFT")
    text:SetTextColor(unpack(color or { 0.9, 0.91, 0.93 }))
    if window then fontEntries[#fontEntries + 1] = { text = text, size = size } end
    return text
end

local function backdrop(frame, background, border)
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    frame:SetBackdropColor(unpack(background or { 0.045, 0.055, 0.075, 0.97 }))
    frame:SetBackdropBorderColor(unpack(border or { 0.33, 0.29, 0.2, 1 }))
end

local function button(parent, text, width, action)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 25)
    b:SetText(text)
    b:SetScript("OnClick", action)
    if type(b.GetFontString) == "function" then
        fontEntries[#fontEntries + 1] = { text = b:GetFontString(), size = 14 }
    end
    return b
end

local function addQueueHints(queue)
    if queue and queue.pendingVerification then
        GameTooltip:AddLine("Preflight will check this route at the flight master before takeoff.", 1, 0.82, 0.3, true)
    end
    if queue and queue.partyShare and ns.Party.InGroup() then
        GameTooltip:AddLine("Also clears this flight for party members who accepted it and haven't departed.", 1, 0.82, 0.3, true)
    elseif queue and queue.partyAccepted then
        GameTooltip:AddLine("Only clears your flight. The rest of the party keeps theirs.", 1, 1, 1, true)
    end
end

local function screenMetrics()
    local width, height, scale = UIParent:GetWidth(), UIParent:GetHeight(), UIParent:GetEffectiveScale()
    local physicalWidth, physicalHeight
    if type(GetPhysicalScreenSize) == "function" then
        local ok, w, h = pcall(GetPhysicalScreenSize)
        if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
            physicalWidth, physicalHeight = w, h
        end
    end
    return width, height, scale, physicalWidth, physicalHeight
end

local function physicalFactor()
    local _, height, scale, _, physicalHeight = screenMetrics()
    return physicalHeight and physicalHeight / (height * scale) or 1
end

local function restore(frame, saved, fallbackX, fallbackY)
    frame:ClearAllPoints()
    if type(saved) == "table" and type(saved.x) == "number" and type(saved.y) == "number" then
        local factor = saved.physical and frame:GetEffectiveScale() * physicalFactor() or 1
        frame:SetPoint("CENTER", UIParent, "CENTER", saved.x / factor, saved.y / factor)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", fallbackX or 0, fallbackY or 0)
    end
end

local function savePosition(frame, key)
    -- GetCenter is in this frame's scale, while UIParent's center is in its own.
    local x, y = frame:GetCenter()
    local px, py = UIParent:GetCenter()
    if not x or not px then return end
    local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    local pixels = frame:GetEffectiveScale() * physicalFactor()
    ns.db[key] = { x = (x - px * ratio) * pixels, y = (y - py * ratio) * pixels, physical = true }
end

local function originNote(node)
    if node.learned == true and not node.locked then return "" end
    return node.unverified and " (unverified)" or " (undiscovered)"
end

local function nodeStatus(node)
    if ns.origin and node.id == ns.origin.id then
        local info = ns.preview and ns.preview.departureInfo
        local label = info and info.mode == "party-flight" and "Party departure" or "Closest flight master"
        return label .. originNote(node), green
    end
    if node.unverified then return "Unverified flight point", red end
    if node.learned ~= true or node.locked then return "Unknown flight point", red end
    local map = ns.preview and ns.db.maps[ns.preview.mapID]
    local origins = type(map) == "table" and map.origins
    local origin = type(origins) == "table" and ns.origin and origins[ns.origin.id]
    if type(origin) == "table" and type(origin.reachable) == "table" and origin.reachable[node.id] then
        return "Route seen at this flight master", grey
    end
    return "Known destination", grey
end

local function paintPin(pin)
    local node = pin.node
    if not node then return end
    local origin = ns.origin and ns.origin.id == node.id
    local known = node.learned == true and not node.locked
    local selected = known and ns.db.queue and ns.db.queue.destinationID == node.id
    local hovered = known and pin.selectable and hoveredID == node.id
    local texture = origin and taxiIcons.current or (known and taxiIcons.known or taxiIcons.unknown)
    pin.icon:SetTexture(texture)
    pin.icon:SetVertexColor(unpack((not origin and (selected or hovered)) and gold or { 1, 1, 1 }))
    pin:SetSize(selected and 23 or 17, selected and 23 or 17)
end

local function mapPosition(point)
    if taxiDescriptor and ns.TaxiMap then return ns.TaxiMap.Project(activeMapID, point) end
    if type(point) == "table" and type(point.x) == "number" and type(point.y) == "number"
        and point.x >= 0 and point.x <= 1 and point.y >= 0 and point.y <= 1 then return point.x, point.y end
end

local function hideRoute()
    for _, line in ipairs(routeLines) do line:Hide() end
    for _, pin in ipairs(routePins) do pin:Hide() end
    for _, pin in ipairs(pins) do paintPin(pin) end
end

local function resetDetails()
    if not details then return end
    details.title:SetText("ROUTE PREVIEW")
    details.title:SetTextColor(unpack(gold))
    details.time:SetText("")
    details.route:SetText("Hover a destination to preview its route and travel time.")
    details.route:SetTextColor(unpack(grey))
    statusText:SetText(defaultStatus)
end

local function clearHover(self)
    if self and hoveredWidget ~= self then return end
    hoveredWidget, hoveredID = nil, nil
    hideRoute()
    GameTooltip:Hide()
    resetDetails()
end

local function drawRoute(route)
    hideRoute()
    if not hasMapArt or not route then return end
    local positions = {}
    for i, point in ipairs(route.points) do
        local x, y = mapPosition(point)
        if not x then return end
        positions[i] = { x = x * mapWidth, y = y * mapHeight }
    end
    local used = 0
    local function stroke(x1, y1, x2, y2, thickness, color)
        used = used + 1
        local line = routeLines[used]
        if not line then line = canvas:CreateLine(nil, "OVERLAY"); routeLines[used] = line end
        line:SetThickness(thickness)
        line:SetColorTexture(unpack(color or { 0.86, 0.82, 0.65, 1 }))
        line:SetStartPoint("TOPLEFT", canvas, x1, -y1)
        line:SetEndPoint("TOPLEFT", canvas, x2, -y2)
        line:Show()
    end
    for i = 2, #route.points do
        local a, b = positions[i - 1], positions[i]
        local x1, y1, x2, y2 = a.x, a.y, b.x, b.y
        local dx, dy = x2 - x1, y2 - y1
        local length = math.sqrt(dx * dx + dy * dy)
        if length > 1 then
            stroke(x1, y1, x2, y2, 3, { 0.06, 0.05, 0.03, 1 })
            stroke(x1, y1, x2, y2, 1)
            local ux, uy = dx / length, dy / length
            -- Repeated chevrons show the actual direction through every stop.
            local arrows = math.max(1, math.min(32, math.floor(length / 42)))
            local size = math.min(6, length / 4)
            for j = 1, arrows do
                local t = j / (arrows + 1)
                local x, y = x1 + dx * t, y1 + dy * t
                stroke(x - ux * size - uy * size * 0.65, y - uy * size + ux * size * 0.65, x, y, 2)
                stroke(x - ux * size + uy * size * 0.65, y - uy * size - ux * size * 0.65, x, y, 2)
            end
        end
    end
    -- Native maps reveal otherwise unavailable intermediate stops only while
    -- their route is highlighted. These are markers, never new destinations.
    local usedPins = 0
    for i = 2, #route.points - 1 do
        local point, found = route.points[i], nil
        for _, pin in ipairs(pins) do
            if pin:IsShown() and pin.node and pin.node.id == point.id then found = pin; break end
        end
        if found then
            found.icon:SetTexture(found.node.learned == true and taxiIcons.known or taxiIcons.intermediate)
            found.icon:SetVertexColor(1, 1, 1)
        else
            usedPins = usedPins + 1
            local pin = routePins[usedPins]
            if not pin then
                pin = CreateFrame("Frame", nil, canvas)
                pin:SetSize(14, 14)
                pin:SetFrameLevel(canvas:GetFrameLevel() + 5)
                pin.icon = pin:CreateTexture(nil, "ARTWORK")
                pin.icon:SetAllPoints()
                pin.icon:SetTexture(taxiIcons.intermediate)
                routePins[usedPins] = pin
            end
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", canvas, "TOPLEFT", positions[i].x, -positions[i].y)
            pin:Show()
        end
    end
end

local function coinText(copper)
    if type(GetCoinTextureString) == "function" then
        local ok, text = pcall(GetCoinTextureString, copper)
        if ok and type(text) == "string" then return text end
    end
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function showNodeDetails(self)
    local node = self.node
    if not node then return end
    hoveredWidget, hoveredID = self, node.id
    hideRoute()
    -- The tooltip is optional; the bottom details and route stay active.
    local showTooltip = ns.db.showDestinationTooltips ~= false
    if showTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(node.name, 1, 0.82, 0)
    else
        GameTooltip:Hide()
    end
    local function tooltipLine(...)
        if showTooltip then GameTooltip:AddLine(...) end
    end
    local state, color = nodeStatus(node)
    details.title:SetText(node.name)
    details.title:SetTextColor(unpack(color))
    details.time:SetText(state)
    details.time:SetTextColor(unpack(color))
    details.route:SetTextColor(0.83, 0.84, 0.87)
    statusText:SetText("")
    if ns.origin and ns.Model.CanPlan(ns.origin, node) then
        local route = ns.Model.GetRoute(ns.db, ns.preview.mapID, ns.origin.id, node.id)
        if (not route or route.stale) and ns.Routes then
            local estimated = ns.Routes.Estimate(ns.preview, ns.origin.id, node.id)
            if estimated then
                -- A measured time belongs to its exact stop chain, even
                -- when its original capture needs a fresh native check.
                if route and route.key == estimated.key then
                    estimated.duration, estimated.durationSource = route.duration, route.durationSource
                end
                route = estimated
            end
        end
        local duration, source = route and route.duration, route and route.durationSource
        if not duration and ns.Timings then
            duration, source = ns.Timings.Lookup(ns.preview.faction, ns.preview.mapID, ns.origin.id, node.id, route)
        end
        local fare, estimatedFare
        if ns.Fares then
            fare, estimatedFare = ns.Fares.Lookup(ns.preview, ns.origin.id, node.id, route, ns.taxiOpen and ns.live or nil)
        end
        if fare then
            tooltipLine((estimatedFare and "Estimated fare: " or "") .. coinText(fare), 1, 1, 1)
        else
            tooltipLine("Fare: available at flight master", 0.7, 0.7, 0.7)
        end
        if duration then
            local speed = ns.API.GetFlightSpeedFactor and ns.API.GetFlightSpeedFactor() or 1
            local seconds = math.ceil(duration / speed)
            details.time:SetText(string.format("Flight time: ~%dm %02ds", math.floor(seconds / 60), seconds % 60))
            details.time:SetTextColor(unpack(gold))
            tooltipLine(string.format("Flight time: ~%d:%02d", math.floor(seconds / 60), seconds % 60), 1, 1, 1)
        else
            details.time:SetText("Flight time: not recorded yet")
            tooltipLine("Flight time: not recorded yet", 0.7, 0.7, 0.7)
        end
        local notes = {}
        if duration then notes[#notes + 1] = source or "Estimated travel time" end
        if fare then notes[#notes + 1] = (estimatedFare and "Estimated fare: " or "Fare: ") .. coinText(fare) end
        if route then
            drawRoute(route)
            local names = {}
            for _, point in ipairs(route.points) do names[#names + 1] = point.name or ("Flight point #" .. point.id) end
            local prefix = route.estimated and "Estimated route: " or (route.stale and "Previously recorded route: " or "Route: ")
            details.route:SetText(prefix .. table.concat(names, " > "))
            if route.estimated then
                notes[#notes + 1] = "Estimated stops; the flight master's route may differ."
            elseif route.stale then
                notes[#notes + 1] = "Revisit this flight master to refresh the recorded route."
            end
        else
            details.route:SetText("No connected route is available in the bundled data. Open " .. ns.origin.name .. "'s flight map to record it.")
        end
        notes[#notes + 1] = "Click to queue from " .. ns.origin.name .. "."
        statusText:SetText(table.concat(notes, "  |  "))
    elseif ns.origin and node.id == ns.origin.id then
        tooltipLine(state, 0.4, 1, 0.4, true)
        details.route:SetText((node.learned == true and not node.locked) and "Hover a destination to preview a flight from here."
            or "Flights leave from here. Talking to this flight master discovers it if you haven't already.")
    elseif node.learned ~= true or node.locked then
        tooltipLine(state, 1, 0.3, 0.3, true)
        details.route:SetText(node.unverified
            and "The remote API cannot confirm this point. Open a flight master's normal map to verify your known destinations."
            or "This flight point is marked unknown. Discover it to select it.")
        details.route:SetTextColor(1, 0.35, 0.3)
    else
        tooltipLine(state, 0.8, 0.8, 0.8, true)
        details.route:SetText(ns.origin and "Hover a destination to preview a flight from here."
            or "No departure flight master is available here.")
    end
    if showTooltip then GameTooltip:Show() end
end

local gryphonIcon = "Interface\\Icons\\Ability_Mount_Gryphon_01"
local wyvernIcon = "Interface\\Icons\\Ability_Mount_Wyvern_01"

-- Horde flies wind riders; keep the gryphon if this client lacks that icon.
local function updateLauncherIcon(faction)
    faction = faction or (ns.API.Faction and ns.API.Faction())
    local path = gryphonIcon
    if faction == 1 then
        local ok, fileID = true, true
        if type(GetFileIDFromPath) == "function" then ok, fileID = pcall(GetFileIDFromPath, wyvernIcon) end
        if ok and fileID then path = wyvernIcon end
    end
    if launcher.iconPath ~= path then
        launcher.iconPath = path
        launcher.icon:SetTexture(path)
    end
end

-- While in the air, the time left is written over the dimmed button icon.
local function updateCountdown()
    local remaining = ns.Tracker and ns.Tracker.Remaining and ns.Tracker.Remaining()
    if remaining then
        local seconds = math.ceil(remaining)
        launcher.countdown:SetText(string.format("%d:%02d", math.floor(seconds / 60), seconds % 60))
        if not launcher.countdown:IsShown() then
            launcher.countdown:Show()
            launcher.icon:SetVertexColor(0.45, 0.45, 0.45)
        end
    elseif launcher.countdown:IsShown() then
        launcher.countdown:Hide()
        launcher.icon:SetVertexColor(1, 1, 1)
    end
end

local function turnPlayerArrow()
    local facing = ns.API.Facing and ns.API.Facing()
    if facing and playerArrow.SetRotation then playerArrow:SetRotation(facing) end
end

local function makePin()
    local pin = CreateFrame("Button", nil, canvas)
    pin:SetSize(17, 17)
    pin:SetFrameLevel(canvas:GetFrameLevel() + 5)
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    pin.icon:SetTexture(taxiIcons.known)
    pin:SetHighlightTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight", "ADD")
    pin:SetMotionScriptsWhileDisabled(true)
    pin:SetScript("OnEnter", showNodeDetails)
    pin:SetScript("OnLeave", clearHover)
    pin:SetScript("OnClick", function(self) if self.selectable then ns.Queue(self.node) end end)
    return pin
end

local function place(widget, parent, x, y, width, height)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    if width and height then widget:SetSize(width, height)
    elseif width then widget:SetWidth(width) end
end

local function applyFont(entry, factor)
    if not entry.text then return end
    local face, flags = STANDARD_TEXT_FONT, nil
    if GameFontNormal and type(GameFontNormal.GetFont) == "function" then
        local nativeFace, _, nativeFlags = GameFontNormal:GetFont()
        face, flags = nativeFace or face, nativeFlags
    end
    entry.text:SetFont(face, math.floor(entry.size * factor + 0.5), flags)
end

local function layoutRow(row, index)
    if not layout then return end
    local factor = layout.fontScale
    local width = layout.listWidth - 22 -- leave room for the native scrollbar
    place(row, list, 0, (index - 1) * (layout.rowHeight + layout.rowGap), width, layout.rowHeight)
    place(row.name, row, 6, 5, width - 12, 20 * factor)
    place(row.state, row, 6, 7 + 20 * factor, width - 12, 17 * factor)
end

local function applyLayout()
    if layoutBusy or not window or not details or not ns.Layout then return end
    local w, h, parentScale, physicalWidth, physicalHeight = screenMetrics()
    local nextLayout = ns.Layout.Compute(w, h, parentScale, ns.db, physicalWidth, physicalHeight)
    local changed = not layout or layout.width ~= nextLayout.width or layout.height ~= nextLayout.height
        or layout.scale ~= nextLayout.scale or layout.fontScale ~= nextLayout.fontScale
        or layout.availableWidth ~= nextLayout.availableWidth or layout.availableHeight ~= nextLayout.availableHeight
        or layout.buttonScale ~= nextLayout.buttonScale
    local reposition = not layout or layout.scale ~= nextLayout.scale
    local moveButton = not layout or layout.buttonScale ~= nextLayout.buttonScale
    layout = nextLayout
    if not changed then return end
    layoutBusy = true
    window:SetScale(layout.scale)
    window:SetSize(layout.width, layout.height)
    if type(window.SetResizeBounds) == "function" then
        window:SetResizeBounds(layout.minWidth, layout.minHeight, layout.maxWidth, layout.maxHeight)
    end
    -- Only our own frames get a scale. The shared GameTooltip and ElvUI are
    -- deliberately left on the user's normal game/tooltip settings.
    -- The floating button has its own scale, separate from the planner's.
    launcher:SetScale(layout.buttonScale)
    if reposition and not dragging and not resizing then restore(window, ns.db.windowPosition) end
    if moveButton and not launcher.dragging then restore(launcher, ns.db.buttonPosition, -180, -100) end
    for _, entry in ipairs(fontEntries) do applyFont(entry, layout.fontScale) end
    local p, f = layout.padding, layout.fontScale
    place(originText, window, p, layout.originY, layout.width - 2 * p, layout.originHeight)
    place(mapTitle, window, p, layout.headingsY, layout.mapBoxSize, layout.headingsHeight)
    place(destinations, window, layout.listX, layout.headingsY, layout.listWidth, layout.headingsHeight)
    place(canvas, window, layout.canvasX, layout.canvasY, layout.mapBoxSize, layout.mapBoxSize)
    emptyText:SetWidth(math.max(80, layout.mapBoxSize - 20))
    place(search, window, layout.listX + 6, layout.searchY, layout.listWidth - 6, layout.searchHeight)
    if type(search.SetFont) == "function" then applyFont({ text = search, size = 16 }, f) end
    place(scroll, window, layout.listX, layout.scrollY, layout.listWidth - 22, layout.scrollHeight)
    list:SetWidth(layout.listWidth - 22)
    place(emptyListText, window, layout.listX + 6, layout.scrollY + 8, layout.listWidth - 34)
    for i, row in ipairs(rows) do layoutRow(row, i) end
    place(details, window, p, layout.detailsY, layout.width - 2 * p, layout.detailsHeight)
    local inset = layout.detailsPadding
    place(details.title, details, inset, inset, layout.detailsTitleWidth, layout.detailsTitleHeight)
    place(details.time, details, layout.detailsStacked and inset or (layout.width - 2 * p - inset - layout.detailsTimeWidth),
        layout.detailsTimeY, layout.detailsTimeWidth, layout.detailsTitleHeight)
    details.time:SetJustifyH(layout.detailsStacked and "LEFT" or "RIGHT")
    place(details.route, details, inset, layout.detailsRouteY, layout.width - 2 * p - 2 * inset, layout.detailsRouteHeight)
    place(statusText, details, inset, layout.detailsNoteY, layout.width - 2 * p - 2 * inset, layout.detailsNoteHeight)
    local partyWidth, partyHeight = 120 * f, 26 * f
    place(partyButton, window, layout.width - p - partyWidth,
        layout.queueY - (partyHeight - layout.queueHeight) / 2, partyWidth, partyHeight)
    place(queueText, window, p, layout.queueY, layout.width - 2 * p, layout.queueHeight)
    -- Keep all four controls reachable at the minimum width. Shift guidance
    -- is in the checkbox tooltip rather than a long, shrinking label.
    local settingsWidth, cancelWidth, departWidth = 92 * f, 108 * f, 116 * f
    local controlY, controlH = layout.controlsY, layout.controlHeight
    place(autoCheck, window, p, controlY, 26 * f, controlH)
    place(autoLabel, autoCheck, 28 * f, 0, 94 * f, controlH)
    autoLabel:SetJustifyV("MIDDLE")
    local right = layout.width - p - 16
    place(depart, window, right - departWidth, controlY, departWidth, controlH)
    place(cancel, window, right - departWidth - layout.gap - cancelWidth, controlY, cancelWidth, controlH)
    place(settingsButton, window, right - departWidth - 2 * layout.gap - cancelWidth - settingsWidth,
        controlY, settingsWidth, controlH)
    layoutBusy = false
end

-- Roster and reply events can arrive with the planner closed. Only refresh
-- party controls here, without re-querying taxi nodes or disturbing a hover.
function UI.UpdateParty()
    if not partyButton or not layout then return end
    local queue = ns.db.queue
    local show = ns.Party and queue and not queue.pendingVerification and ns.Party.IsGrouped() or false
    local deciding = ns.Party and ns.Party.GetChange()
    partyButton:SetShown(show)
    partyButton:SetEnabled(show and not ns.attempt and not deciding)
    local ready = ns.taxiOpen and queue and ns.live and ns.Model.ResolveQueue(queue, ns.live, ns.API.Context())
    depart:SetEnabled(ready ~= nil and ready ~= false and not ns.attempt and not deciding)
    local reserved = show and (partyButton:GetWidth() + layout.gap) or 0
    queueText:SetWidth(layout.width - 2 * layout.padding - reserved)
    if ns.PartyUI and ns.Party then ns.PartyUI.Update(layout) end
end

function UI.ApplySettings()
    if ns.Layout then ns.Layout.Normalize(ns.db) end
    applyLayout()
    if launcher then launcher:SetShown(ns.db.showFloatingButton ~= false) end
    if ns.Minimap then ns.Minimap.ApplySettings() end
    if ns.Refresh then ns.Refresh() end
    if ns.Options and ns.Options.Sync then ns.Options.Sync() end
end

function UI.GetLayoutDiagnostics()
    local result = {}
    for key, value in pairs(layout or {}) do result[key] = value end
    return result
end

local function drawMap(mapID)
    mapWaiting = false
    activeMapID = mapID
    taxiDescriptor = ns.TaxiMap and ns.TaxiMap.GetDescriptor(mapID)
    local displayMapID = taxiDescriptor and taxiDescriptor.mapID or mapID
    mapDiagnostics = { mapID = mapID, displayMapID = displayMapID, taxiArt = taxiDescriptor ~= nil,
        mode = "unavailable", textureCount = 0, expectedTextures = 0, loadedTextures = 0 }
    if C_Map and type(C_Map.GetMapArtID) == "function" then
        local available, artID = pcall(C_Map.GetMapArtID, displayMapID)
        if available and type(artID) == "number" then mapDiagnostics.artID = artID end
    end
    local ok, layers = false, nil
    if C_Map and type(C_Map.GetMapArtLayers) == "function" then
        ok, layers = pcall(C_Map.GetMapArtLayers, displayMapID)
    end
    if not ok or type(layers) ~= "table" then layers = nil end
    local layer, textures, columns, rowCount
    local function positive(value)
        return type(value) == "number" and value == value and value > 0 and value < math.huge
    end
    -- Do not call a partial texture list a complete map. Another resolution
    -- layer may already be available while the first one is being populated.
    for index, candidate in ipairs(layers or {}) do
        if type(candidate) == "table" and positive(candidate.layerWidth) and positive(candidate.layerHeight)
            and positive(candidate.tileWidth) and positive(candidate.tileHeight)
            and type(C_Map.GetMapArtLayerTextures) == "function" then
            local cols = math.ceil(candidate.layerWidth / candidate.tileWidth)
            local rows = math.ceil(candidate.layerHeight / candidate.tileHeight)
            if cols * rows <= 1024 then
                local available, files = pcall(C_Map.GetMapArtLayerTextures, displayMapID, index)
                local complete = available and type(files) == "table"
                local validCount = 0
                if complete then
                    for i = 1, cols * rows do
                        if positive(files[i]) and files[i] == math.floor(files[i]) then
                            validCount = validCount + 1
                        else
                            complete = false
                        end
                    end
                end
                if mapDiagnostics.expectedTextures == 0 or complete then
                    mapDiagnostics.layerIndex, mapDiagnostics.textureCount, mapDiagnostics.expectedTextures = index, validCount, cols * rows
                    mapDiagnostics.layerWidth, mapDiagnostics.layerHeight = candidate.layerWidth, candidate.layerHeight
                    mapDiagnostics.tileWidth, mapDiagnostics.tileHeight = candidate.tileWidth, candidate.tileHeight
                end
                if complete then layer, textures, columns, rowCount = candidate, files, cols, rows; break end
            end
        end
    end
    if not layer and taxiDescriptor then
        -- These are the actual single-tile taxi-map assets from the client
        -- tables, available even before a flight-master interaction.
        layer = { layerWidth = 512, layerHeight = 512, tileWidth = 512, tileHeight = 512 }
        textures, columns, rowCount = { taxiDescriptor.fileID }, 1, 1
        mapDiagnostics.layerIndex, mapDiagnostics.textureCount, mapDiagnostics.expectedTextures = 1, 1, 1
        mapDiagnostics.layerWidth, mapDiagnostics.layerHeight = 512, 512
        mapDiagnostics.tileWidth, mapDiagnostics.tileHeight = 512, 512
    end
    if not layer then
        mapDiagnostics.reason = "No complete map-art layer was returned."
        for _, texture in ipairs(tiles) do texture:Hide() end
        mapBackground:Hide()
        local size = layout and layout.mapBoxSize or 628
        canvas:SetSize(size, size)
        mapWidth, mapHeight = size, size
        return false
    end

    -- Blizzard's map has a parchment/sea background under transparent map
    -- areas. The dark panel backdrop is not a substitute for that map art.
    local atlas = "AdventureMap_TileBg"
    if type(C_Map.GetMapArtBackgroundAtlas) == "function" then
        local available, value = pcall(C_Map.GetMapArtBackgroundAtlas, displayMapID)
        if available and type(value) == "string" and value ~= "" then atlas = value end
    end
    if mapBackground.preflightAtlas ~= atlas then
        local assigned = pcall(mapBackground.SetAtlas, mapBackground, atlas)
        mapBackground.preflightAtlas = assigned and atlas or nil
    end
    mapBackground:SetShown(not taxiDescriptor and mapBackground.preflightAtlas ~= nil)
    mapDiagnostics.backgroundAtlas = not taxiDescriptor and mapBackground.preflightAtlas or nil

    local box = layout and layout.mapBoxSize or 628
    local scale = math.min(box / layer.layerWidth, box / layer.layerHeight)
    mapWidth, mapHeight = layer.layerWidth * scale, layer.layerHeight * scale
    canvas:SetSize(mapWidth, mapHeight)
    local count = 0
    for row = 1, rowCount do
        for column = 1, columns do
            count = count + 1
            local texture = tiles[count]
            if not texture then
                -- BackdropTemplate's opaque Center is BACKGROUND too; map
                -- tiles need an explicit layer above it, below pins/routes.
                texture = canvas:CreateTexture(nil, "ARTWORK")
                tiles[count] = texture
            end
            local left, top = (column - 1) * layer.tileWidth, (row - 1) * layer.tileHeight
            local width = math.min(layer.tileWidth, layer.layerWidth - left)
            local height = math.min(layer.tileHeight, layer.layerHeight - top)
            texture:ClearAllPoints()
            texture:SetPoint("TOPLEFT", canvas, "TOPLEFT", left * scale, -top * scale)
            texture:SetSize(width * scale, height * scale)
            texture:SetTexCoord(0, width / layer.tileWidth, 0, height / layer.tileHeight)
            if texture.preflightFileID ~= textures[count] then
                texture:SetTexture(textures[count], nil, nil, "TRILINEAR")
                texture.preflightFileID = textures[count]
            end
            texture:SetVertexColor(1, 1, 1)
            local ready = true
            if type(texture.IsObjectLoaded) == "function" then
                local checked, loaded = pcall(texture.IsObjectLoaded, texture)
                ready = checked and loaded
            end
            if ready then mapDiagnostics.loadedTextures = mapDiagnostics.loadedTextures + 1 else mapWaiting = true end
        end
    end
    -- Blizzard keeps requested tiles shown at zero alpha until the entire
    -- layer is resident. Match that streaming lifecycle while concealing
    -- incomplete art, instead of hiding the requested textures.
    for i, texture in ipairs(tiles) do
        texture:SetAlpha(mapWaiting and 0 or 1)
        texture:SetShown(i <= count)
    end
    if mapWaiting then
        mapDiagnostics.mode, mapDiagnostics.reason = "loading", "Map texture files are still loading."
        return false, "Map textures are loading; you can still use the destination list."
    end
    mapDiagnostics.mode = "ready"
    return true
end

function UI.GetMapDiagnostics()
    local snapshot = {}
    for key, value in pairs(mapDiagnostics) do snapshot[key] = value end
    return snapshot
end

local function makeRow(index)
    local row = CreateFrame("Button", nil, list)
    row:SetSize(250, 43)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * 45)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.name = label(row, 16)
    row.name:SetPoint("TOPLEFT", 6, -6)
    row.name:SetWidth(238)
    row.name:SetMaxLines(1)
    row.state = label(row, 13, grey)
    row.state:SetPoint("TOPLEFT", 6, -24)
    row.state:SetWidth(238)
    row.state:SetMaxLines(1)
    row:SetScript("OnEnter", showNodeDetails)
    row:SetScript("OnLeave", clearHover)
    row:SetScript("OnClick", function(self) if self.selectable then ns.Queue(self.node) end end)
    layoutRow(row, index)
    if layout then
        applyFont({ text = row.name, size = 16 }, layout.fontScale)
        applyFont({ text = row.state, size = 13 }, layout.fontScale)
    end
    return row
end

function UI.Render(preview, origin, distance, reason)
    if not window then return end
    applyLayout()
    updateLauncherIcon(preview and preview.faction)
    defaultStatus = preview and preview.warning or reason
        or "Green: departure   Gray: known   Gold: destination   Red: unknown or unverified"
    if preview and not origin and preview.departureInfo then
        defaultStatus = preview.departureInfo.reason or "No flight master is available in this zone or its connected neighbors."
    end
    if not hoveredWidget then resetDetails() end
    local queue = ns.db.queue
    launcher.queued:SetShown(queue ~= nil)
    autoCheck:SetChecked(ns.db.autoDepart)
    if queue then
        local prefix = queue.pendingVerification and "QUEUED (unverified)  " or "QUEUED  "
        queueText:SetText(prefix .. queue.sourceName .. "  >  " .. queue.destinationName)
    else
        queueText:SetText("Choose a destination on the map to queue your next flight.")
    end
    cancel:SetEnabled(queue ~= nil)
    UI.UpdateParty()
    playerPin:Hide()
    if not preview then
        mapWaiting, hasMapArt = false, false
        mapDiagnostics = { mode = "unavailable", textureCount = 0, expectedTextures = 0, loadedTextures = 0,
            reason = reason or "No map preview is available here." }
        clearHover()
        for _, pin in ipairs(pins) do pin:Hide() end
        for _, row in ipairs(rows) do row:Hide() end
        for _, tile in ipairs(tiles) do tile:Hide() end
        mapBackground:Hide()
        mapTitle:SetText("FLIGHT PLANNER")
        originText:SetText("Closest flight master unavailable")
        statusText:SetText(reason or "Move outdoors and open the planner again.")
        emptyText:SetText(reason or "Flight data is unavailable here.")
        emptyText:Show()
        list:SetHeight(1)
        emptyListText:SetText("No known destinations available here.")
        emptyListText:Show()
        return
    end
    mapTitle:SetText(string.upper(preview.mapName or "Flight planner"))
    local departureInfo = preview.departureInfo
    local mode = departureInfo and departureInfo.mode
    local distanceLabel = (mode == "zone-distance" and " yd (map distance)")
        or (mode == "continent-distance" and " yd (map distance, outside connected zones)") or " yd"
    local label = mode == "at-flight-master" and "At: " or mode == "party-flight" and "Party departure: " or "Closest: "
    originText:SetText(origin and (label
        .. origin.name .. originNote(origin)
        .. (distance and distance > 0 and ("  ~" .. math.floor(distance + 0.5) .. distanceLabel) or ""))
        or (departureInfo and departureInfo.reason) or "No flight master is available on this map")
    local art, artReason = drawMap(preview.mapID)
    hasMapArt = art
    emptyText:SetText(art and "No flight points are available yet. Visit a flight master to record its map." or artReason or "Map art unavailable; choose a destination from the list.")
    emptyText:SetShown(not art or #preview.nodes == 0)
    local filter = (search:GetText() or ""):lower()
    local visible = {}
    local pinCount = 0
    for _, node in ipairs(preview.nodes) do
        if not node.transition and (not node.faction or node.faction == 0 or node.faction == preview.faction) then
            local state, color = nodeStatus(node)
            local x, y = mapPosition(node)
            if art and x then
                pinCount = pinCount + 1
                local pin = pins[pinCount]
                if not pin then pin = makePin(); pins[pinCount] = pin end
                pin.node = node
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", canvas, "TOPLEFT", x * mapWidth, -y * mapHeight)
                pin.selectable = origin and ns.Model.CanPlan(origin, node) or false
                pin:SetEnabled(pin.selectable)
                paintPin(pin)
                pin:Show()
            end
            if node.learned == true and not node.locked and (not origin or origin.id ~= node.id)
                and (filter == "" or node.name:lower():find(filter, 1, true)) then
                visible[#visible + 1] = { node = node, state = state, color = color }
            end
        end
    end
    table.sort(visible, function(a, b) return a.node.name < b.node.name end)
    for i, item in ipairs(visible) do
        local row = rows[i]
        if not row then row = makeRow(i); rows[i] = row end
        row.node = item.node
        row.selectable = origin and ns.Model.CanPlan(origin, item.node) or false
        row:SetEnabled(row.selectable)
        local selected = queue and queue.destinationID == item.node.id
        row.name:SetText((selected and "> " or "") .. item.node.name)
        row.name:SetTextColor(unpack(selected and gold or item.color))
        row.state:SetText(item.state)
        row:Show()
    end
    for i = pinCount + 1, #pins do pins[i]:Hide() end
    for i = #visible + 1, #rows do rows[i]:Hide() end
    emptyListText:SetText(filter ~= "" and "No matching known destinations."
        or (preview.needsFlightSync and "Open a flight master's map to refresh unavailable discovery data." or "No known destinations available here."))
    emptyListText:SetShown(#visible == 0)
    local step = layout and (layout.rowHeight + layout.rowGap) or 45
    list:SetHeight(math.max(1, #visible * step))
    local maxScroll = math.max(0, list:GetHeight() - scroll:GetHeight())
    if scroll:GetVerticalScroll() > maxScroll then scroll:SetVerticalScroll(maxScroll) end
    local player = preview.player
    local playerX, playerY = mapPosition(player)
    if art and playerX then
        playerPin:ClearAllPoints()
        playerPin:SetPoint("CENTER", canvas, "TOPLEFT", playerX * mapWidth, -playerY * mapHeight)
        turnPlayerArrow()
        playerPin:Show()
    end
    if hoveredWidget then
        if hoveredWidget:IsShown() and hoveredWidget.node and hoveredWidget.node.id == hoveredID then
            showNodeDetails(hoveredWidget)
        else
            clearHover()
        end
    end
end

function UI.Show() applyLayout(); window:Show(); ns.Refresh() end
function UI.Hide() clearHover(); window:Hide() end
function UI.Toggle() if window:IsShown() then UI.Hide() else UI.Show() end end
function UI.ResetPosition()
    ns.db.buttonPosition, ns.db.windowPosition = nil, nil
    restore(launcher, nil, -180, -100)
    restore(window)
    ns.Print("Button and planner positions reset.")
end

function UI.ResetLayout()
    ns.db.uiScale, ns.db.buttonScale, ns.db.textScale, ns.db.windowSize = nil, nil, nil, nil
    ns.db.buttonPosition, ns.db.windowPosition, ns.db.minimapAngle = nil, nil, nil
    if ns.Options and ns.Options.ResetPosition then ns.Options.ResetPosition() end
    ns.db.showFloatingButton, ns.db.showMinimapButton = true, true
    layout = nil
    UI.ApplySettings()
    if ns.Options and ns.Options.Sync then ns.Options.Sync() end
    ns.Print("Layout reset. Flight discoveries, recorded times, and your queue are unchanged.")
end

function UI.Init()
    if ns.Layout then ns.Layout.Normalize(ns.db) end
    launcher = CreateFrame("Button", "PreflightButton", UIParent, "BackdropTemplate")
    launcher:SetSize(48, 48)
    launcher:SetFrameStrata("MEDIUM")
    launcher:SetMovable(true)
    launcher:SetClampedToScreen(true)
    launcher:RegisterForDrag("LeftButton")
    launcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    backdrop(launcher, nil, { 0.82, 0.62, 0.27, 1 })
    launcher.icon = launcher:CreateTexture(nil, "ARTWORK")
    launcher.icon:SetPoint("TOPLEFT", 4, -4)
    launcher.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    launcher.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    updateLauncherIcon()
    launcher:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    launcher.queued = label(launcher, 20, gold)
    launcher.queued:SetPoint("TOPRIGHT", 3, 6)
    launcher.queued:SetText("*")
    launcher.queued:Hide()
    launcher.countdown = label(launcher, 15, { 1, 1, 1 })
    launcher.countdown:SetFont(STANDARD_TEXT_FONT, 15, "OUTLINE")
    launcher.countdown:SetPoint("CENTER", 0, 0)
    launcher.countdown:Hide()
    local sinceCountdown = 0
    launcher:SetScript("OnUpdate", function(_, delta)
        sinceCountdown = sinceCountdown + delta
        if sinceCountdown >= 0.1 then sinceCountdown = 0; updateCountdown() end
    end)
    launcher:SetScript("OnMouseDown", function(self) self.dragged = false end)
    launcher:SetScript("OnDragStart", function(self) self.dragged, self.dragging = true, true; self:StartMoving() end)
    launcher:SetScript("OnDragStop", function(self) self.dragging = false; self:StopMovingOrSizing(); savePosition(self, "buttonPosition") end)
    launcher:SetScript("OnHide", function(self)
        if self.dragging then self:StopMovingOrSizing(); savePosition(self, "buttonPosition") end
        self.dragging = false
    end)
    launcher:SetScript("OnClick", function(self, mouseButton)
        if self.dragged then return end
        if mouseButton == "RightButton" then ns.Cancel() else ns.Toggle() end
    end)
    launcher:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Preflight Forever", 1, 0.84, 0.5)
        local queue = ns.db.queue
        GameTooltip:AddLine(queue and (queue.sourceName .. " > " .. queue.destinationName) or "Plan your next flight.", 1, 1, 1, true)
        GameTooltip:AddLine("Left-click: planner  |  Drag: move", 0.7, 0.73, 0.79)
        GameTooltip:AddLine("Right-click: clear queued flight", 0.7, 0.73, 0.79)
        addQueueHints(queue)
        GameTooltip:Show()
    end)
    launcher:SetScript("OnLeave", function() GameTooltip:Hide() end)
    restore(launcher, ns.db.buttonPosition, -180, -100)

    window = CreateFrame("Frame", "PreflightPlanner", UIParent, "BasicFrameTemplateWithInset,BackdropTemplate")
    window:SetSize(900, 740)
    window:SetFrameStrata("HIGH")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetResizable(true)
    window:EnableMouse(true)
    if not window.TitleText then backdrop(window) end
    restore(window, ns.db.windowPosition)
    window:Hide()
    window:SetScript("OnHide", function()
        clearHover()
        if resizing or dragging then
            window:StopMovingOrSizing()
            if resizing then ns.db.windowSize = { width = window:GetWidth(), height = window:GetHeight() } end
            savePosition(window, "windowPosition")
        end
        resizing, dragging = false, false
    end)
    UISpecialFrames[#UISpecialFrames + 1] = "PreflightPlanner"
    title = window.TitleText or label(window, 16, gold)
    if window.TitleText then fontEntries[#fontEntries + 1] = { text = title, size = 16 } end
    if not window.TitleText then title:SetPoint("TOP", 0, -7) end
    title:SetText("Preflight Forever - Flight Map")
    local drag = CreateFrame("Frame", nil, window)
    drag:SetPoint("TOPLEFT")
    drag:SetPoint("TOPRIGHT", -40, 0)
    drag:SetHeight(28)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() dragging = true; window:StartMoving() end)
    drag:SetScript("OnDragStop", function() dragging = false; window:StopMovingOrSizing(); savePosition(window, "windowPosition") end)
    local close = window.CloseButton or CreateFrame("Button", nil, window, "UIPanelCloseButton")
    if not window.CloseButton then close:SetPoint("TOPRIGHT", -4, -4) end
    close:SetScript("OnClick", UI.Hide)
    originText = label(window, 16, gold)
    originText:SetPoint("TOPLEFT", 20, -42)
    originText:SetWidth(914)
    originText:SetMaxLines(1)
    mapTitle = label(window, 13, grey)
    mapTitle:SetPoint("TOPLEFT", 21, -68)
    canvas = CreateFrame("Frame", nil, window, "BackdropTemplate")
    canvas:SetPoint("TOPLEFT", 20, -90)
    canvas:SetSize(mapWidth, mapHeight)
    backdrop(canvas, { 0.025, 0.03, 0.04, 1 })
    mapBackground = canvas:CreateTexture(nil, "BACKGROUND", nil, 1)
    mapBackground:SetAllPoints(canvas)
    mapBackground:SetHorizTile(true)
    mapBackground:SetVertTile(true)
    mapBackground:Hide()
    emptyText = label(canvas, 14, grey)
    emptyText:SetPoint("CENTER")
    emptyText:SetWidth(490)
    emptyText:SetJustifyH("CENTER")
    -- The world map's own player arrow, kept turned to the character's facing.
    playerPin = CreateFrame("Frame", nil, canvas)
    playerPin:SetSize(24, 24)
    playerPin:SetFrameLevel(canvas:GetFrameLevel() + 8)
    playerArrow = playerPin:CreateTexture(nil, "OVERLAY")
    playerArrow:SetAllPoints()
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("UI-WorldMapArrow") then
        playerArrow:SetAtlas("UI-WorldMapArrow")
    else
        playerArrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    end
    playerPin:SetScript("OnUpdate", turnPlayerArrow)
    destinations = label(window, 13, grey)
    destinations:SetPoint("TOPLEFT", 670, -68)
    destinations:SetText("DESTINATIONS")
    search = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    search:SetSize(248, 25)
    search:SetPoint("TOPLEFT", 676, -90)
    search:SetAutoFocus(false)
    search:SetMaxLetters(80)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    searchHint = label(search, 14, grey)
    searchHint:SetPoint("LEFT", 4, 0)
    searchHint:SetText("Search destinations")
    search:SetScript("OnTextChanged", function(self)
        searchHint:SetShown(self:GetText() == "")
        if ns.db then UI.Render(ns.preview, ns.origin, ns.distance) end
    end)
    scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 670, -124)
    scroll:SetSize(252, 594)
    list = CreateFrame("Frame", nil, scroll)
    list:SetSize(250, 1)
    scroll:SetScrollChild(list)
    emptyListText = label(window, 14, grey)
    emptyListText:SetPoint("TOPLEFT", 677, -137)
    emptyListText:SetWidth(230)
    details = CreateFrame("Frame", "PreflightDetails", window, "BackdropTemplate")
    details:SetPoint("TOPLEFT", 20, -727)
    details:SetSize(918, 110)
    backdrop(details, { 0.025, 0.03, 0.04, 1 })
    details.title = label(details, 16, gold)
    details.title:SetPoint("TOPLEFT", 10, -8)
    details.title:SetSize(598, 18)
    details.title:SetMaxLines(1)
    details.time = label(details, 14, gold)
    details.time:SetPoint("TOPRIGHT", -10, -8)
    details.time:SetSize(280, 18)
    details.time:SetJustifyH("RIGHT")
    details.time:SetMaxLines(1)
    details.route = label(details, 14, grey)
    details.route:SetPoint("TOPLEFT", 10, -30)
    details.route:SetSize(898, 42)
    details.route:SetJustifyV("TOP")
    details.route:SetMaxLines(3)
    statusText = label(details, 13, grey)
    statusText:SetPoint("TOPLEFT", 10, -79)
    statusText:SetSize(898, 26)
    statusText:SetJustifyV("TOP")
    statusText:SetMaxLines(2)
    details.note = statusText
    resetDetails()
    queueText = label(window, 14, gold)
    queueText:SetPoint("TOPLEFT", 20, -856)
    queueText:SetWidth(918)
    queueText:SetMaxLines(1)
    autoCheck = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
    autoCheck:SetSize(26, 26)
    autoCheck:SetPoint("BOTTOMLEFT", 16, 9)
    autoCheck:SetScript("OnClick", function(self) ns.db.autoDepart = self:GetChecked() == true; ns.Refresh() end)
    autoLabel = label(autoCheck, 14, grey)
    autoLabel:SetPoint("LEFT", autoCheck, "RIGHT", 1, 0)
    autoLabel:SetText("Auto-depart")
    autoCheck:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Automatic departure")
        GameTooltip:AddLine("Hold Shift when opening the flight master's map to skip automatic departure.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    autoCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cancel = button(window, "Clear queue", 110, ns.Cancel)
    cancel:SetPoint("BOTTOMRIGHT", -158, 10)
    cancel:SetScript("OnEnter", function(self)
        local queue = ns.db.queue
        if not queue then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Clear queue")
        GameTooltip:AddLine(queue.sourceName .. " > " .. queue.destinationName, 1, 1, 1, true)
        addQueueHints(queue)
        GameTooltip:Show()
    end)
    cancel:SetScript("OnLeave", function() GameTooltip:Hide() end)
    depart = button(window, "Depart now", 130, ns.Depart)
    depart:SetPoint("BOTTOMRIGHT", -20, 10)
    settingsButton = button(window, "Settings", 92, function() if ns.Options then ns.Options.Toggle() end end)
    partyButton = button(window, "Queue Party", 120, function() ns.Party.Share() end)
    partyButton:Hide()
    partyButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Queue Party")
        GameTooltip:AddLine("Invite party members using Preflight to queue this exact flight.", 1, 1, 1, true)
        if ns.db.queue then
            GameTooltip:AddLine(ns.db.queue.sourceName .. " > " .. ns.db.queue.destinationName, 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    partyButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    resizeGrip = CreateFrame("Button", "PreflightResizeGrip", window)
    resizeGrip:SetSize(18, 18)
    resizeGrip:SetPoint("BOTTOMRIGHT", -1, 1)
    resizeGrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeGrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeGrip:SetScript("OnMouseDown", function(_, mouse)
        if mouse == "LeftButton" then resizing = true; window:StartSizing("BOTTOMRIGHT") end
    end)
    resizeGrip:SetScript("OnMouseUp", function()
        if not resizing then return end
        window:StopMovingOrSizing()
        ns.db.windowSize = { width = window:GetWidth(), height = window:GetHeight() }
        resizing = false
        savePosition(window, "windowPosition")
        UI.ApplySettings()
    end)
    window:SetScript("OnSizeChanged", function(self)
        if resizing and not layoutBusy then
            ns.db.windowSize = { width = self:GetWidth(), height = self:GetHeight() }
            -- Reflow cached data while dragging; refresh native taxi data
            -- once on release instead of querying it on every mouse move.
            UI.Render(ns.preview, ns.origin, ns.distance)
        end
    end)
    local elapsed = 0
    window:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed >= (mapWaiting and 0.1 or 2) then elapsed = 0; ns.Refresh() end
    end)
    local displayWatch = CreateFrame("Frame", "PreflightDisplayWatch")
    displayWatch:RegisterEvent("UI_SCALE_CHANGED")
    displayWatch:RegisterEvent("DISPLAY_SIZE_CHANGED")
    displayWatch:SetScript("OnEvent", function() UI.ApplySettings() end)
    local checked, previous = 0, nil
    displayWatch:SetScript("OnUpdate", function(_, delta)
        checked = checked + delta
        if checked < 0.5 then return end
        checked = 0
        local w, h, s, pw, ph = screenMetrics()
        local signature = table.concat({ w, h, s, pw or 0, ph or 0 }, ":")
        if signature ~= previous then previous = signature; UI.ApplySettings() end
    end)
    applyLayout()
    launcher:SetShown(ns.db.showFloatingButton ~= false)
end
