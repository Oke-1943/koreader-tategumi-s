-- Content of the panel while a book is open

local bit = require("bit")

local Device = require("device")
local Event = require("ui/event")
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

local nearest = Ruby.neighbour

-- Rows for EPUB & co, laid out by crengine
local function textRows(ui, get_panel)
    local conf = ui.document.configurable
    local rows = {}

    -- A document setting, also becoming the default of books not opened yet
    local function stepper(label, name, delta, min, max, format, event, make_arg)
        local function change(by)
            return function()
                conf[name] = clamp(conf[name] + by, min, max)
                get_panel():defer(name, function()
                    G_reader_settings:saveSetting("copt_" .. name, conf[name])
                    ui:handleEvent(Event:new(event, make_arg and make_arg(conf[name]) or conf[name]))
                end)
            end
        end
        return {
            step = label,
            get = function() return format:format(conf[name]) end,
            dec = conf[name] > min and change(-delta) or nil,
            inc = conf[name] < max and change(delta) or nil,
        }
    end
    table.insert(rows, stepper(tr("Font size", "文字の大きさ"), "font_size", 1, 6, 120, "%g", "SetFontSize"))
    -- 0 is the regular weight (400), and each unit is 100
    table.insert(rows, stepper(tr("Font weight", "文字の太さ"), "font_base_weight", 0.5, -3, 5.5, "%g", "SetFontBaseWeight"))
    table.insert(rows, stepper(tr("Line spacing", "行間"), "line_spacing", 5, 30, 400, "%d%%", "SetLineSpace"))

    -- The four margins together
    local margin = conf.h_page_margins[1]
    local margins = { 0, 5, 10, 15, 20, 30, 40, 50, 60, 80, 100, 120, 140, 160, 180, 200 }
    local function changeMargins(direction)
        local value = nearest(margins, margin, direction)
        return value and function()
            conf.h_page_margins = { value, value }
            conf.t_page_margin = value
            conf.b_page_margin = value
            get_panel():defer("margins", function()
                for _, name in ipairs({ "h_page_margins", "t_page_margin", "b_page_margin" }) do
                    G_reader_settings:saveSetting("copt_" .. name, conf[name])
                end
                ui.typeset.unscaled_margins = { value, value, value, value }
                ui:handleEvent(Event:new("SetPageMargins", ui.typeset.unscaled_margins))
            end)
        end
    end
    table.insert(rows, {
        step = tr("Margins", "余白"),
        get = function() return tostring(margin) end,
        dec = changeMargins(-1),
        inc = changeMargins(1),
    })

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
    local function applyRuby()
        get_panel():defer("ruby", function()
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
            applyRuby()
        end,
    })
    local function rubyRow(label, key, list, get_text)
        local value = Ruby.get(key)
        local function change(direction)
            local new_value = show_ruby and nearest(list, value, direction)
            return new_value and function()
                Ruby.set(key, new_value)
                applyRuby()
            end or nil
        end
        return {
            step = label,
            get = function() return show_ruby and get_text(value) or "—" end,
            dec = change(-1),
            inc = change(1),
        }
    end
    table.insert(rows, rubyRow(tr("Ruby size", "ルビの大きさ"), "size", Ruby.sizes,
        function(v) return v .. "%" end))
    table.insert(rows, rubyRow(tr("Ruby letter spacing", "ルビの字間"), "spacing", Ruby.spacings,
        function(v) return v .. "%" end))
    table.insert(rows, rubyRow(tr("Ruby distance", "ルビと本文の間"), "gap", Ruby.gaps,
        function(v) return v .. "%" end))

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
    local contrasts = { 0.4, 0.6, 0.8, 1, 1.3, 1.6, 2, 3, 4, 6, 8, 10, 12 }
    local function changeContrast(direction)
        local value = nearest(contrasts, conf.contrast, direction)
        return value and function()
            conf.contrast = value
            get_panel():defer("contrast", function()
                G_reader_settings:saveSetting("kopt_contrast", value)
                ui:handleEvent(Event:new("GammaUpdate", value, true))
                ui:handleEvent(Event:new("RedrawCurrentPage"))
            end)
        end
    end
    table.insert(rows, {
        step = tr("Contrast", "濃さ"),
        get = function() return ("%.1f"):format(conf.contrast) end,
        dec = changeContrast(-1),
        inc = changeContrast(1),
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
    local function get_panel() return panel end
    ui.keyselection:stopHighlightIndicator(true)
    ui.toc:fillToc()
    local has_toc = #ui.toc.toc > 0

    local function rows_func()
        local page, pages = ui:getCurrentPage(), ui.document:getPageCount()
        local rows = {
            {
                step = tr("Position", "読書位置"),
                dec_text = has_toc and tr("◂ ch.", "前の章") or "−10",
                inc_text = has_toc and tr("ch. ▸", "次の章") or "+10",
                get = function() return ("%d%%"):format(page * 100 / pages) end,
                dec = function() ui:handleEvent(has_toc and Event:new("GotoPrevChapter") or Event:new("GotoPage", math.max(page - 10, 1))) end,
                inc = function() ui:handleEvent(has_toc and Event:new("GotoNextChapter") or Event:new("GotoPage", math.min(page + 10, pages))) end,
                tap = function() ui:handleEvent(Event:new("ShowSkimtoDialog")) end,
            },
        }
        for _, row in ipairs((ui.rolling and not ui.lite.is_image_book
                and textRows or pageRows)(ui, get_panel)) do
            table.insert(rows, row)
        end
        for _, row in ipairs(common.orientationRows(get_panel)) do
            table.insert(rows, row)
        end
        table.insert(rows, statusBarRow(ui))
        for _, row in ipairs(common.lightRows(ui)) do
            table.insert(rows, row)
        end
        return rows
    end

    local has_bookmark = ui.bookmark:isPageBookmarked()
    local nav = {
        { tr("Library", "本棚"), function()
            local file = ui.document.file
            ui:onClose()
            ui:showFileManager(file)
        end },
        { tr("Contents", "目次"), function() ui:handleEvent(Event:new("ShowToc")) end },
        { has_bookmark and tr("Unmark", "しおり削除") or tr("Bookmark", "しおり追加"),
            function() ui:handleEvent(Event:new("ToggleBookmark")) end },
        { tr("Bookmarks", "しおり一覧"), function() ui:handleEvent(Event:new("ShowBookmark")) end },
        { tr("Search", "本文検索"), function() ui:handleEvent(Event:new("ShowFulltextSearchInput")) end },
        { tr("Commands", "コマンド"), function() require("lite/commands").show(ui) end },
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

return ReaderPanel
