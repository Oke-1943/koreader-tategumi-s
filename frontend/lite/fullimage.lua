--[[--
EPUB pages with nothing but one image: draw it over the whole screen.

crengine keeps the page margins and the room of the status bar around images.
]]

local Blitbuffer = require("ffi/blitbuffer")
local RenderImage = require("ui/renderimage")
local Screen = require("device").screen
local logger = require("logger")

local FullImage = {}

local MAX_SCALE = 4 -- leave icons small

local cache = {} -- the last image, scaled

function FullImage.free()
    if cache.bb then cache.bb:free() end
    cache = {}
end

local function load(document, path, width, height)
    local key = table.concat({ document.file, path, width, height, tostring(document.render_color) }, "\n")
    if cache.key == key then return cache.bb end
    FullImage.free()
    cache.key = key -- (also remembers failures)
    local content = document:getDocumentFileContent(path)
    local image = content and RenderImage:renderImageData(content, #content)
    if not image then
        logger.warn("FullImage: cannot show", path)
        return
    end
    local scale = math.min(width / image:getWidth(), height / image:getHeight(), MAX_SCALE)
    image = RenderImage:scaleBlitBuffer(image,
        math.min(width, math.floor(image:getWidth() * scale + 0.5)),
        math.min(height, math.floor(image:getHeight() * scale + 0.5)))
    if not document.render_color and image:isRGB() then
        local gray = Blitbuffer.new(image:getWidth(), image:getHeight(), Blitbuffer.TYPE_BB8)
        gray:blitFrom(image)
        image:free()
        image = gray
    end
    cache.bb = image
    return image
end

-- Path of the image in the book, if the current page only shows one
function FullImage.getPath(ui)
    local images = ui.rolling and ui.lite and ui.lite.image_pages
    if not images or not next(images) or ui.view.view_mode ~= "page"
            or ui.document:getVisiblePageCount() > 1 then
        return
    end
    local fragment = (ui.document:getXPointer() or ""):match("DocFragment%[(%d+)%]")
    return fragment and images[tonumber(fragment)]
end

-- Returns true if the page has been covered, status bar included
function FullImage.paint(ui, bb, x, y)
    local path = FullImage.getPath(ui)
    if not path then return end
    local view = ui.view
    -- Comics have their own setting for the status bar
    local keep_bar = ui.lite.is_image_book and view.footer_visible
    local width = Screen:getWidth()
    local height = Screen:getHeight() - (keep_bar and view.footer:getHeight() or 0)
    local image = load(ui.document, path, width, height)
    if not image then return end
    bb:paintRect(x, y, width, height, Blitbuffer.COLOR_WHITE)
    local w, h = image:getWidth(), image:getHeight()
    local left, top = x + math.floor((width - w) / 2), y + math.floor((height - h) / 2)
    if Screen.sw_dithering then
        bb:ditherblitFrom(image, left, top, 0, 0, w, h)
    else
        bb:blitFrom(image, left, top, 0, 0, w, h)
    end
    if Screen.night_mode and ui.document._nightmode_images then
        bb:invertRect(left, top, w, h) -- the screen is inverted: keep the colors
    end
    return not keep_bar
end

return FullImage
