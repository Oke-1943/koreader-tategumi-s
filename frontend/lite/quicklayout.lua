--[[--
Show the first page of a vertical book without waiting for the layout of the whole book.

Measuring vertical text is what takes time: the engine loads the outline of each
character. When there is no stored layout to reuse, the pages are first estimated with
the simplest measuring, and only the chapter being read gets its real layout. The rest
is what KOReader already does after a change of settings: a real layout made in the
background and stored. It replaces the estimate with a page turn that enters another
chapter, or when the book is opened again: never while a page is being read.
]]

local logger = require("logger")

local QuickLayout = {
    is_reload = false, -- the background layout is ready
}

local FAST, FULL = 1, 3 -- kerning modes: only the last one can draw vertical text

-- All that may change the layout. A difference that does not is harmless
local function getSignature(ui)
    local document = ui.document
    local parts = { ui.dimen.w, ui.dimen.h, ui.font.font_face,
        document.lite_css or "", ui.typography.text_lang_tag or "" }
    local keys = {}
    for key, value in pairs(document.configurable) do
        if type(key) == "string" and type(value) ~= "function" then table.insert(keys, key) end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local value = document.configurable[key]
        table.insert(parts, key .. "=" .. (type(value) == "table" and table.concat(value, ",") or tostring(value)))
    end
    return require("ffi/sha2").md5(table.concat(parts, "\n"))
end

-- No gain if most of the text is in one file: it would be the one being read
local function hasChapters(file)
    if not file:lower():match("%.epub3?$") then return false end
    local reader = require("ffi/archiver").Reader:new()
    if not reader:open(file) then return false end
    local total, largest = 0, 0
    for entry in reader:iterate() do
        if entry.mode == "file" and entry.path:lower():match("%.x?html?$") then
            local size = tonumber(entry.size) or 0
            total = total + size
            largest = math.max(largest, size)
        end
    end
    reader:close()
    return largest < total * 0.4
end

-- The document is loaded, but has no layout yet
function QuickLayout.prepare(ui)
    local document, settings = ui.document, ui.doc_settings
    local is_reload = QuickLayout.is_reload
    QuickLayout.is_reload = false
    local signature = getSignature(ui)
    local is_stored = document:hasCacheFile() and not document:isCacheFileStale()
        and settings:readSetting("lite_layout") == signature
    settings:saveSetting("lite_layout", signature)
    if is_reload or is_stored or not ui.rolling.partial_rerendering or ui.view.view_mode ~= "page"
            or document.configurable.font_kerning ~= FULL
            or not document:hasVerticalContent() or not hasChapters(document.file) then
        return
    end
    logger.info("lite: quick layout")
    ui.rolling.quick_layout = signature
    settings:delSetting("lite_layout")
    document:setFontKerning(FAST)
end

-- The reader is ready, but nothing is on the screen yet
function QuickLayout.finish(ui)
    if not ui.rolling or not ui.rolling.quick_layout then return end
    ui.document:enablePartialRerendering(true)
    ui.document:setFontKerning(FULL)
    ui.rolling:onUpdatePos()
end

-- The engine stores its layout now: remember which settings it was made with
function QuickLayout.onClose(ui)
    if ui.rolling and not ui.rolling.quick_layout and not ui.document:isRerenderingDelayed() then
        ui.doc_settings:saveSetting("lite_layout", getSignature(ui))
    end
end

QuickLayout.getSignature = getSignature

return QuickLayout
