--[[--
Title, authors and series of the books in some folders, for the library.

They are read from the files themselves (EPUB, as written by Calibre: including
the readings used for sorting), and kept in a file: only new or changed books are read.
The list that Calibre leaves on the devices it sends books to (metadata.calibre) comes
first: it is the only source for other formats, and has what was changed since in Calibre.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

local pump = require("lite/inputpump").pump

local BookData = {}

local FORMAT = 3 -- of what is kept: the books are read again when it changes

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

-- Order of Japanese dictionaries: voiced and small kana as the plain ones, and the long
-- mark as the vowel it stands for. The key itself decides between equal ones.
local plain_kana, vowels = {}, {}
for pair in ("がかぎきぐくげけごこざさじしずすぜせぞそだたぢちづつでてどとばはびひぶふべへぼほぱはぴひぷふぺへぽほ"
        .. "ぁあぃいぅうぇえぉおっつゃやゅゆょよゎわゔうゕかゖけ"):gmatch("......") do
    plain_kana[pair:sub(1, 3)] = pair:sub(4)
end
for vowel, row in pairs{ ["あ"] = "あかさたなはまやらわ", ["い"] = "いきしちにひみり", ["う"] = "うくすつぬふむゆる",
        ["え"] = "えけせてねへめれ", ["お"] = "おこそとのほもよろを" } do
    for kana in row:gmatch("...") do vowels[kana] = vowel end
end

local function rank(key)
    local previous
    local plain = key:gsub("[%z\1-\127\194-\244][\128-\191]*", function(char)
        if char == "ー" then
            char = vowels[previous] or char
        else
            char = plain_kana[char] or char
        end
        previous = char
        return char
    end)
    return plain .. "\1" .. key
end

local function sameKey(text)
    return (sortKey(text):gsub("%s", ""))
end

-- Reading files ------------------------------------------------------------

-- Calibre gives the readings of all the authors in one text
local function getReading(reading, i, count)
    if reading and count > 1 then
        local parts = util.splitToArray(reading, " & ")
        reading = #parts == count and parts[i] or reading
    end
    return reading or nil
end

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
    -- Illustrators, translators... may be there as well
    local function getRole(attributes)
        local author_id = attributes:match("%sid=[\"']([^\"']+)")
        return attributes:match("role=[\"']([^\"']+)") or author_id and refined[author_id] and refined[author_id].role
    end
    local has_author = false
    for attributes in metadata:gmatch("<dc:creator([^>]*)>") do
        has_author = has_author or getRole(attributes) == "aut"
    end
    local file_as = {}
    for attributes, name in metadata:gmatch("<dc:creator([^>]*)>([^<]*)") do
        name = clean(name)
        if has_author and (getRole(attributes) or "aut") ~= "aut" then name = nil end
        if name then
            local author_id = attributes:match("%sid=[\"']([^\"']+)")
            table.insert(info.authors, name)
            table.insert(file_as, clean(attributes:match("file%-as=\"([^\"]*)\"")
                or author_id and refined[author_id] and refined[author_id]["file-as"]) or false)
        end
    end
    for i, name in ipairs(info.authors) do
        info.authors[i] = { name, getReading(file_as[i], i, #info.authors) }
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

-- Lists left by Calibre ----------------------------------------------------

-- In one of the folders above the books, usually the top one of the storage
local function findCalibreLists()
    local lists, seen, stamp = {}, {}, ""
    local function try(dir)
        for _, name in ipairs{ "metadata.calibre", ".metadata.calibre" } do
            local path = dir .. "/" .. name
            local attr = not seen[path] and lfs.attributes(path)
            seen[path] = true
            if attr and attr.mode == "file" and attr.size > 0 then
                table.insert(lists, { path = path, dir = dir, mtime = attr.modification })
                stamp = ("%s%s:%d:%d\n"):format(stamp, path, attr.modification, attr.size)
            end
        end
    end
    for _, folder in ipairs(BookData.getFolders()) do
        local dir = folder:gsub("/+$", "")
        while dir ~= "" do
            try(dir)
            try(dir .. "/Document")
            try(dir .. "/Documents")
            dir = dir:match("^(.*)/[^/]*$") or ""
        end
    end
    return lists, stamp
end

-- load_calibre() reads these lists without the images they may have in them, but
-- leaves out the readings of the titles and authors
local function loadReadings(path)
    local rapidjson = require("rapidjson")
    local readings, lpath, reading, title = {}, nil, nil, nil
    local function value(line, key)
        local text = line:match('^%s*"' .. key .. '": (".*"),?%s*$')
        return text and rapidjson.decode(text)
    end
    for line in io.lines(path) do
        if line:match("^%s?%s?{") then
            lpath, reading, title = nil, nil, nil
        elseif #line < 4096 then
            lpath = value(line, "lpath") or lpath
            reading = value(line, "author_sort") or reading
            title = value(line, "title_sort") or title
            if lpath and (reading or title) then readings[lpath] = { authors = reading, title = title } end
        end
    end
    return readings
end

local function loadCalibreLists(lists)
    local by_path = {}
    local rapidjson = require("rapidjson")
    for _, list in ipairs(lists) do
        local ok, books = pcall(rapidjson.load_calibre, list.path)
        local has_readings, readings = pcall(loadReadings, list.path)
        for _, book in ipairs(ok and type(books) == "table" and books or {}) do
            if type(book.lpath) == "string" then
                local info = { authors = {}, list_mtime = list.mtime }
                info.from_calibre = type(book.uuid) == "string"
                info.title = type(book.title) == "string" and clean(book.title) or nil
                info.series = type(book.series) == "string" and clean(book.series) or nil
                info.volume = info.series and tonumber(book.series_index) or nil
                local authors = type(book.authors) == "table" and book.authors or {}
                local known = has_readings and readings[book.lpath] or {}
                local reading = clean(known.authors)
                info.title_sort = clean(known.title)
                for i, name in ipairs(authors) do
                    name = type(name) == "string" and clean(name)
                    if name and name ~= "Unknown" and name ~= "不明" then
                        table.insert(info.authors, { name, getReading(reading, i, #authors) })
                    end
                end
                if info.authors[1] or info.series or info.title_sort then
                    -- Relative to the storage, even if the list is in a folder of it
                    local lpath = "/" .. book.lpath:gsub("^/+", "")
                    by_path[list.dir .. lpath] = info
                    local parent = list.dir:match("^(.*)/Documents?$")
                    if parent then by_path[parent .. lpath] = info end
                end
            end
        end
    end
    return by_path
end

local function read(file, mtime, listed)
    local dir, name = util.splitFilePathName(file)
    local base, ext = util.splitFileNameSuffix(name)
    ext = ext:lower()
    local info
    if ext:match("epub") then
        info = readZipped(file, true)
        local other = listed[file]
        if other and other.from_calibre and other.title and other.authors[1]
                and mtime <= other.list_mtime + 60 then -- (not replaced since by other means)
            info, other = other, info
        end
        info = info or other
        if info and other then
            -- Readings that only one of them has. Those of Calibre may be more recent
            local function hasReading(book) return book.title_sort and book.title_sort ~= book.title end
            if hasReading(other) and not (info.from_calibre and hasReading(info)) then
                info.title_sort = other.title_sort
            end
            for i, author in ipairs(info.authors) do
                local same = other.authors[i]
                if same and same[1] == author[1] then
                    author[2] = info.from_calibre and author[2] or same[2] or author[2]
                end
            end
        end
    else
        -- Calibre keeps the metadata next to the book; the same book may also be there as EPUB
        local sidecar = util.readFromFile(dir .. "metadata.opf")
        info = sidecar and parseOpf(sidecar)
            or listed[file]
            or ext == "cbz" and readZipped(file, false)
            or lfs.attributes(dir .. base .. ".epub", "mode") == "file" and readZipped(dir .. base .. ".epub", true)
    end
    info = info or { authors = {} }
    info.from_calibre, info.list_mtime = nil, nil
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

function BookData.isBook(name)
    local ext = name:lower():match("%.(%w+)$")
    return extensions[ext] == true and name:sub(1, 1) ~= "."
end

-- The cover kept by CoverBrowser is the one of the previous file
local function forgetCover(path)
    local ok, BookInfoManager = pcall(require, "bookinfomanager")
    if ok then pcall(BookInfoManager.deleteBookInfo, BookInfoManager, path) end
end

-- Quick look at the files, without reading them
function BookData.hasChanged()
    if getStore():readSetting("format") ~= FORMAT
            or select(2, findCalibreLists()) ~= getStore():readSetting("calibre_lists", "") then
        return true
    end
    local books = getStore():readSetting("books", {})
    local seen, count, changed = {}, 0, false
    for _, folder in ipairs(BookData.getFolders()) do
        util.findFiles(folder, function(path, name, attr)
            if changed or not BookData.isBook(name) or path:find("%.sdr/") or seen[path] then return end
            seen[path] = true
            count = count + 1
            local book = books[path]
            changed = not book or book.mtime ~= attr.modification or book.size ~= attr.size
        end)
    end
    return changed or count ~= util.tableSize(books)
end

-- progress(done, total) may return false to stop. all: read again what is known, too.
-- Returns true if anything changed.
function BookData.scan(progress, all)
    if all or getStore():readSetting("format") ~= FORMAT then
        all = true
        getStore():saveSetting("format", FORMAT)
    end
    local previous = getStore():readSetting("books", {})
    local books = all and {} or previous
    getStore():saveSetting("books", books)
    local seen, todo = {}, {}
    local lists, stamp = findCalibreLists()
    local lists_changed = stamp ~= getStore():readSetting("calibre_lists", "")
    for _, folder in ipairs(BookData.getFolders()) do
        util.findFiles(folder, function(path, name, attr)
            pump()
            if not BookData.isBook(name) or path:find("%.sdr/") or seen[path] then return end
            seen[path] = true
            local book = previous[path]
            local file_changed = book and (book.mtime ~= attr.modification or book.size ~= attr.size)
            if file_changed then forgetCover(path) end
            if all or not book or file_changed or lists_changed then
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
    local listed = changed and lists[1] and loadCalibreLists(lists) or {}
    local complete = true
    for i, item in ipairs(todo) do
        if progress and progress(i, #todo) == false then
            complete = false
            break
        end
        pump()
        local ok, info = pcall(read, item[1], item[2], listed)
        if not ok then
            info = { title = select(2, util.splitFilePathName(item[1])), authors = {} }
        end
        info.mtime, info.size = item[2], item[3]
        books[item[1]] = info
    end
    if not complete and all then -- keep what was not read again
        for path in pairs(seen) do books[path] = books[path] or previous[path] end
    end
    if complete and lists_changed then
        getStore():saveSetting("calibre_lists", stamp)
        changed = true
    end
    if changed then getStore():flush() end
    BookData.scanned = true
    return changed
end

function BookData.isEmpty()
    return next(getStore():readSetting("books", {})) == nil
end

-- Lists --------------------------------------------------------------------

local kanji_digits = { ["一"] = 1, ["二"] = 2, ["三"] = 3, ["四"] = 4, ["五"] = 5,
    ["六"] = 6, ["七"] = 7, ["八"] = 8, ["九"] = 9, ["十"] = 10 }
local parts_of_set = { ["上"] = 1, ["中"] = 2, ["下"] = 3 }

-- Remove suffix from text. Returns the text, and whether it was there
local function cut(text, suffix)
    if #text >= #suffix and text:sub(-#suffix) == suffix then
        return (text:sub(1, -#suffix - 1):gsub("%s+$", "")), true
    end
    return text, false
end

-- The volume number at the end of text. Returns what is before it, and the number
local function cutNumber(text)
    local has_kan, has_dai, number
    text, has_kan = cut(text, "巻")
    local stem, digits = text:match("^(.-)(%d+%.?%d*)$")
    if stem then
        number = tonumber(digits)
    else
        local mark, code = text:match("\226([\133\145])([\160-\191])$")
        code = code and code:byte() - 159
        if mark == "\145" and code <= 20 or mark == "\133" and code <= 12 then -- ①, Ⅰ
            stem, number = text:sub(1, -4), code
        elseif parts_of_set[text:sub(-3)] and (has_kan or #text == 3 or text:sub(-4, -4) == " ") then
            stem, number = text:sub(1, -4), parts_of_set[text:sub(-3)]
        else
            -- Up to 99, and only as 第二巻, 二巻 or 第二
            local rest, value, unit = text, 0, 1
            while kanji_digits[rest:sub(-3)] do
                local digit = kanji_digits[rest:sub(-3)]
                rest = rest:sub(1, -4)
                if digit == 10 then
                    unit = 10
                    if not kanji_digits[rest:sub(-3)] then value = value + 10 end
                else
                    value = value + digit * unit
                end
            end
            if value == 0 or not has_kan and rest:sub(-3) ~= "第" then return end
            stem, number = rest, value
        end
    end
    stem = stem:gsub("%s+$", "")
    -- All the volumes in one book
    if select(2, cut(stem, "全")) or stem:match("%d%s*[%-~]$") or stem:match("%d%s*〜$") then return end
    stem, has_dai = cut(stem, "第")
    if not has_dai then stem = stem:gsub("%s*[Vv][Oo][Ll]%.?$", ""):gsub("%s*#$", "") end
    return stem, number
end

-- "Title 5 (Collection)" -> { "Title" }, 5
-- Without number, all that may be the title: "Title (Collection)" -> { "Title (Collection)", "Title" }
local function splitVolume(title)
    local text = toHalfWidth(title):gsub("【", "["):gsub("】", "]"):gsub("〔", "["):gsub("〕", "]")
    text = text:gsub("%s+$", "")
    local candidates = {}
    while text ~= "" do
        table.insert(candidates, text)
        local stem, number = cutNumber(text)
        if stem and stem ~= "" then return { stem }, number end
        local before, inner = text:match("^(.-)%s*[%(%[]([^%(%)%[%]]*)[%)%]]$")
        if not before then break end
        stem, number = cutNumber(inner)
        if stem == "" and before ~= "" then return { before }, number end
        text = before
    end
    return candidates
end

local function getBooks()
    local books = {}
    for path, info in pairs(getStore():readSetting("books", {})) do
        table.insert(books, {
            file = path,
            title = info.title,
            title_key = rank(sortKey(info.title_sort or info.title)),
            title_sort = info.title_sort,
            authors = info.authors,
            series = info.series,
            volume = info.volume,
        })
    end
    table.sort(books, function(a, b) return a.file < b.file end)

    local known = {} -- series
    local numbered, plain = {}, {} -- titles of the books with and without volume number
    for _, book in ipairs(books) do
        if book.series then known[sameKey(book.series)] = known[sameKey(book.series)] or book.series end
        book.stems, book.number = splitVolume(book.title)
        if book.number then
            numbered[sameKey(book.stems[1])] = true
        elseif book.stems[1] then
            plain[sameKey(book.stems[1])] = true
        end
    end

    -- Find the title that the volumes of a book have in common
    local groups = {}
    for _, book in ipairs(books) do
        local index, stem
        if book.number then
            index = 1
        else
            for i, candidate in ipairs(book.stems) do
                local key = sameKey(candidate)
                if key ~= "" and (numbered[key] or known[key]) then
                    index = i
                    break
                end
            end
            -- "Title 2 Subtitle", when there is "Title" or "Title 3"
            local text = not index and book.stems[1] or ""
            for position, digits in text:gmatch("()(%d+)") do
                local before = cut(text:sub(1, position - 1):gsub("%s+$", ""), "第")
                local key = sameKey(before)
                if key ~= "" and (numbered[key] or known[key] or plain[key]) then
                    stem, book.number = before, tonumber(digits)
                    break
                end
            end
        end
        stem = stem or book.stems[index or #book.stems] or book.title
        book.stem_key = sameKey(stem)
        if book.series then
            local key = sameKey(book.series)
            book.series = known[key]
            -- "Series Subtitle"
            if key ~= "" and sameKey(book.title):sub(1, #key) == key then book.stem_key = key end
        elseif known[book.stem_key] then
            book.series, book.volume = known[book.stem_key], book.number or 1
        elseif book.stem_key ~= "" then
            -- Often, the books have no series at all
            local key = book.stem_key .. "\n" .. (book.authors[1] and book.authors[1][1] or "")
            groups[key] = groups[key] or { name = stem, volumes = {}, count = 0 }
            local group = groups[key]
            table.insert(group, book)
            if not group.volumes[book.number or 1] then
                group.volumes[book.number or 1] = true
                group.count = group.count + 1
            end
        end
        -- A book without number is the first one
        book.number = book.number or 1
        book.volume = book.series and book.volume or book.number
    end
    for _, group in pairs(groups) do
        if group.count >= 2 then
            for _, book in ipairs(group) do book.series = group.name end
        end
    end

    -- All the volumes go where the reading of one of them says
    local readings = {}
    for _, book in ipairs(books) do
        if book.title_sort and sameKey(book.title_sort) ~= sameKey(book.title) then
            local stems = splitVolume(book.title_sort)
            local reading = sortKey(stems[#stems] or book.title_sort)
            local other = readings[book.stem_key]
            if not other or reading < other then readings[book.stem_key] = reading end
        end
    end
    for _, book in ipairs(books) do
        book.stem_sort = rank(readings[book.stem_key] or book.stem_key)
        local series_key = book.series and sameKey(book.series)
        book.series_sort = series_key and rank(readings[series_key] or series_key)
    end
    return books
end

local function sortBooks(books, by_series)
    local natsort = require("sort").natsort_cmp()
    table.sort(books, function(a, b)
        local x, y = a.stem_sort, b.stem_sort
        if by_series then x, y = a.series_sort or x, b.series_sort or y end
        if x ~= y then return natsort(x, y) end
        if a.volume ~= b.volume then return a.volume < b.volume end
        if a.number ~= b.number then return a.number < b.number end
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
            group = { name = name, key = key, sort = rank(sortKey(reading or name)) }
            by_key[key] = group
            table.insert(groups, group)
        elseif reading and not group.has_reading then
            group.sort = rank(sortKey(reading))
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
