local passed, ns = 0, {}
assert(loadfile("Layout.lua"))("PreflightForever", ns)
local Layout = ns.Layout

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function near(actual, expected)
    assert(type(actual) == "number" and math.abs(actual - expected) < 0.000001,
        "expected approximately " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, run)
    local ok, err = pcall(run)
    assert(ok, name .. ": " .. tostring(err))
    passed = passed + 1
    print("ok - " .. name)
end

local function fits(layout)
    assert(layout.width >= layout.minWidth and layout.height >= layout.minHeight)
    assert(layout.width <= layout.maxWidth + 0.000001 and layout.height <= layout.maxHeight + 0.000001)
    assert(layout.width * layout.effectiveScale <= layout.physicalWidth - 24 + 0.000001)
    assert(layout.height * layout.effectiveScale <= layout.physicalHeight - 24 + 0.000001)
    assert(layout.mapBoxSize >= 180 - 0.000001)
    assert(layout.canvasX >= layout.padding and layout.canvasY >= layout.contentTop)
    assert(layout.canvasX + layout.mapBoxSize <= layout.listX - layout.gap + 0.000001)
    assert(layout.canvasY + layout.mapBoxSize <= layout.detailsY - layout.gap + 0.000001)
    assert(layout.scrollHeight > 0 and layout.listWidth > 0)
    assert(layout.scrollY + layout.scrollHeight <= layout.detailsY - layout.gap + 0.000001)
    assert(layout.detailsY + layout.detailsHeight <= layout.queueY - layout.gap + 0.000001)
    assert(layout.detailsNoteY + layout.detailsNoteHeight <= layout.detailsHeight - layout.detailsPadding + 0.000001)
    assert(layout.detailsTitleWidth > 0 and layout.detailsTimeWidth > 0)
    assert(layout.queueY + layout.queueHeight <= layout.controlsY - layout.gap + 0.000001)
    assert(layout.controlsY + layout.controlHeight <= layout.height - layout.padding + 0.000001)
end

test("default preferences preserve character knowledge queues and other settings", function()
    local queue, learned = { destinationID = 74 }, { [74] = true }
    local db = { queue = queue, learned = learned, showDestinationTooltips = false }
    equal(Layout.Normalize(db), db)
    equal(db.uiScale, 1)
    equal(db.textScale, 1)
    equal(db.windowSize.width, 900)
    equal(db.windowSize.height, 740)
    equal(db.showFloatingButton, true)
    equal(db.showMinimapButton, true)
    equal(db.queue, queue)
    equal(db.learned, learned)
    equal(db.showDestinationTooltips, false)
end)

test("saved preference validation rejects malformed and nonfinite values", function()
    local db = Layout.Normalize({ uiScale = 0 / 0, textScale = math.huge, windowSize = "bad",
        showFloatingButton = false, showMinimapButton = "false" })
    equal(db.uiScale, 1)
    equal(db.textScale, 1)
    equal(db.windowSize.width, 900)
    equal(db.showFloatingButton, false)
    equal(db.showMinimapButton, true)
    local limited = Layout.Normalize({ uiScale = 100, textScale = 0,
        windowSize = { width = -10, height = math.huge } })
    equal(limited.uiScale, 2)
    equal(limited.textScale, 1)
    equal(limited.windowSize.width, 400)
    equal(limited.windowSize.height, 740)
end)

test("100 percent gives a 900 by 740 physical layout at 1080p", function()
    local layout = Layout.Compute(1920, 1080, 1, {})
    near(layout.width, 900)
    near(layout.height, 740)
    near(layout.scale, 1)
    near(layout.effectiveScale, 1)
    equal(layout.capped, false)
    fits(layout)
end)

test("fallback scaling compensates parent changes without changing the saved multiplier", function()
    local db = { uiScale = 1.25 }
    local first = Layout.Compute(1920, 1080, 1, db)
    local second = Layout.Compute(1920 / 0.64, 1080 / 0.64, 0.64, db)
    near(second.scale * 0.64, first.scale)
    near(second.width * second.effectiveScale, first.width * first.effectiveScale)
    near(second.height * second.effectiveScale, first.height * first.effectiveScale)
    equal(db.uiScale, 1.25)
    fits(first)
    fits(second)
end)

test("physical API accounts for WoW's 768-unit logical height", function()
    local withElvUI = Layout.Compute(1920, 1080, 768 / 1080, {}, 1920, 1080)
    local withoutElvUI = Layout.Compute(1920 * 768 / 1080, 768, 1, {}, 1920, 1080)
    near(withElvUI.scale, 1)
    near(withoutElvUI.scale, 768 / 1080)
    near(withElvUI.width * withElvUI.scale * 1080 / 1080, 900)
    near(withoutElvUI.width * withoutElvUI.scale * 1080 / 768, 900)
    near(withElvUI.frameEffectiveScale, withoutElvUI.frameEffectiveScale)
    near(withElvUI.effectiveScale, 1)
    near(withoutElvUI.effectiveScale, 1)
    fits(withElvUI)
    fits(withoutElvUI)
end)

test("resizing allocates map and list space without shrinking fonts", function()
    local large = Layout.Compute(1920, 1080, 1, { windowSize = { width = 1100, height = 900 } })
    local small = Layout.Compute(1920, 1080, 1, { windowSize = { width = 600, height = 530 } })
    equal(small.fontScale, large.fontScale)
    near(small.effectiveScale, large.effectiveScale)
    near(small.rowHeight, large.rowHeight)
    assert(small.mapBoxSize < large.mapBoxSize)
    assert(small.scrollHeight < large.scrollHeight)
    fits(small)
    fits(large)
end)

test("200 percent remains available at 1080p with ordinary text", function()
    local layout = Layout.Compute(1920, 1080, 1, { uiScale = 2 }, 1920, 1080)
    equal(layout.capped, false)
    near(layout.effectiveScale, 2)
    fits(layout)
end)

test("wide footer avoids an unnecessary scale cap with large text", function()
    local wide = Layout.Compute(1920, 1080, 1, { uiScale = 1.75, textScale = 1.5,
        windowSize = { width = 1400, height = 900 } }, 1920, 1080)
    equal(wide.capped, false)
    equal(wide.detailsStacked, false)
    near(wide.effectiveScale, 1.75)
    local narrow = Layout.Compute(1920, 1080, 1, { uiScale = 1.75, textScale = 1.5,
        windowSize = { width = 900, height = 900 } }, 1920, 1080)
    equal(narrow.capped, true)
    equal(narrow.detailsStacked, true)
    fits(wide)
    fits(narrow)
end)

test("footer reserves three readable route lines and two note lines", function()
    for _, textScale in ipairs({ 1, 1.25, 1.5 }) do
        local layout = Layout.Compute(1920, 1080, 1, { textScale = textScale })
        near(layout.detailsRouteHeight, 3 * 18 * textScale)
        near(layout.detailsNoteHeight, 2 * 16 * textScale)
        fits(layout)
    end
end)

test("small screens expose a necessary scale cap without overwriting the preference", function()
    local db = { uiScale = 2, textScale = 1.5 }
    local layout = Layout.Compute(1280, 720, 1, db, 1280, 720)
    equal(layout.capped, true)
    assert(layout.effectiveScale < layout.requestedScale)
    equal(layout.requestedScale, 2)
    equal(db.uiScale, 2)
    equal(layout.fontScale, 1.5)
    fits(layout)
end)

test("enlarging text grows rows footer and minimum usable geometry", function()
    local normal = Layout.Compute(1920, 1080, 1, {})
    local enlarged = Layout.Compute(1920, 1080, 1, { textScale = 1.5 })
    assert(enlarged.rowHeight > normal.rowHeight)
    assert(enlarged.detailsRouteHeight > normal.detailsRouteHeight)
    assert(enlarged.detailsHeight > normal.detailsHeight)
    assert(enlarged.minHeight > normal.minHeight)
    equal(enlarged.detailsStacked, true)
    assert(enlarged.detailsTimeY >= enlarged.detailsPadding + enlarged.detailsTitleHeight)
    fits(enlarged)
end)

test("refitting a smaller display preserves the user's desired dimensions", function()
    local db = { windowSize = { width = 1400, height = 1000 } }
    local small = Layout.Compute(1280, 720, 1, db)
    assert(small.width < db.windowSize.width and small.height < db.windowSize.height)
    equal(db.windowSize.width, 1400)
    equal(db.windowSize.height, 1000)
    local restored = Layout.Compute(1920, 1080, 1, db)
    equal(restored.width, 1400)
    equal(restored.height, 1000)
    fits(small)
    fits(restored)
end)

test("720p through 4K combinations keep every region inside the window", function()
    for _, display in ipairs({ { 1280, 720 }, { 1920, 1080 }, { 2560, 1440 }, { 3840, 2160 } }) do
        for _, parentScale in ipairs({ 0.64, 768 / 1080, 1, 1.5 }) do
            for _, uiScale in ipairs({ 0.75, 1, 1.5, 2 }) do
                for _, textScale in ipairs({ 1, 1.25, 1.5 }) do
                    local parentHeight = 768 / parentScale
                    local parentWidth = parentHeight * display[1] / display[2]
                    local layout = Layout.Compute(parentWidth, parentHeight, parentScale,
                        { uiScale = uiScale, textScale = textScale }, display[1], display[2])
                    fits(layout)
                    near(layout.scale * display[2] / parentHeight, layout.effectiveScale)
                end
            end
        end
    end
end)

test("missing physical dimensions and invalid parent data have finite fallbacks", function()
    local layout = Layout.Compute(nil, 0 / 0, math.huge, nil, 1920, nil)
    fits(layout)
    near(layout.scale, 1)
    equal(layout.physicalWidth, 1920)
    equal(layout.physicalHeight, 1080)
end)

test("the floating button scale is bounded, migrates from the shared scale and is never capped", function()
    equal(Layout.Normalize({}).buttonScale, 1)
    equal(Layout.Normalize({ uiScale = 1.5 }).buttonScale, 1.5)
    equal(Layout.Normalize({ uiScale = 1.5, buttonScale = 0.8 }).buttonScale, 0.8)
    equal(Layout.Normalize({ buttonScale = 9 }).buttonScale, 2)
    equal(Layout.Normalize({ buttonScale = 0 / 0 }).buttonScale, 1)
    -- A small screen caps the planner, but the 48-pixel button keeps its size.
    local layout = Layout.Compute(1280, 720, 1, { uiScale = 2, buttonScale = 2 }, 1280, 720)
    equal(layout.capped, true)
    assert(layout.effectiveScale < 2)
    near(layout.buttonScale, 2)
    -- On a 768-unit base the frame scale converts physical pixels to frame units.
    local scaled = Layout.Compute(1920 * 768 / 1080, 768, 1, { buttonScale = 1.25 }, 1920, 1080)
    near(scaled.buttonScale, 1.25 * 768 / 1080)
    near(scaled.buttonScale / scaled.scale, 1.25)
end)

print(string.format("%d layout tests passed", passed))
