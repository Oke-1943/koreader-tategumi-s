--[[--
Library: all the books of some folders, by author, series or title.
It is shown over the file manager, which stays one tap away.
]]

local Blitbuffer = require("ffi/blitbuffer")
local BookData = require("lite/bookdata")
local BookList = require("ui/widget/booklist")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LineWidget = require("ui/widget/linewidget")
local Geom = require("ui/geometry")
local Size = require("ui/size")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local lfs = require("libs/libkoreader-lfs")
local tr = require("lite/tr")
local Screen = Device.screen

local Library = {
    group = nil, -- key of the author or series being shown
    pages = {}, -- last page of each list
}

local tabs = {
    { "author", tr("Authors", "作者") },
    { "series", tr("Series", "シリーズ") },
    { "title", tr("Titles", "題名") },
}

function Library.isActive()
    return G_reader_settings:readSetting("lite_home") == "library"
end

local function getTab()
    return G_reader_settings:readSetting("lite_library_tab") or "author"
end

-- Title bar with the tabs below
local LibraryBar = TitleBar:extend{}

function LibraryBar:init()
    TitleBar.init(self)
    local height = Screen:scaleBySize(40)
    local row = HorizontalGroup:new{}
    for _, tab in ipairs(tabs) do
        local selected = tab[1] == getTab()
        table.insert(row, Button:new{
            text = tab[2],
            width = math.floor(self.width / #tabs),
            height = height,
            padding = 0,
            bordersize = 0,
            radius = 0,
            text_font_size = 18,
            text_font_bold = selected,
            preselect = selected,
            callback = function()
                Library.group = nil
                G_reader_settings:saveSetting("lite_library_tab", tab[1])
                Library.show(Library.ui)
            end,
            show_parent = self.show_parent,
        })
    end
    local tabs_group = VerticalGroup:new{
        row,
        LineWidget:new{
            background = Blitbuffer.COLOR_BLACK,
            dimen = Geom:new{ w = self.width, h = Size.line.medium },
        },
    }
    tabs_group.overlap_offset = { 0, self.titlebar_height }
    table.insert(self, tabs_group)
    self.titlebar_height = self.titlebar_height + tabs_group:getSize().h
    self.dimen.h = self.titlebar_height
    self._size.h = self.titlebar_height
end

local function makeItems()
    local tab = getTab()
    if tab == "title" then
        return BookData.getByTitle(), true
    end
    local items = {}
    for _, group in ipairs(BookData.getGroups(tab)) do
        local name = group.name or tab == "author" and tr("Unknown author", "作者不明") or tr("No series", "シリーズなし")
        if group.key == Library.group then
            return group, true, name
        end
        table.insert(items, {
            text = name,
            mandatory = tostring(#group),
            group = group.key,
            cover_file = group[1].file,
        })
    end
    Library.group = nil
    return items
end

-- Authors and series: list or covers
function Library.isGroupList()
    return Library.group == nil and getTab() ~= "title"
end

function Library.getGroupView()
    return G_reader_settings:readSetting("lite_library_group_view") or "list"
end

function Library.close()
    local menu = Library.menu
    Library.menu = nil
    if menu then UIManager:close(menu) end
end

-- Back to the folders, for good
function Library.leave()
    G_reader_settings:saveSetting("lite_home", "folders")
    G_reader_settings:flush()
    Library.close()
    if Library.ui.file_chooser then Library.ui.file_chooser:refreshPath() end
end

local function showBookDialog(item, menu)
    local filemanagerutil = require("apps/filemanager/filemanagerutil")
    local ui = Library.ui
    local dialog
    local function close() UIManager:close(dialog) end
    local function update()
        close()
        menu:updateItems(1, true)
    end
    local been_opened = BookList.hasBookBeenOpened(item.file)
    local settings = been_opened and BookList.getDocSettings(item.file) or item.file
    local props = ui.coverbrowser and ui.coverbrowser:getBookInfo(item.file)
    dialog = ButtonDialog:new{
        title = item.text,
        title_align = "center",
        buttons = {
            filemanagerutil.genStatusButtonsRow(settings, update),
            {
                filemanagerutil.genResetSettingsButton(settings, update),
                ui.collections:genAddToCollectionButton(item.file, close, update),
            },
            {
                {
                    text = tr("Show folder", "フォルダを開く"),
                    callback = function()
                        close()
                        Library.leave()
                        ui.file_chooser:changeToPath(item.file:match("^(.*)/"), item.file)
                    end,
                },
                filemanagerutil.genBookInformationButton(settings, props, close),
            },
        },
    }
    UIManager:show(dialog)
end

function Library.show(ui)
    Library.ui = ui
    local previous = Library.menu
    local items, are_books, group_name = makeItems()
    if are_books then
        for _, book in ipairs(items) do
            book.text = book.title
            book.mandatory = ""
        end
    end
    local with_covers = ui.coverbrowser and (are_books or Library.getGroupView() == "covers")
    local list_id = getTab() .. "\n" .. (Library.group or "")
    local menu
    local bar = LibraryBar:new{
        fullscreen = "true",
        align = "center",
        title = group_name or tr("Library", "ライブラリ"),
        title_top_padding = Screen:scaleBySize(6),
        button_padding = Screen:scaleBySize(5),
        left_icon = group_name and "chevron.left" or "appbar.filebrowser",
        left_icon_size_ratio = 1,
        left_icon_tap_callback = function()
            if Library.group then menu:onClose() else Library.leave() end
        end,
        right_icon = "appbar.menu",
        right_icon_size_ratio = 1,
        right_icon_tap_callback = function() require("lite/homepanel").show(ui) end,
    }
    menu = BookList:new{
        name = "lite_library",
        custom_title_bar = bar,
        ui = ui,
        is_enable_shortcut = false,
        single_line = true,
        items_font_size = 22,
        items_mandatory_font_size = 18,
        item_table = with_covers and {} or items,
        onResume = Library.checkSoon,
        onNotCharging = Library.checkSoon, -- (unplugged from the computer)
        onMenuSelect = function(_, item)
            Library.pages[list_id] = menu.page
            if item.group then
                Library.group = item.group
                Library.show(ui)
            elseif lfs.attributes(item.file, "mode") == "file" then
                ui:openFile(item.file, nil, Library.close)
            else
                Library.refresh(ui)
            end
        end,
        onMenuHold = function(_, item)
            if item.file then showBookDialog(item, menu) end
            return true
        end,
        -- Back key, swipe down
        onClose = function()
            if Library.group then
                Library.group = nil
                Library.show(ui)
            elseif not require("lite/leave")() then
                UIManager:show(ConfirmBox:new{
                    text = tr("Exit?", "終了しますか？"),
                    ok_text = tr("Exit", "終了"),
                    ok_callback = function()
                        Library.close()
                        ui:onClose()
                    end,
                })
            end
            return true
        end,
        onSwipe = function(this, arg, ges)
            -- Down: only the way out where there is no back key
            if ges.direction == "south" and not Library.group and Device:isAndroid() then return true end
            return BookList.onSwipe(this, arg, ges)
        end,
        onScreenResize = function()
            UIManager:nextTick(function()
                if Library.menu == menu then Library.show(ui) end
            end)
        end,
    }
    menu.lite_list_id = list_id
    bar.show_parent = menu
    if with_covers then
        ui.coverbrowser.setupBookMenu(menu)
        menu.item_table = items
        menu.page = Library.pages[list_id] or 1
        menu:updateItems(1)
    elseif Library.pages[list_id] then
        menu:onGotoPage(math.min(Library.pages[list_id], menu.page_num))
    end
    Library.menu = menu
    UIManager:show(menu)
    if previous then UIManager:close(previous) end
end

-- The folder on the screen, when the library is not used
local function checkFolder()
    local manager = require("apps/filemanager/filemanager").instance
    if not manager or UIManager:getTopmostVisibleWidget() ~= manager then return end
    for _, item in ipairs(manager.file_chooser.item_table) do
        local old = item.is_file and item.attr
        local new = old and lfs.attributes(item.path)
        if old and (not new or new.modification ~= old.modification or new.size ~= old.size) then
            manager:onRefresh()
            return
        end
    end
end

local function check()
    if not Library.isActive() then return checkFolder() end
    local menu = Library.menu
    if menu and UIManager:getTopmostVisibleWidget() == menu and BookData.hasChanged() then
        Library.pages[menu.lite_list_id] = menu.page
        Library.refresh(Library.ui)
    end
end

-- Back in the app: Calibre may have sent books, or changed what it says about them
function Library.checkSoon()
    UIManager:unschedule(check)
    UIManager:scheduleIn(1, check)
end

-- Look for new books, then show the library. all: read all of them again
function Library.refresh(ui, all)
    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        local last = 0
        BookData.scan(function(done, total)
            -- E-ink: few updates
            local now = os.time()
            if now - last >= 2 then
                last = now
                return Trapper:info(tr("Reading books: ", "本を読み込み中：") .. ("%d / %d"):format(done, total), true)
            end
        end, all)
        Trapper:clear()
        Library.show(ui)
    end)
end

function Library.showFolders(ui, callback)
    local message = require("ui/widget/infomessage"):new{
        text = tr("Looking for folders with books…", "本のあるフォルダを探しています…"),
    }
    UIManager:show(message)
    UIManager:forceRePaint()
    local picker = require("lite/folderpicker"):new{
        is_book = BookData.isBook,
        folders = BookData.getFolders(),
        callback = function(folders)
            BookData.setFolders(folders)
            G_reader_settings:flush()
            if callback then callback() else Library.refresh(ui) end
        end,
    }
    UIManager:close(message)
    UIManager:show(picker)
end

-- Chosen by the user
function Library.enter(ui)
    local function start()
        G_reader_settings:saveSetting("lite_home", "library")
        G_reader_settings:flush()
        Library.refresh(ui)
    end
    if BookData.getFolders()[1] then
        start()
    else
        Library.showFolders(ui, start)
    end
end

-- The file manager has just been shown
function Library.onFileManagerShown(ui)
    if not Library.isActive() or not BookData.getFolders()[1] then return end
    Library.menu = nil
    if BookData.scanned and not BookData.hasChanged() then
        Library.show(ui)
    else
        Library.refresh(ui)
    end
end

return Library
