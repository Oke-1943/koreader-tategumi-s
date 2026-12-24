--[[--
Choose the folders of the library with checkboxes. Only the folders with books are listed,
with the number of books in them. A checked folder includes those in it.

A tap on a row checks it, a tap on its right end shows the folders in it.
]]

local Button = require("ui/widget/button")
local Device = require("device")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputPump = require("lite/inputpump")
local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local tr = require("lite/tr")
local Screen = Device.screen

local FolderPicker = InputContainer:extend{
    name = "lite_folderpicker",
    is_book = nil, -- function(file name)
    folders = nil, -- array of paths
    callback = nil, -- function(array of paths)
    covers_fullscreen = true,
}

local ENTER_FROM = 0.72 -- of the width of a row

local function isSkipped(name, depth)
    return name:sub(1, 1) == "." or name:match("%.sdr$") or name:match("^koreader") or name == "LOST.DIR"
        or depth == 1 and (name == "Android" or name == "system" or name == "extensions")
end

-- Returns { path =, name =, parent =, count =, [1..n] = folders in it }, or nil without books
local function scan(self, path, name, parent, depth)
    local node = { path = path, name = name, parent = parent, count = 0 }
    InputPump.pump()
    local ok, iter, dir = pcall(lfs.dir, path)
    if not ok then return end
    local folders = {}
    for entry in iter, dir do
        if self.is_book(entry) then
            node.count = node.count + 1
        elseif not isSkipped(entry, depth) and lfs.attributes(path .. "/" .. entry, "mode") == "directory" then
            table.insert(folders, entry)
        end
    end
    if depth < 12 then
        table.sort(folders, ffiUtil.strcoll)
        for _, entry in ipairs(folders) do
            local child = scan(self, path .. "/" .. entry, entry, node, depth + 1)
            if child then
                node.count = node.count + child.count
                table.insert(node, child)
            end
        end
    end
    return node.count > 0 and node or nil
end

local function getRoots()
    local roots = { { Device.home_dir or "/", tr("All the books of the device", "端末のすべての本") } }
    if Device:isAndroid() then
        local ok, iter, dir = pcall(lfs.dir, "/storage")
        if ok then
            for name in iter, dir do
                if name:match("^%x%x%x%x%-%x%x%x%x$") then
                    table.insert(roots, { "/storage/" .. name, tr("Memory card", "メモリーカード") })
                end
            end
        end
    end
    return roots
end

function FolderPicker:init()
    self.dimen = Screen:getSize()
    self.roots = {}
    self.selected = {} -- node -> true
    self.unlisted = {} -- without books for now, or elsewhere
    for _, root in ipairs(getRoots()) do
        local node = scan(self, root[1]:gsub("(.)/+$", "%1"), root[2], nil, 1)
        if node then table.insert(self.roots, node) end
    end
    for _, folder in ipairs(self.folders) do
        local node = self:find(folder)
        if node then
            node.path = folder -- (the same folder may have several paths)
            self.selected[node] = true
        else
            table.insert(self.unlisted, folder)
        end
    end
    self:build()
end

function FolderPicker:find(folder)
    local path = ffiUtil.realpath(folder)
    if not path then return end
    for _, root in ipairs(self.roots) do
        local root_path = ffiUtil.realpath(root.path)
        if path == root_path then return root end
        if path:sub(1, #root_path + 1) == root_path .. "/" then
            local node = root
            for name in path:sub(#root_path + 2):gmatch("[^/]+") do
                local found
                for _, child in ipairs(node) do
                    if child.name == name then found = child end
                end
                node = found
                if not node then return end
            end
            return node
        end
    end
end

-- The folder that includes this one, or itself
function FolderPicker:getSelectedAbove(node)
    while node do
        if self.selected[node] then return node end
        node = node.parent
    end
end

function FolderPicker:hasSelectedBelow(node)
    for _, child in ipairs(node) do
        if self.selected[child] or self:hasSelectedBelow(child) then return true end
    end
    return false
end

function FolderPicker:toggle(node)
    local above = self:getSelectedAbove(node)
    if above then
        self.selected[above] = nil
        -- Without this one: all the others
        while node ~= above do
            for _, other in ipairs(node.parent) do
                if other ~= node then self.selected[other] = true end
            end
            node = node.parent
        end
        return
    end
    local function clear(parent)
        for _, child in ipairs(parent) do
            self.selected[child] = nil
            clear(child)
        end
    end
    clear(node)
    self.selected[node] = true
end

function FolderPicker:getItems()
    local items = {}
    local function add(node, is_root)
        local text = (self:getSelectedAbove(node) and "☑ " or "☐ ") .. node.name
        if not self:getSelectedAbove(node) and self:hasSelectedBelow(node) then
            text = text .. tr(" (in part)", "（一部を選択中）")
        end
        table.insert(items, {
            text = text,
            mandatory = ("%d%s%s"):format(node.count, tr("", "冊"), (node[1] and not is_root) and "  ▸" or ""),
            node = node,
            can_enter = node[1] and not is_root,
        })
    end
    if self.shown then
        for _, node in ipairs(self.shown) do add(node) end
    else
        for _, root in ipairs(self.roots) do
            add(root, true)
            for _, node in ipairs(root) do add(node) end
        end
    end
    return items
end

function FolderPicker:build(page)
    local width, height = Screen:getWidth(), Screen:getHeight()
    local button_height = Screen:scaleBySize(46)
    self.menu = Menu:new{
        title = self.shown and self.shown.name or tr("Folders of the library", "ライブラリに入れるフォルダ"),
        subtitle = tr("Tap to check, ▸ to look inside", "タップで選択、右端の ▸ で中のフォルダを表示"),
        item_table = self:getItems(),
        width = width,
        height = height - button_height,
        is_borderless = true,
        is_popout = false,
        single_line = true,
        is_enable_shortcut = false,
        show_parent = self,
        onMenuSelect = function(menu, item, pos)
            if item.can_enter and pos and pos.x > ENTER_FROM then
                self.shown = item.node
                self:rebuild()
            else
                self:toggle(item.node)
                self:rebuild(menu.page)
            end
            return true
        end,
        onMenuHold = function() return true end,
        onClose = function()
            if self.shown then
                local parent = self.shown.parent
                self.shown = parent and parent.parent and parent or nil
                self:rebuild()
            else
                UIManager:close(self)
            end
            return true
        end,
    }
    if page and page > 1 then self.menu:onGotoPage(page) end
    local count = 0
    for _ in pairs(self.selected) do count = count + 1 end
    local function button(text, callback)
        return Button:new{
            text = text,
            width = math.floor(width / 2),
            height = button_height - 2,
            padding = 0,
            bordersize = 1,
            radius = 0,
            enabled = callback ~= nil,
            callback = callback,
            show_parent = self,
        }
    end
    self[1] = VerticalGroup:new{
        self.menu,
        HorizontalGroup:new{
            self.shown and button(tr("Back", "戻る"), function() self.menu:onClose() end)
                or button(tr("Cancel", "キャンセル"), function() UIManager:close(self) end),
            button(count > 0 and tr("Done (%d)", "決定（%dフォルダ）"):format(count) or tr("Done", "決定"),
                count > 0 and function() self:finish() end or nil),
        },
    }
end

function FolderPicker:rebuild(page)
    self:build(page)
    UIManager:setDirty(self, "ui")
end

function FolderPicker:finish()
    local folders = {}
    for node in pairs(self.selected) do table.insert(folders, node.path) end
    table.sort(folders)
    for _, folder in ipairs(self.unlisted) do table.insert(folders, folder) end
    UIManager:close(self)
    self.callback(folders)
end

function FolderPicker:onShow()
    UIManager:setDirty(self, "full")
    return true
end

function FolderPicker:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

function FolderPicker:onSetDimensions()
    self.dimen = Screen:getSize()
    self:rebuild()
end

return FolderPicker
