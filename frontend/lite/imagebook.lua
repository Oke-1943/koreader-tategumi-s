--[[--
EPUB comics: books where each HTML file only shows one image.

Their fixed layout (absolute positions, sizes in pixels) is meant for a browser
window of one given size. Show each image on its own page, as large as possible.
]]

local ImageBook = {}

ImageBook.css = [[
html, body, body * {
    writing-mode: horizontal-tb !important;
    position: static !important;
    margin: 0 !important; padding: 0 !important; text-indent: 0 !important;
    width: auto !important; height: auto !important;
}
body { page-break-before: always !important; text-align: center !important; }
img, image { width: 100% !important; }
]]

ImageBook.page_css = [[
@ { page-break-before: always !important; page-break-after: always !important; }
@ body, @ body * { margin: 0 !important; padding: 0 !important; text-indent: 0 !important; }
@ img, @ svg, @ image { width: 100% !important; height: 100% !important; max-width: none !important; max-height: none !important; }
]]

local images = { jpg = true, jpeg = true, png = true, gif = true, webp = true, bmp = true }
local pages = { html = true, xhtml = true, htm = true }

-- Only looks at the file list of the archive
function ImageBook.detect(file)
    if not file:lower():match("%.epub3?$") then return false end
    local reader = require("ffi/archiver").Reader:new()
    if not reader:open(file) then return false end
    local page_count, page_size, image_count = 0, 0, 0
    for entry in reader:iterate() do
        local ext = entry.mode == "file" and entry.path:lower():match("%.(%w+)$")
        if images[ext] then
            image_count = image_count + 1
        elseif pages[ext] then
            page_count = page_count + 1
            page_size = page_size + (entry.size or 0)
        end
    end
    reader:close()
    return page_count >= 8 and image_count >= page_count * 0.8 and page_size / page_count < 2500
end

-- Path of a file from another one's folder
local function resolve(dir, href)
    local path = dir .. href:gsub("[#?].*$", ""):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
    local count
    repeat
        path, count = path:gsub("[^/]+/%.%./", "", 1)
    until count == 0
    return (path:gsub("%./", ""))
end

-- Pages with nothing but one image: { [position in the reading order] = image path }.
-- The position (from 1) is also the one of the DocFragment made by crengine.
function ImageBook.findImagePages(file)
    local found = {}
    if not file:lower():match("%.epub3?$") then return found end
    local reader = require("ffi/archiver").Reader:new()
    if not reader:open(file) then return found end
    local opf_path
    local sizes = {}
    for entry in reader:iterate() do
        if entry.mode == "file" then
            sizes[entry.path] = entry.size
            if entry.path:match("%.opf$") then opf_path = opf_path or entry.path end
        end
    end
    local opf = opf_path and reader:extractToMemory(opf_path)
    if opf then
        local dir = opf_path:match("^(.*/)") or ""
        local hrefs = {}
        for item in opf:gmatch("<[%w:]*item%s[^>]*>") do
            local id, href = item:match("%sid=[\"']([^\"']+)"), item:match("%shref=[\"']([^\"']+)")
            if id and href then
                hrefs[id] = resolve(dir, href)
            end
        end
        local index = 0
        for idref in opf:gmatch("<[%w:]*itemref%s[^>]-idref=[\"']([^\"']+)") do
            local path = hrefs[idref]
            if path and sizes[path] then
                if sizes[path] < 4000 then -- (not worth reading the others)
                    local body = (reader:extractToMemory(path) or ""):match("<body.*</body>") or ""
                    local _, count = body:gsub("<[%w:]*ima?ge?[%s/]", "")
                    local text = body:gsub("<!%-%-.-%-%->", ""):gsub("<title.-</title>", ""):gsub("<[^>]*>", ""):gsub("&#?%w+;", "")
                    if count == 1 and not text:find("%S") then
                        local src = body:match("<[%w:]*ima?ge?%s[^>]-src%s*=%s*[\"']([^\"']+)")
                            or body:match("<[%w:]*ima?ge?%s[^>]-href%s*=%s*[\"']([^\"']+)")
                        local image = src and resolve(path:match("^(.*/)") or "", src)
                        found[index + 1] = image and sizes[image] and image or false
                    end
                end
                index = index + 1
            end
        end
    end
    reader:close()
    return found
end

-- Give each of these pages a screen of its own, filled by the image
function ImageBook.getImagePagesCss(image_pages)
    local css = {}
    for position in pairs(image_pages) do
        local fragment = ('DocFragment[id="_doc_fragment_%d"]'):format(position - 1)
        table.insert(css, (ImageBook.page_css:gsub("@", fragment)))
    end
    return table.concat(css, "\n")
end

return ImageBook
