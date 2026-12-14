local _, ns = ...
local PartyUI = {}
ns.PartyUI = PartyUI

local inviteFrame, reportFrame
local gold = { 1, 0.82, 0.26 }
local white = { 0.94, 0.95, 0.97 }
local grey = { 0.72, 0.76, 0.82 }
local green = { 0.4, 0.95, 0.55 }
local orange = { 1, 0.6, 0.32 }
local colors = {
    queued = green, already = green, pending = gold, unverified = gold, waiting = grey,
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

-- Both windows live on UIParent so replies and requests also work while the
-- map is closed. Scale the entire panel to keep buttons in step with the text.
local function showPanel(frame, layout)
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

local function actionButton(frame, caption, action, x, y)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetPoint("TOPLEFT", x, -y)
    button:SetSize(216, 30)
    button:SetText(caption)
    -- A request may expire or be replaced between mouse-down and mouse-up.
    button:SetScript("OnMouseDown", function(self) self.pressedToken = frame.token end)
    button:SetScript("OnClick", function(self)
        local pressed = self.pressedToken
        self.pressedToken = nil
        if pressed == frame.token and pressed then ns.Party.Respond(pressed, action) end
    end)
end

local function updateCountdown(frame)
    local seconds = math.max(0, math.ceil(frame.expires - GetTime()))
    if frame.secondsLeft ~= seconds then
        frame.secondsLeft = seconds
        frame.timer:SetText(seconds .. "s")
    end
end

local function createInvite()
    local frame = panel("PreflightPartyInvite", "Party flight request", 480, 302)
    frame:SetPoint("CENTER", UIParent, "CENTER")
    frame.timer = line(frame, 15, grey, 380, 15, 80, 24, "RIGHT")
    frame.sender = line(frame, 15, white, 20, 39, 440, 20)
    frame.source = line(frame, 15, white, 20, 59, 440, 20)
    frame.destination = line(frame, 16, gold, 20, 79, 440, 21)
    frame.notice = line(frame, 14, orange, 20, 100, 440, 18)
    frame.verification = line(frame, 14, orange, 20, 118, 440, 18)
    frame.verification:SetText("Preflight will verify this route at the flight master.")
    actionButton(frame, "Accept", "accept", 20, 139)
    actionButton(frame, "Decline", "decline", 244, 139)
    actionButton(frame, "Trust for Party", "party", 20, 176)
    actionButton(frame, "Always Trust", "always", 244, 176)
    line(frame, 13, white, 20, 210, 440, 22):SetText(
        "The sender can clear this shared flight before you depart.")
    line(frame, 13, grey, 20, 233, 440, 52):SetText(
        "Trust also accepts future requests from this player. Party trust ends when either leaves the party or you reload or log out. Remove permanent trust in Settings.")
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
    updateCountdown(frame)
    showPanel(frame, layout)
end

local function createReport()
    local frame = panel("PreflightPartyReport", "Party flight responses", 450, 200)
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -16)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() ns.Party.DismissReport() end)
    frame.route = line(frame, 14, white, 20, 41, 410, 38)
    frame.rows = {}
    for index = 1, 4 do
        local top = 84 + (index - 1) * 25
        frame.rows[index] = {
            name = line(frame, 14, white, 20, top, 226, 22),
            status = line(frame, 14, grey, 252, top, 178, 22, "RIGHT"),
        }
    end
    return frame
end

local function showReport(report, layout)
    reportFrame = reportFrame or createReport()
    reportFrame.route:SetText(report.sourceName .. " > " .. report.destinationName)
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
    local invite, report = ns.Party.GetInvite(), ns.Party.GetReport()
    if invite then
        if reportFrame then reportFrame:Hide() end
        showInvite(invite, layout)
    else
        if inviteFrame then inviteFrame:Hide() end
        if report then showReport(report, layout)
        elseif reportFrame then reportFrame:Hide() end
    end
end
