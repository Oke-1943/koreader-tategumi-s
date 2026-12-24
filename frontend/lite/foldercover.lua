--[[--
Which book gives its cover to a folder: its first one, or the first one of its subfolders.
]]

local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")

local extensions = {}
for ext in ("epub kepub fb2 mobi prc azw azw3 pdf djvu cbz cbr cbt cb7"):gmatch("%S+") do
    extensions[ext] = true
end

local FolderCover = {}

local MAX_DEPTH = 3
local cache = {} -- { [folder] = { modification time, file or false } }

local function find(folder, depth)
    local modification = lfs.attributes(folder, "modification")
    if not modification then return false end
    local known = cache[folder]
    if known and known[1] == modification and (not known[2] or lfs.attributes(known[2], "mode") == "file") then
        return known[2]
    end
    local books, folders = {}, {}
    local ok, iter, dir = pcall(lfs.dir, folder)
    if ok then
        for name in iter, dir do
            if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                local ext = name:lower():match("%.(%w+)$")
                local mode = lfs.attributes(folder .. "/" .. name, "mode")
                if mode == "file" and extensions[ext] then
                    table.insert(books, name)
                elseif mode == "directory" and depth < MAX_DEPTH then
                    table.insert(folders, name)
                end
            end
        end
    end
    table.sort(books, ffiUtil.strcoll)
    local result = books[1] and folder .. "/" .. books[1] or false
    if not result then
        table.sort(folders, ffiUtil.strcoll)
        for _, name in ipairs(folders) do
            result = find(folder .. "/" .. name, depth + 1)
            if result then break end
        end
    end
    cache[folder] = { modification, result }
    return result
end

function FolderCover.get(folder)
    return find((folder:gsub("(.)/+$", "%1")), 1) or nil
end

return FolderCover
