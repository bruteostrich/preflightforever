local _, ns = ...
local Layout = {}
ns.Layout = Layout

local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function positive(value)
    return finite(value) and value > 0
end

local function bounded(value, minimum, maximum, fallback)
    if not finite(value) then value = fallback end
    return math.max(minimum, math.min(maximum, value))
end

-- These preferences belong only to Preflight. In particular, neither this
-- module nor its caller needs to change UIParent, the UI scale CVar, or ElvUI.
function Layout.Normalize(database)
    local db = type(database) == "table" and database or {}
    db.uiScale = bounded(db.uiScale, 0.75, 2, 1)
    -- The floating button had the planner's scale before 0.7.6. Start from
    -- it so upgrading never changes the button's size on its own.
    db.buttonScale = bounded(db.buttonScale, 0.75, 2, db.uiScale)
    db.textScale = bounded(db.textScale, 1, 1.5, 1)
    db.windowSize = type(db.windowSize) == "table" and db.windowSize or {}
    db.windowSize.width = bounded(db.windowSize.width, 400, 4096, 900)
    db.windowSize.height = bounded(db.windowSize.height, 320, 4096, 740)
    if type(db.showFloatingButton) ~= "boolean" then db.showFloatingButton = true end
    if type(db.showMinimapButton) ~= "boolean" then db.showMinimapButton = true end
    return db
end

-- Frame coordinates are not necessarily physical pixels. The native UI can
-- use a 768-unit base height, and UIParent's scale can be changed by ElvUI.
-- Supplying GetPhysicalScreenSize lets 100% remain the same physical size in
-- either case. The fallback is for clients without that API.
function Layout.Compute(parentWidth, parentHeight, parentScale, database, physicalWidth, physicalHeight)
    local db = Layout.Normalize(database)
    parentScale = positive(parentScale) and parentScale or 1
    parentWidth = positive(parentWidth) and parentWidth or 1920 / parentScale
    parentHeight = positive(parentHeight) and parentHeight or 1080 / parentScale
    local physical = positive(physicalWidth) and positive(physicalHeight)
    local screenWidth = physical and physicalWidth or parentWidth * parentScale
    local screenHeight = physical and physicalHeight or parentHeight * parentScale
    local parentUnitsPerPixel = physical and parentHeight / physicalHeight or 1 / parentScale

    local fontScale, padding, gap, detailsPadding = db.textScale, 16, 12, 10
    local originY, originHeight = 38, 20 * fontScale
    local headingsY, headingsHeight = originY + originHeight + 6, 18 * fontScale
    local contentTop = headingsY + headingsHeight + 6
    local controlHeight, queueHeight = 30 * fontScale, 20 * fontScale
    local detailsTitleHeight = 20 * fontScale
    local detailsRouteHeight, detailsNoteHeight = 54 * fontScale, 32 * fontScale
    local minimumMap = 180
    local controlsWidth = 442 * fontScale + 3 * gap + 2 * padding + 16
    local minWidth = math.max(controlsWidth, 2 * padding + gap + 240 * fontScale + minimumMap)

    local function footer(stacked)
        local timeY = detailsPadding + (stacked and (detailsTitleHeight + 4) or 0)
        local routeY = timeY + detailsTitleHeight + 4
        local noteY = routeY + detailsRouteHeight + 4
        return noteY + detailsNoteHeight + detailsPadding, timeY, routeY, noteY
    end

    local function minimumHeight(stacked)
        return contentTop + minimumMap + gap + footer(stacked) + gap
            + queueHeight + gap + controlHeight + padding
    end
    -- Keep a physical margin around the window. If the screen cannot hold
    -- even the minimum layout at the requested scale, expose the cap to the
    -- UI instead of overwriting the saved preference or hiding the controls.
    local usableWidth, usableHeight = math.max(1, screenWidth - 24), math.max(1, screenHeight - 24)
    local effectiveScale = math.min(db.uiScale, usableWidth / minWidth, usableHeight / minimumHeight(true))
    local wideThreshold = 680 * fontScale
    -- A wide window can put its title and time on the same row. Evaluate
    -- that layout too, so its shorter footer does not impose a needless cap.
    if math.max(db.windowSize.width, minWidth) >= wideThreshold then
        local wideScale = math.min(db.uiScale, usableWidth / math.max(minWidth, wideThreshold),
            usableHeight / minimumHeight(false))
        effectiveScale = math.max(effectiveScale, wideScale)
    end
    local maxWidth, maxHeight = usableWidth / effectiveScale, usableHeight / effectiveScale
    local width = bounded(db.windowSize.width, minWidth, maxWidth, 900)
    local stacked = width < wideThreshold - 0.000001
    local detailsHeight, detailsTimeY, detailsRouteY, detailsNoteY = footer(stacked)
    local minHeight = contentTop + minimumMap + gap + detailsHeight + gap
        + queueHeight + gap + controlHeight + padding
    local height = bounded(db.windowSize.height, minHeight, maxHeight, 740)

    local controlsY = height - padding - controlHeight
    local queueY = controlsY - gap - queueHeight
    local detailsY = queueY - gap - detailsHeight
    local contentHeight = detailsY - gap - contentTop
    local listWidth = math.max(240 * fontScale, math.min(320 * fontScale, (width - 2 * padding) * 0.33))
    local mapColumnWidth = width - 2 * padding - gap - listWidth
    local mapBoxSize = math.min(mapColumnWidth, contentHeight)
    local searchHeight = 28 * fontScale
    local detailsInnerWidth = width - 2 * padding - 2 * detailsPadding
    local detailsTimeWidth = stacked and detailsInnerWidth or 230 * fontScale

    return {
        scale = effectiveScale * parentUnitsPerPixel,
        -- The 48-pixel floating button fits any screen, so it needs no cap.
        buttonScale = db.buttonScale * parentUnitsPerPixel,
        effectiveScale = effectiveScale,
        frameEffectiveScale = effectiveScale * parentUnitsPerPixel * parentScale,
        requestedScale = db.uiScale,
        capped = effectiveScale < db.uiScale - 0.000001,
        physicalWidth = screenWidth, physicalHeight = screenHeight,
        width = width, height = height,
        minWidth = minWidth, minHeight = minHeight,
        maxWidth = maxWidth, maxHeight = maxHeight,
        availableWidth = maxWidth, availableHeight = maxHeight,
        padding = padding, gap = gap, fontScale = fontScale,
        originY = originY, originHeight = originHeight,
        headingsY = headingsY, headingsHeight = headingsHeight,
        contentTop = contentTop, contentHeight = contentHeight,
        mapBoxSize = mapBoxSize,
        canvasX = padding + (mapColumnWidth - mapBoxSize) / 2,
        canvasY = contentTop + (contentHeight - mapBoxSize) / 2,
        listX = width - padding - listWidth,
        listWidth = listWidth, listHeight = contentHeight,
        searchY = contentTop, searchHeight = searchHeight,
        scrollY = contentTop + searchHeight + 8,
        scrollHeight = contentHeight - searchHeight - 8,
        rowHeight = 46 * fontScale, rowGap = 4,
        rowNameY = 6 * fontScale, rowStateY = 26 * fontScale,
        detailsY = detailsY, detailsHeight = detailsHeight,
        detailsPadding = detailsPadding, detailsStacked = stacked,
        detailsTitleHeight = detailsTitleHeight,
        detailsTitleWidth = stacked and detailsInnerWidth or detailsInnerWidth - detailsTimeWidth - 12,
        detailsTimeY = detailsTimeY, detailsTimeWidth = detailsTimeWidth,
        detailsRouteY = detailsRouteY, detailsRouteHeight = detailsRouteHeight,
        detailsNoteY = detailsNoteY, detailsNoteHeight = detailsNoteHeight,
        queueY = queueY, queueHeight = queueHeight,
        controlsY = controlsY, controlHeight = controlHeight,
    }
end
