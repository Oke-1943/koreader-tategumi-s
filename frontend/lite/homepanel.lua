-- Content of the panel in the library (file manager)

local Device = require("device")
local Event = require("ui/event")
local Panel = require("lite/panel")
local UIManager = require("ui/uimanager")
local common = require("lite/commonrows")
local tr = require("lite/tr")

local HomePanel = {}

function HomePanel.show(ui)
    local panel
    local function rows_func()
        local rows = {}
        if ui.coverbrowser then
            table.insert(rows, {
                choice = tr("This folder", "フォルダ表示"),
                options = {
                    { tr("Covers", "表紙"), "mosaic" },
                    { tr("Details", "表紙と情報"), "list" },
                    { tr("Names", "名前のみ"), "classic" },
                },
                get = function() return ui.file_chooser.display_mode_type or "classic" end,
                set = function(value)
                    local modes = { mosaic = "mosaic_image", list = "list_image_meta", classic = "classic" }
                    ui:handleEvent(Event:new("SetDisplayMode", modes[value]))
                end,
            })
        end
        table.insert(rows, {
            choice = tr("Sort by", "並び順"),
            options = {
                { tr("Name", "名前"), "strcoll" },
                { tr("Last read", "読んだ順"), "access" },
                { tr("Date", "日付"), "date" },
            },
            get = function() return G_reader_settings:readSetting("collate") or "strcoll" end,
            set = function(value) ui:handleEvent(Event:new("SetSortBy", value)) end,
        })
        table.insert(rows, common.sizeRow(function() return panel end))
        if Device:hasColorScreen() then
            table.insert(rows, {
                choice = tr("Rendering", "色"),
                options = { { tr("Color", "カラー"), true }, { tr("Grayscale", "白黒"), false } },
                get = function() return G_reader_settings:isTrue("color_rendering") end,
                set = function(value)
                    G_reader_settings:saveSetting("color_rendering", value)
                    require("document/canvascontext"):setColorRenderingEnabled(value)
                    UIManager:broadcastEvent(Event:new("ColorRenderingUpdate"))
                end,
            })
        end
        for _, row in ipairs(common.orientationRows(function() return panel end)) do
            table.insert(rows, row)
        end
        for _, row in ipairs(common.lightRows(ui)) do
            table.insert(rows, row)
        end
        return rows
    end
    panel = Panel:new{
        rows_func = rows_func,
        nav = {
            { tr("Recent", "最近の本"), function() ui:handleEvent(Event:new("ShowHist")) end },
            { tr("Favorites", "お気に入り"), function() ui:handleEvent(Event:new("ShowColl")) end },
            { tr("Find a book", "本を探す"), function() ui:handleEvent(Event:new("ShowFileSearch")) end },
            { tr("Files", "ファイル"), function() ui:onShowPlusMenu() end },
            { tr("Commands", "コマンド"), function() require("lite/commands").show(ui) end },
            { tr("Exit", "終了"), function() ui.menu:exitOrRestart() end },
        },
    }
    UIManager:show(panel)
    return true
end

return HomePanel
