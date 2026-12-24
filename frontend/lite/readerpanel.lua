-- Content of the panel while a book is open

local bit = require("bit")

local Device = require("device")
local Event = require("ui/event")
local NumberPanel = require("lite/numberpanel")
local Panel = require("lite/panel")
local Ruby = require("lite/ruby")
local Screen = Device.screen
local Scrubber = require("lite/scrubber")
local Spread = require("lite/spread")
local UIManager = require("ui/uimanager")
local common = require("lite/commonrows")
local tr = require("lite/tr")

local ReaderPanel = {}

local function clamp(value, min, max)
    return math.max(min, math.min(value, max))
end

-- Rows for EPUB & co, laid out by crengine
local function textRows(ui, get_panel)
    local conf = ui.document.configurable
    local rows = {}

    local function back() ReaderPanel.showSettings(ui) end
    local function number(row)
        row.get_panel, row.back = get_panel, back
        table.insert(rows, NumberPanel.row(row))
    end

    -- A document setting, also becoming the default of books not opened yet
    local function setting(label, name, min, max, step, default, format, event)
        number{
            label = label, min = min, max = max, step = step, default = default, format = format,
            get = function() return conf[name] end,
            set = function(value, panel)
                conf[name] = value
                panel:defer(name, function()
                    G_reader_settings:saveSetting("copt_" .. name, value)
                    ui:handleEvent(Event:new(event, value))
                end)
            end,
        }
    end
    setting(tr("Font size", "文字の大きさ"), "font_size", 6, 120, 1, 22, "%g", "SetFontSize")
    -- 0 is the regular weight (400), and each unit is 100
    setting(tr("Font weight", "文字の太さ"), "font_base_weight", -3, 5.5, 0.5, 0, "%g", "SetFontBaseWeight")
    setting(tr("Line spacing", "行間"), "line_spacing", 30, 400, 5, 100, "%d%%", "SetLineSpace")

    -- The four margins together
    number{
        label = tr("Margins", "余白"), min = 0, max = 200, step = 5, default = 10, format = "%d",
        get = function() return conf.h_page_margins[1] end,
        set = function(value, panel)
            conf.h_page_margins = { value, value }
            conf.t_page_margin = value
            conf.b_page_margin = value
            panel:defer("margins", function()
                for _, name in ipairs({ "h_page_margins", "t_page_margin", "b_page_margin" }) do
                    G_reader_settings:saveSetting("copt_" .. name, conf[name])
                end
                ui.typeset.unscaled_margins = { value, value, value, value }
                ui:handleEvent(Event:new("SetPageMargins", ui.typeset.unscaled_margins))
            end)
        end,
    }

    local is_cjk = ui.lite:mayBeCJK()
    if is_cjk then table.insert(rows, {
        choice = tr("Direction", "組方向"),
        options = {
            { tr("Book", "本の指定"), "auto" },
            { tr("Vertical", "縦書き"), "vertical" },
            { tr("Horizontal", "横書き"), "horizontal" },
        },
        get = function() return ui.lite:getDirection() end,
        set = function(value)
            get_panel():onClose() -- the document is going to be reloaded
            ui.lite:setDirection(value)
        end,
    }) end
    table.insert(rows, {
        link = tr("Font", "書体"),
        get = function() return ui.lite:getFontName(ui.font.font_face) end,
        tap = function() ui.lite:showFontList() end,
    })

    if not is_cjk then return rows end

    -- Ruby
    local function applyRuby(panel)
        panel:defer("ruby", function()
            ui:handleEvent(Event:new("ApplyStyleSheet"))
            -- The text does not move when ruby goes away: without a full refresh,
            -- e-ink screens may keep traces of it
            UIManager:setDirty("all", "full")
        end)
    end
    local show_ruby = Ruby.get("show")
    table.insert(rows, {
        choice = tr("Ruby", "ルビ"),
        options = { { tr("Show", "表示"), true }, { tr("Hide", "非表示"), false } },
        get = function() return show_ruby end,
        set = function(value)
            Ruby.set("show", value)
            G_reader_settings:flush()
            applyRuby(get_panel())
        end,
    })
    for _, item in ipairs{
        { tr("Ruby size", "ルビの大きさ"), "size" },
        { tr("Ruby letter spacing", "ルビの字間"), "spacing" },
        { tr("Ruby distance", "ルビと本文の間"), "gap" },
    } do
        local label, key = item[1], item[2]
        local range = Ruby.ranges[key]
        if show_ruby then
            number{
                label = label, min = range.min, max = range.max, step = range.step,
                default = Ruby.defaults[key], format = "%d%%",
                get = function() return Ruby.get(key) end,
                set = function(value, panel)
                    Ruby.set(key, value)
                    applyRuby(panel)
                end,
            }
        else
            table.insert(rows, { step = label, get = function() return "—" end })
        end
    end

    return rows
end

local function directionRow(ui)
    local BD = require("ui/bidi")
    return {
        choice = tr("Page order", "めくる方向"),
        options = {
            { tr("Right to left", "右から左"), true },
            { tr("Left to right", "左から右"), false },
        },
        get = function() return ui.view.inverse_reading_order ~= BD.mirroredUILayout() end,
        set = function(value)
            ui:handleEvent(Event:new("ToggleReadingOrder", value ~= BD.mirroredUILayout()))
            if ui.view.spread then -- Swap the pages
                ui:handleEvent(Event:new("RedrawCurrentPage"))
            end
        end,
    }
end

-- Rows for comics and PDF
local function pageRows(ui, get_panel)
    local conf = ui.document.configurable
    local rows = { directionRow(ui) }
    if ui.rolling then return rows end -- (EPUB comic)
    table.insert(rows, {
        choice = tr("Fit", "表示"),
        options = {
            { tr("Page", "全体"), "page" },
            { tr("Width", "横幅"), "pagewidth" },
            { tr("Crop", "余白を切る"), "content" },
        },
        get = function() return ui.zooming.zoom_mode end,
        set = function(value)
            conf.trim_page = value == "content" and 1 or 3
            ui:handleEvent(Event:new("SetZoomMode", value))
            ui:handleEvent(Event:new("RedrawCurrentPage"))
        end,
    })
    if ui.lite:isComic() then
        local landscape = Screen:getWidth() > Screen:getHeight()
        if not Device:isAndroid() then table.insert(rows, {
            choice = tr("Screen", "画面の向き"),
            options = {
                { tr("Portrait", "縦"), false },
                { tr("Landscape", "横"), true },
            },
            get = function() return landscape end,
            set = function()
                get_panel():onClose()
                ui:handleEvent(Event:new("SetRotationMode", bit.bxor(Screen:getRotationMode(), 1)))
            end,
        }) end
        if landscape and Spread.isSupported(ui) then
            table.insert(rows, {
                choice = tr("Facing pages", "見開き"),
                options = { { tr("On", "する"), true }, { tr("Off", "しない"), false } },
                get = Spread.isEnabled,
                set = function(value)
                    G_reader_settings:saveSetting("lite_spread", value)
                    ui:handleEvent(Event:new("RedrawCurrentPage"))
                end,
            })
            if Spread.isEnabled() then
                table.insert(rows, {
                    choice = tr("Pairs", "見開きの組"),
                    options = {
                        { tr("Cover alone", "表紙は1枚"), false },
                        { tr("From the cover", "表紙から2枚"), true },
                    },
                    get = function() return Spread.isShifted(ui) end,
                    set = function(value)
                        ui.doc_settings:saveSetting("lite_spread_shift", value or nil)
                        ui:handleEvent(Event:new("RedrawCurrentPage"))
                    end,
                })
            end
        end
    end
    table.insert(rows, NumberPanel.row{
        label = tr("Contrast", "濃さ"), min = 0.4, max = 12, step = 0.2, default = 1, format = "%.1f",
        get_panel = get_panel,
        back = function() ReaderPanel.showSettings(ui) end,
        get = function() return conf.contrast end,
        set = function(value, panel)
            conf.contrast = value
            panel:defer("contrast", function()
                G_reader_settings:saveSetting("kopt_contrast", value)
                ui:handleEvent(Event:new("GammaUpdate", value, true))
                ui:handleEvent(Event:new("RedrawCurrentPage"))
            end)
        end,
    })
    return rows
end

-- The progress bar and page number at the bottom of the page
local function statusBarRow(ui)
    local footer = ui.view.footer
    return {
        choice = tr("Progress bar", "進捗バー"),
        options = { { tr("Show", "表示"), true }, { tr("Hide", "非表示"), false } },
        get = function() return ui.view.footer_visible end,
        set = function(value)
            if value and footer.has_no_mode then
                footer.settings.disable_progress_bar = false
            end
            footer:applyFooterMode(value and footer.mode_list.page_progress or footer.mode_list.off)
            if ui.lite:isComic() or ui.lite.is_image_book then
                G_reader_settings:saveSetting("lite_comic_bar", value)
            else
                G_reader_settings:saveSetting("reader_footer_mode", footer.mode)
            end
            footer:onUpdateFooter(true)
            footer:rescheduleFooterAutoRefreshIfNeeded()
        end,
    }
end

function ReaderPanel.show(ui)
    local panel
    ui.keyselection:stopHighlightIndicator(true)
    ui.toc:fillToc()
    local has_toc = #ui.toc.toc > 0

    local function rows_func()
        local page, pages = ui:getCurrentPage(), ui.document:getPageCount()
        local function go(by)
            return function() ui:handleEvent(Event:new("GotoPage", clamp(page + by, 1, pages))) end
        end
        local position = {
            step = "", -- all the width for the buttons
            dec_text = "−10",
            inc_text = "+10",
            get = function() return ("%d%%"):format(page * 100 / pages) end,
            dec = page > 1 and go(-10) or nil,
            inc = page < pages and go(10) or nil,
            tap = function() ui:handleEvent(Event:new("ShowSkimtoDialog")) end,
        }
        if has_toc then
            position.first = { tr("◂ ch.", "前の章"), function() ui:handleEvent(Event:new("GotoPrevChapter")) end }
            position.last = { tr("ch. ▸", "次の章"), function() ui:handleEvent(Event:new("GotoNextChapter")) end }
        end
        return { position }
    end

    local has_bookmark = ui.bookmark:isPageBookmarked()
    local nav = {
        { tr("Close book", "本を閉じる"), function() ui.lite:closeBook() end },
        { tr("Contents", "目次"), function() ui:handleEvent(Event:new("ShowToc")) end },
        { has_bookmark and tr("Unmark", "しおり削除") or tr("Bookmark", "しおり追加"),
            function() ui:handleEvent(Event:new("ToggleBookmark")) end },
        { tr("Bookmarks", "しおり一覧"), function() ui:handleEvent(Event:new("ShowBookmark")) end },
        { tr("Search", "本文検索"), function() ui:handleEvent(Event:new("ShowFulltextSearchInput")) end },
        { tr("Settings", "設定"), function() ReaderPanel.showSettings(ui) end },
    }
    local suffix = ui.document.file:lower():match("%.(%w+)$")
    if ui.lite.is_image_book or suffix == "cbz" or suffix == "cbr" or suffix == "cbt" then
        table.remove(nav, 5) -- No text to search in
    end
    panel = Panel:new{
        rows_func = rows_func,
        header_func = function(parent)
            return Scrubber:new{
                ui = ui,
                width = Screen:getWidth(),
                show_parent = parent,
                done_callback = function()
                    UIManager:nextTick(function() parent:update() end)
                end,
            }
        end,
        nav = nav,
    }
    require("ui/uimanager"):show(panel)
    return true
end

-- How the book looks. Opened from the panel above, which stays low to leave the page visible.
function ReaderPanel.showSettings(ui)
    local panel
    local function get_panel() return panel end
    panel = Panel:new{
        rows_func = function()
            local rows = (ui.rolling and not ui.lite.is_image_book and textRows or pageRows)(ui, get_panel)
            for _, row in ipairs(common.orientationRows(get_panel)) do
                table.insert(rows, row)
            end
            table.insert(rows, statusBarRow(ui))
            for _, row in ipairs(common.lightRows(ui)) do
                table.insert(rows, row)
            end
            return rows
        end,
        nav = {
            { tr("Back", "戻る"), function() ReaderPanel.show(ui) end },
            { tr("Done", "閉じる"), function() end },
        },
    }
    UIManager:show(panel)
end

return ReaderPanel
