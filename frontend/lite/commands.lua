--[[--
The command list: everything upstream offers in its menus and that is not in the
panel. A few direct entries, and a search among all menu items.
]]

local Menu = require("ui/widget/menu")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local tr = require("lite/tr")

local Commands = {}

-- { text, id of the item in the upstream menus }
local reader_entries = {
    { tr("Style tweaks (CSS)", "スタイル調整（CSS）"), "style_tweaks" },
    { tr("Hyphenation and typography", "組版・言語"), "typography" },
    { tr("Status bar", "ステータスバー"), "status_bar" },
    { tr("Page browser", "ページ一覧"), "page_browser" },
    { tr("Highlights", "ハイライト"), "highlight_options" },
    { tr("Book information", "本の情報"), "book_info" },
    { tr("Reset or save document settings", "この本の設定を初期化・既定にする"), "document_settings" },
}
local common_entries = {
    { tr("Dictionary", "辞書"), "dictionary_settings" },
    { tr("Taps and gestures", "タップとジェスチャー"), "taps_and_gestures" },
    { require("device"):isAndroid() and tr("Screen", "画面（回転・リフレッシュ）")
        or tr("Screen", "画面（回転・リフレッシュ・スリープ）"), "screen" },
    { tr("Network", "ネットワーク"), "network" },
    { tr("Plugin management", "プラグイン管理"), "plugin_management" },
    { tr("Language", "言語"), "language" },
}

local function findPath(items, id, path)
    for i, item in ipairs(items) do
        local item_path = path and (path .. "." .. i) or tostring(i)
        if type(item) == "table" then
            if item.id == id then
                return item_path, item
            end
            -- Tabs hold their items directly, menu items in a sub_item_table.
            -- (Dynamic tables have no static ids, no need to build them.)
            local found_path, found = findPath(path and item.sub_item_table or item, id, item_path)
            if found_path then
                return found_path, found
            end
        end
    end
end

-- menu: ReaderMenu or FileManagerMenu
local function openItem(menu, id)
    menu:onShowMenu(nil, true)
    local touch_menu = menu.menu_container[1]
    local path, item = findPath(touch_menu.tab_item_table, id)
    if item.sub_item_table or item.sub_item_table_func then
        touch_menu:openMenu(path .. ".1")
    else
        menu.menu_container = nil
        item.callback(touch_menu)
    end
end

function Commands.show(ui)
    local menu = ui.menu
    if menu.tab_item_table == nil then
        menu:setUpdateItemTable()
    end
    local list
    local items = {
        {
            text = tr("Search a setting by name…", "名前で検索して実行…"),
            bold = true,
            callback = function() menu:onMenuSearch() end,
        },
        {
            text = tr("All menus", "全メニューを開く"),
            bold = true,
            callback = function() menu:onShowMenu() end,
        },
    }
    for _, entries in ipairs({ ui.document and reader_entries or {}, common_entries }) do
        for _, entry in ipairs(entries) do
            if findPath(menu.tab_item_table, entry[2]) then
                table.insert(items, {
                    text = entry[1],
                    callback = function() openItem(menu, entry[2]) end,
                })
            end
        end
    end
    list = Menu:new{
        title = tr("Commands", "コマンド"),
        item_table = items,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        single_line = true,
        is_enable_shortcut = false,
        onMenuSelect = function(_, item)
            UIManager:close(list)
            item.callback()
        end,
        close_callback = function() UIManager:close(list) end,
    }
    UIManager:show(list)
end

return Commands
