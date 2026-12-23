--[[--
Title, authors and series of the books in some folders, for the library.

They are read from the files themselves (EPUB, as written by Calibre: including
the readings used for sorting), and kept in a file: only new or changed books are read.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local BookData = {}

local extensions = {}
for ext in ("epub epub3 kepub fb2 mobi prc azw azw3 pdf djvu cbz cbr cbt cb7"):gmatch("%S+") do
    extensions[ext] = true
end

local store

local function getStore()
    store = store or LuaSettings:open(DataStorage:getSettingsDir() .. "/lite_library.lua")
    return store
end

-- Text ---------------------------------------------------------------------

local function clean(text)
    if not text then return end
    text = util.htmlEntitiesToUtf8(text):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    return text ~= "" and text or nil
end

-- Full width ASCII to ASCII, ideographic space to space
local function toHalfWidth(text)
    text = text:gsub("\227\128\128", " ")
    text = text:gsub("\239\188([\129-\191])", function(c) return string.char(c:byte() - 0x60) end)
    return (text:gsub("\239\189([\128-\158])", function(c) return string.char(c:byte() - 0x20) end))
end

-- Katakana and hiragana, full and half width, upper and lower case sort together
local function sortKey(text)
    text = toHalfWidth(text):lower()
    text = text:gsub("\227([\130\131])([\128-\191])", function(a, b)
        local code = 0x3000 + (a:byte() - 0x80) * 64 + b:byte() - 0x80
        if code >= 0x30A1 and code <= 0x30F6 then
            return util.unicodeCodepointToUtf8(code - 0x60)
        end
    end)
    return (text:gsub("^[%s%p]+", ""))
end
BookData.sortKey = sortKey

local function sameKey(text)
    return (sortKey(text):gsub("%s", ""))
end

-- Reading files ------------------------------------------------------------

local function parseOpf(opf)
    local info = { authors = {} }
    local metadata = opf:match("<[%w:]*metadata.-</[%w:]*metadata>") or opf
    local refined = {} -- EPUB 3: { [id] = { property = value } }
    local collection
    for attributes, value in metadata:gmatch("<[%w:]*meta(%s[^>]-)>([^<]*)") do
        local name = attributes:match("%sname=[\"']([^\"']+)")
        local content = attributes:match("%scontent=\"([^\"]*)\"") or attributes:match("%scontent='([^']*)'")
        local property = attributes:match("%sproperty=[\"']([^\"']+)")
        local target = attributes:match("%srefines=[\"']#([^\"']+)")
        if name == "calibre:series" then
            info.series = clean(content)
        elseif name == "calibre:series_index" then
            info.volume = tonumber(content)
        elseif name == "calibre:title_sort" then
            info.title_sort = clean(content)
        elseif target and property then
            refined[target] = refined[target] or {}
            refined[target][property] = clean(value)
        elseif property == "belongs-to-collection" and not collection then
            collection = { name = clean(value), id = attributes:match("%sid=[\"']([^\"']+)") }
        end
    end
    if not info.series and collection then
        info.series = collection.name
        local position = collection.id and refined[collection.id] and refined[collection.id]["group-position"]
        info.volume = tonumber(position)
    end
    local id, title = metadata:match("<dc:title([^>]*)>([^<]*)")
    info.title = clean(title)
    id = id and id:match("%sid=[\"']([^\"']+)")
    info.title_sort = info.title_sort or id and refined[id] and refined[id]["file-as"]
    local file_as = {}
    for attributes, name in metadata:gmatch("<dc:creator([^>]*)>([^<]*)") do
        name = clean(name)
        if name then
            local author_id = attributes:match("%sid=[\"']([^\"']+)")
            table.insert(info.authors, name)
            table.insert(file_as, clean(attributes:match("file%-as=\"([^\"]*)\"")
                or author_id and refined[author_id] and refined[author_id]["file-as"]) or false)
        end
    end
    -- Calibre gives the readings of all the authors to each of them
    for i, name in ipairs(info.authors) do
        local reading = file_as[i]
        if reading and #info.authors > 1 then
            local parts = util.splitToArray(reading, " & ")
            reading = #parts == #info.authors and parts[i] or reading
        end
        info.authors[i] = { name, reading or nil }
    end
    return info
end

local function readZipped(file, is_epub)
    local reader = require("ffi/archiver").Reader:new()
    if not reader:open(file) then return end
    local pattern = is_epub and "%.opf$" or "^ComicInfo%.xml$"
    local path
    for entry in reader:iterate() do
        if entry.mode == "file" and entry.path:match(pattern) then
            path = entry.path
            break
        end
    end
    local content = path and reader:extractToMemory(path)
    reader:close()
    if not content then return end
    if is_epub then return parseOpf(content) end
    local info = {
        title = clean(content:match("<Title>([^<]*)")),
        series = clean(content:match("<Series>([^<]*)")),
        volume = tonumber(content:match("<Number>([^<]*)") or content:match("<Volume>([^<]*)")),
        authors = {},
    }
    for name in (clean(content:match("<Writer>([^<]*)")) or ""):gmatch("[^,]+") do
        table.insert(info.authors, { clean(name) })
    end
    return info
end

local function read(file)
    local dir, name = util.splitFilePathName(file)
    local base, ext = util.splitFileNameSuffix(name)
    ext = ext:lower()
    local info
    if ext:match("epub") then
        info = readZipped(file, true)
    else
        -- Calibre keeps the metadata next to the book; the same book may also be there as EPUB
        local sidecar = util.readFromFile(dir .. "metadata.opf")
        info = sidecar and parseOpf(sidecar)
            or ext == "cbz" and readZipped(file, false)
            or lfs.attributes(dir .. base .. ".epub", "mode") == "file" and readZipped(dir .. base .. ".epub", true)
    end
    info = info or { authors = {} }
    if not info.title then
        -- Names given by Calibre: "title - author"
        local title, author = base:match("^(.+) %- (.-)$")
        info.title = title or base
        if author and not info.authors[1] then info.authors = { { author } } end
    end
    return info
end

-- Folders ------------------------------------------------------------------

function BookData.getFolders()
    return G_reader_settings:readSetting("lite_library_folders") or {}
end

function BookData.setFolders(folders)
    G_reader_settings:saveSetting("lite_library_folders", folders)
end

-- progress(done, total) may return false to stop. Returns true if anything changed.
function BookData.scan(progress)
    local books = getStore():readSetting("books", {})
    local seen, todo = {}, {}
    for _, folder in ipairs(BookData.getFolders()) do
        util.findFiles(folder, function(path, name, attr)
            local ext = name:lower():match("%.(%w+)$")
            if not extensions[ext] or name:sub(1, 1) == "." or path:find("%.sdr/") or seen[path] then return end
            seen[path] = true
            local book = books[path]
            if not book or book.mtime ~= attr.modification or book.size ~= attr.size then
                table.insert(todo, { path, attr.modification, attr.size })
            end
        end)
    end
    local changed = #todo > 0
    for path in pairs(books) do
        if not seen[path] then
            books[path] = nil
            changed = true
        end
    end
    for i, item in ipairs(todo) do
        if progress and progress(i, #todo) == false then break end
        local ok, info = pcall(read, item[1])
        if not ok then
            info = { title = select(2, util.splitFilePathName(item[1])), authors = {} }
        end
        info.mtime, info.size = item[2], item[3]
        books[item[1]] = info
    end
    if changed then getStore():flush() end
    BookData.scanned = true
    return changed
end

function BookData.isEmpty()
    return next(getStore():readSetting("books", {})) == nil
end

-- Lists --------------------------------------------------------------------

-- "Title 5 (Collection)" -> "Title", 5
local function splitVolume(title)
    local text = toHalfWidth(title):gsub("%s*%([^()]*%)$", "")
    local stem, volume = text:match("^(.-)%s*(%d+)%s*$")
    if not stem then
        stem, volume = text:match("^(.-)%s*%((%d+)%)$")
    end
    if stem and stem ~= "" then
        return (stem:gsub("%s*第$", "")), tonumber(volume)
    end
    return text
end

local function getBooks()
    local books = {}
    for path, info in pairs(getStore():readSetting("books", {})) do
        table.insert(books, {
            file = path,
            title = info.title,
            title_key = sortKey(info.title_sort or info.title),
            authors = info.authors,
            series = info.series,
            volume = info.volume,
        })
    end
    -- Often, only some volumes have the name of their series: complete the others
    local known, stems = {}, {}
    for _, book in ipairs(books) do
        if book.series then known[sameKey(book.series)] = known[sameKey(book.series)] or book.series end
    end
    for _, book in ipairs(books) do
        if book.series then
            book.series = known[sameKey(book.series)]
        else
            local stem, volume = splitVolume(book.title)
            local key = sameKey(stem)
            if known[key] then
                book.series, book.volume = known[key], volume or 1
            elseif key ~= "" then
                key = key .. "\n" .. (book.authors[1] and book.authors[1][1] or "")
                stems[key] = stems[key] or { name = stem, volumes = {}, count = 0 }
                local group = stems[key]
                table.insert(group, book)
                if volume and not group.volumes[volume] then
                    group.volumes[volume] = true
                    group.count = group.count + 1
                end
                book.guess = volume
            end
        end
    end
    for _, group in pairs(stems) do
        if group.count >= 2 then
            for _, book in ipairs(group) do
                book.series, book.volume = group.name, book.guess or 1
            end
        end
    end
    return books
end

local function sortBooks(books, by_volume)
    local natsort = require("sort").natsort_cmp()
    table.sort(books, function(a, b)
        if by_volume then
            local x, y = a.series and sameKey(a.series) or a.title_key, b.series and sameKey(b.series) or b.title_key
            if x ~= y then return natsort(x, y) end
            if (a.volume or 0) ~= (b.volume or 0) then return (a.volume or 0) < (b.volume or 0) end
        end
        if a.title_key ~= b.title_key then return natsort(a.title_key, b.title_key) end
        return a.file < b.file
    end)
    return books
end

function BookData.getByTitle()
    return sortBooks(getBooks())
end

-- kind: "author" or "series". Returns an array of { name =, key =, books }, those
-- without author or series being the last one, without name.
function BookData.getGroups(kind)
    local groups, others = {}, {}
    local by_key = {}
    local function add(name, reading, book)
        local key = sameKey(name)
        local group = by_key[key]
        if not group then
            group = { name = name, key = key, sort = sortKey(reading or name) }
            by_key[key] = group
            table.insert(groups, group)
        elseif reading and not group.has_reading then
            group.sort = sortKey(reading)
        end
        group.has_reading = group.has_reading or reading ~= nil
        if group[#group] ~= book then table.insert(group, book) end
    end
    for _, book in ipairs(getBooks()) do
        if kind == "series" then
            if book.series then add(book.series, nil, book) else table.insert(others, book) end
        else
            for _, author in ipairs(book.authors) do add(author[1], author[2], book) end
            if not book.authors[1] then table.insert(others, book) end
        end
    end
    local natsort = require("sort").natsort_cmp()
    table.sort(groups, function(a, b)
        if a.sort ~= b.sort then return natsort(a.sort, b.sort) end
        return a.key < b.key
    end)
    if others[1] then
        others.key = ""
        table.insert(groups, others)
    end
    for _, group in ipairs(groups) do sortBooks(group, true) end
    return groups
end

return BookData
