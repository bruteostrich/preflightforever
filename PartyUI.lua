local _, ns = ...
local PartyUI = {}
ns.PartyUI = PartyUI

local inviteFrame, reportFrame, replaceFrame, leftFrame, activePanel
local gold = { 1, 0.82, 0.26 }
local white = { 0.94, 0.95, 0.97 }
local grey = { 0.72, 0.76, 0.82 }
local green = { 0.4, 0.95, 0.55 }
local orange = { 1, 0.6, 0.32 }
local colors = {
    queued = green, already = green, unverified = green, pending = gold, waiting = grey,
    timeout = grey, left = grey, disabled = grey,
}

local function line(parent, size, color, x, y, width, height, align)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetFont(STANDARD_TEXT_FONT, size)
    label:SetTextColor(unpack(color))
    label:SetJustifyH(align or "LEFT")
    label:SetJustifyV("MIDDLE")
    label:SetPoint("TOPLEFT", x, -y)
    label:SetSize(width, height)
    return label
end

local function hidePanel()
    if not activePanel then return end
    activePanel.token = nil
    activePanel:Hide()
    activePanel = nil
end

-- Party windows live on UIParent so replies and requests also work while the
-- map is closed. Scale the entire panel to keep buttons in step with the text.
local function showPanel(frame, layout)
    if activePanel ~= frame then hidePanel() end
    activePanel = frame
    local fit = math.min(layout.fontScale, layout.availableWidth / frame:GetWidth(),
        layout.availableHeight / frame:GetHeight())
    frame:SetScale(layout.scale * fit)
    frame:Show()
end

local function panel(name, title, width, height)
    local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    frame:Hide()
    frame:SetSize(width, height)
    frame:SetFrameStrata("DIALOG")
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 },
    })
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    frame:SetScript("OnHide", function(self) self:StopMovingOrSizing() end)
    line(frame, 17, gold, 20, 15, width - 60, 24):SetText(title)
    return frame
end

local function actionButton(frame, caption, action, x, y, width)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetPoint("TOPLEFT", x, -y)
    button:SetSize(width or 216, 30)
    button:SetText(caption)
    -- A request may expire or be replaced between mouse-down and mouse-up.
    button:SetScript("OnMouseDown", function(self) self.pressedToken = frame.token end)
    button:SetScript("OnClick", function(self)
        local pressed = self.pressedToken
        self.pressedToken = nil
        if pressed == frame.token and pressed then frame.respond(pressed, action) end
    end)
    return button
end

local function move(widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", x, -y)
end

local function updateCountdown(frame)
    local seconds = math.max(0, math.ceil(frame.expires - GetTime()))
    if frame.secondsLeft ~= seconds then
        frame.secondsLeft = seconds
        frame.timer:SetText(seconds .. "s")
    end
end

local function createInvite()
    local frame = panel("PreflightPartyInvite", "Party flight request", 480, 324)
    frame.respond = ns.Party.Respond
    frame:SetPoint("CENTER", UIParent, "CENTER")
    frame.timer = line(frame, 15, grey, 380, 15, 80, 24, "RIGHT")
    frame.sender = line(frame, 15, white, 20, 39, 440, 20)
    frame.source = line(frame, 15, white, 20, 59, 440, 20)
    frame.destination = line(frame, 16, gold, 20, 79, 440, 21)
    frame.notice = line(frame, 14, orange, 20, 100, 440, 18)
    frame.verification = line(frame, 14, orange, 20, 118, 440, 18)
    frame.verification:SetText("Preflight will verify this route at the flight master.")
    frame.shared = line(frame, 14, orange, 20, 118, 440, 18)
    frame.shared:SetText("Anyone who joined the flight you shared keeps it.")
    frame.actions = {
        actionButton(frame, "Accept", "accept", 20, 139),
        actionButton(frame, "Decline", "decline", 244, 139),
        actionButton(frame, "Trust for Party", "party", 20, 176),
        actionButton(frame, "Always Trust", "always", 244, 176),
    }
    frame.help = line(frame, 13, white, 20, 210, 440, 42)
    frame.help:SetText("The sender can clear this flight. If either of you leaves the party, it clears unless you keep it.")
    frame.trust = line(frame, 13, grey, 20, 255, 440, 52)
    frame.trust:SetText(
        "Trust also accepts future requests from this player. Party trust ends when either leaves the party or you reload or log out. Remove permanent trust in Settings.")
    frame:SetScript("OnUpdate", updateCountdown)
    return frame
end

-- Stack only the warnings that apply, then the actions beneath them.
local function layoutInvite(frame)
    local y = 118
    for _, label in ipairs({ frame.verification, frame.shared }) do
        if label:IsShown() then
            move(label, 20, y)
            y = y + 18
        end
    end
    local actions = frame.actions
    move(actions[1], 20, y + 3)
    move(actions[2], 244, y + 3)
    move(actions[3], 20, y + 40)
    move(actions[4], 244, y + 40)
    move(frame.help, 20, y + 74)
    move(frame.trust, 20, y + 119)
    frame:SetHeight(y + 188)
end

local function createReplace()
    local frame = panel("PreflightPartyReplace", "Change the shared flight?", 480, 248)
    frame.respond = ns.Party.RespondChange
    frame:SetPoint("CENTER", UIParent, "CENTER")
    frame.previous = line(frame, 15, white, 20, 39, 440, 40)
    frame.route = line(frame, 15, gold, 20, 79, 440, 40)
    line(frame, 14, orange, 20, 121, 440, 38):SetText(
        "Update party clears the old shared flight and invites everyone to the new one.")
    line(frame, 14, white, 20, 159, 440, 38):SetText(
        "Just me changes your flight. Anyone who accepted keeps the old flight.")
    actionButton(frame, "Update party", "update", 20, 200, 140)
    actionButton(frame, "Just me", "personal", 170, 200, 140)
    actionButton(frame, "Cancel", "cancel", 320, 200, 140)
    return frame
end

local function createLeft()
    local frame = panel("PreflightPartyLeft", "Shared flight cleared", 480, 174)
    frame.respond = ns.Party.RespondChange
    frame:SetPoint("CENTER", UIParent, "CENTER")
    frame.timer = line(frame, 15, grey, 380, 15, 80, 24, "RIGHT")
    frame.route = line(frame, 15, gold, 20, 39, 440, 40)
    line(frame, 14, white, 20, 81, 440, 38):SetText(
        "You and the sender are no longer in the same party. Keep this flight in your personal queue?")
    actionButton(frame, "Keep flight", "keep", 20, 126)
    actionButton(frame, "Dismiss", "clear", 244, 126)
    frame:SetScript("OnUpdate", updateCountdown)
    return frame
end

local function showInvite(invite, layout)
    inviteFrame = inviteFrame or createInvite()
    local frame = inviteFrame
    frame.token, frame.expires = invite.token, invite.expires
    frame.sender:SetText(invite.sender .. " invites you to queue a flight.")
    frame.source:SetText("From: " .. invite.sourceName)
    frame.destination:SetText("To: " .. invite.destinationName)
    local duration = invite.seconds and math.ceil(invite.seconds)
    local timeText = duration and string.format("~%d:%02d", math.floor(duration / 60), duration % 60)
    frame.notice:SetText((timeText and "Flight time: " .. timeText .. "   " or "")
        .. (invite.replace and "Accepting replaces your queued flight." or ""))
    frame.verification:SetShown(invite.pendingVerification == true)
    frame.shared:SetShown(invite.replacesShare == true)
    layoutInvite(frame)
    updateCountdown(frame)
    showPanel(frame, layout)
end

local function createReport()
    local frame = panel("PreflightPartyReport", "Party flight responses", 450, 200)
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -16)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() ns.Party.DismissReport() end)
    frame.route = line(frame, 14, white, 20, 41, 410, 20)
    frame.zones = line(frame, 13, grey, 20, 61, 410, 20)
    frame.rows = {}
    for index = 1, 4 do
        local top = 84 + (index - 1) * 25
        frame.rows[index] = {
            name = line(frame, 14, white, 20, top, 190, 22),
            -- Wide enough for "Accepted (checking route)" at 14 points.
            status = line(frame, 14, grey, 216, top, 214, 22, "RIGHT"),
        }
    end
    return frame
end

local function showReport(report, layout)
    reportFrame = reportFrame or createReport()
    reportFrame.route:SetText(report.sourceName .. " > " .. report.destinationName)
    reportFrame.zones:SetText(report.zones and ("Can join from: " .. report.zones) or "")
    reportFrame.zones:SetShown(report.zones ~= nil)
    for index, row in ipairs(reportFrame.rows) do
        local member = report.rows[index]
        if member then
            row.name:SetText(member.name)
            row.status:SetText(member.status)
            row.status:SetTextColor(unpack(colors[member.code] or orange))
        end
        row.name:SetShown(member ~= nil)
        row.status:SetShown(member ~= nil)
    end
    reportFrame:SetHeight(100 + 25 * #report.rows)
    showPanel(reportFrame, layout)
end

function PartyUI.Update(layout)
    local change, invite, report = ns.Party.GetChange(), ns.Party.GetInvite(), ns.Party.GetReport()
    local kind = change and change.kind
    if kind == "replace" then
        replaceFrame = replaceFrame or createReplace()
        replaceFrame.token = change.token
        replaceFrame.previous:SetText("Shared: " .. change.oldSourceName .. " > " .. change.oldDestinationName)
        replaceFrame.route:SetText("New: " .. change.sourceName .. " > " .. change.destinationName)
        showPanel(replaceFrame, layout)
    elseif kind == "left" then
        leftFrame = leftFrame or createLeft()
        leftFrame.token, leftFrame.expires = change.token, change.expires
        leftFrame.route:SetText(change.sourceName .. " > " .. change.destinationName)
        updateCountdown(leftFrame)
        showPanel(leftFrame, layout)
    elseif invite then
        showInvite(invite, layout)
    elseif report then
        showReport(report, layout)
    else
        hidePanel()
    end
end
