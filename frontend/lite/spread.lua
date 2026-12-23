--[[--
Two facing pages side by side, for comics on a landscape screen.

A "unit" is what gets shown at once: two pages, or a single one for the cover and for
images which already are a spread (wider than tall). ReaderView, ReaderZooming,
ReaderPaging and ReaderHinting ask this module, and keep working as usual when it
returns nil. The current page remains a page number: any page of the unit.
]]

local BD = require("ui/bidi")

local Spread = {}

function Spread.isEnabled()
    return G_reader_settings:nilOrTrue("lite_spread")
end

function Spread.isShifted(ui)
    return ui.doc_settings:isTrue("lite_spread_shift")
end

-- Can this book be shown that way, once the screen is in landscape?
function Spread.isSupported(ui)
    return ui.paging ~= nil and ui.lite ~= nil and ui.lite:isComic()
        and not ui.view.page_scroll and ui.zooming.zoom_mode == "page"
        and ui.document.configurable.text_wrap ~= 1
end

local function isActive(ui, dimen)
    return dimen ~= nil and dimen.w > dimen.h and Spread.isEnabled() and Spread.isSupported(ui)
end

-- Page numbers of the images which are wider than tall. This reads the header of each
-- image, so it is only done once per book, and not before it is needed.
local function getWidePages(ui)
    local count = ui.document:getPageCount()
    local known = ui.doc_settings:readSetting("lite_wide_pages")
    if not known or known.count ~= count then
        known = { count = count, pages = {} }
        for page = 1, count do
            local size = ui.document:getNativePageDimensions(page)
            if size.w > size.h then
                table.insert(known.pages, page)
            end
        end
        ui.doc_settings:saveSetting("lite_wide_pages", known)
    end
    return known.pages, count
end

-- First and last page of the unit holding this page
local function getUnit(ui, page)
    local wide, count = getWidePages(ui)
    -- Pairs are counted from the start of the book, and again after each wide image
    local start, stop = Spread.isShifted(ui) and 1 or 2, count
    if page < start then return page, page end
    for _, wide_page in ipairs(wide) do
        if wide_page == page then return page, page end
        if wide_page > page then
            stop = wide_page - 1
            break
        end
        start = math.max(start, wide_page + 1)
    end
    local first = page - (page - start) % 2
    return first, math.min(first + 1, stop)
end

--- First and last page shown along with this one, or nil when not in use.
function Spread.getPages(ui, page)
    if isActive(ui, ui.view.dimen) then
        return getUnit(ui, page)
    end
end

--- Where to go from this page, or nil when not in use. May be out of the book.
function Spread.getTarget(ui, page, diff)
    local first, last = Spread.getPages(ui, page)
    if not first then return end
    for _ = 1, math.ceil(math.abs(diff)) do
        local target = diff > 0 and last + 1 or first - 1
        if target < 1 or target > ui.document:getPageCount() then return target end
        first, last = getUnit(ui, target)
    end
    return first
end

--- Position and zoom of each page of a pair, or nil for a single page.
function Spread.getLayout(ui, page, dimen)
    if not isActive(ui, dimen) then return end
    local first, last = getUnit(ui, page)
    if first == last then return end
    local height = dimen.h
    if ui.view.footer_visible and not ui.view.footer.settings.reclaim_height then
        height = height - ui.view.footer:getHeight()
    end
    -- Both pages get the same height
    local size1 = ui.document:getNativePageDimensions(first)
    local size2 = ui.document:getNativePageDimensions(last)
    height = math.floor(math.min(height, dimen.w / (size1.w / size1.h + size2.w / size2.h)))

    local layout = { w = 0, h = 0 }
    local right_to_left = ui.view.inverse_reading_order ~= BD.mirroredUILayout()
    for _, number in ipairs(right_to_left and { last, first } or { first, last }) do
        local zoom = height / (number == first and size1 or size2).h
        local area = ui.document:getPageDimensions(number, zoom, 0)
        table.insert(layout, { page = number, zoom = zoom, x = layout.w, area = area })
        layout.w = layout.w + area.w
        layout.h = math.max(layout.h, area.h)
    end
    return layout
end

return Spread
