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

return ImageBook
