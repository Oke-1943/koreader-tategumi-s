-- Content of the panel in the library (file manager)

local Device = require("device")
local Event = require("ui/event")
local Caption = require("lite/caption")
local Library = require("lite/library")
local Panel = require("lite/panel")
local UIManager = require("ui/uimanager")
local common = require("lite/commonrows")
local tr = require("lite/tr")

local HomePanel = {}

function HomePanel.show(ui)
    local panel
    local function rows_func()
        local rows = { {
            choice = tr("Shelf", "本棚"),
            options = { { tr("Folders", "フォルダ"), false }, { tr("Library", "ライブラリ"), true } },
            get = Library.isActive,
            set = function(value)
                panel:onClose()
                if value then Library.enter(ui) else Library.leave() end
            end,
        } }
        local in_library = Library.isActive()
        if in_library then
            table.insert(rows, {
                link = tr("Folders", "対象フォルダ"),
                get = function() return tr("Choose", "選ぶ") end,
                tap = function() Library.showFolders(ui) end,
            })
        end
        local in_groups = in_library and Library.isGroupList()
        if ui.coverbrowser and in_groups then
            table.insert(rows, {
                choice = tr("This list", "一覧の表示"),
                options = { { tr("Covers", "表紙"), "covers" }, { tr("List", "リスト"), "list" } },
                get = Library.getGroupView,
                set = function(value)
                    G_reader_settings:saveSetting("lite_library_group_view", value)
                    Library.show(ui)
                    UIManager:close(panel)
                    panel.closed = false
                    UIManager:show(panel)
                end,
            })
        end
        if ui.coverbrowser and (in_library and not (in_groups and Library.getGroupView() == "list")
                or not in_library and ui.file_chooser.display_mode_type == "mosaic") then
            -- Lay out the covers again, below this panel
            local function redraw()
                if in_library then
                    Library.show(ui)
                    -- Keep the panel above
                    UIManager:close(panel)
                    panel.closed = false
                    UIManager:show(panel)
                else
                    ui.file_chooser:updateItems()
                end
            end
            local columns = ui.file_chooser.nb_cols_portrait
            local function change(by)
                local value = columns + by
                return value >= 2 and value <= 8 and function()
                    ui.coverbrowser.setColumns(value)
                    ui.file_chooser.nb_cols_portrait = nil -- (use the ones of the class)
                    ui.file_chooser.nb_rows_portrait = nil
                    ui.file_chooser.nb_cols_landscape = nil
                    ui.file_chooser.nb_rows_landscape = nil
                    redraw()
                end or nil
            end
            table.insert(rows, {
                step = tr("Cover size", "表紙の大きさ"),
                get = function() return ("%d%s"):format(columns, tr(" per row", "冊／行")) end,
                dec = change(1),
                inc = change(-1),
            })
            if not in_groups then table.insert(rows, {
                choice = tr("Titles", "題名"),
                options = { { tr("Show", "表示"), true }, { tr("Hide", "非表示"), false } },
                get = Caption.isEnabled,
                set = function(value)
                    Caption.setEnabled(value)
                    redraw()
                end,
            }) end
        end
        if ui.coverbrowser and not in_library then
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
        if not in_library then table.insert(rows, {
            choice = tr("Sort by", "並び順"),
            options = {
                { tr("Name", "名前"), "strcoll" },
                { tr("Last read", "読んだ順"), "access" },
                { tr("Date", "日付"), "date" },
            },
            get = function() return G_reader_settings:readSetting("collate") or "strcoll" end,
            set = function(value) ui:handleEvent(Event:new("SetSortBy", value)) end,
        }) end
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
            Library.isActive()
                and { tr("Rescan", "本を更新"), function() Library.refresh(ui, true) end }
                or { tr("Files", "ファイル"), function() ui:onShowPlusMenu() end },
            { tr("Commands", "コマンド"), function() require("lite/commands").show(ui) end },
            { tr("Exit", "終了"), function() ui.menu:exitOrRestart() end },
        },
    }
    UIManager:show(panel)
    return true
end

return HomePanel
