--[[--
Reader module of this fork: writing direction, default comic direction, and
reopening a finished book at its cover.
]]

local BD = require("ui/bidi")
local CreDocument = require("document/credocument")
local Event = require("ui/event")
local EventListener = require("ui/widget/eventlistener")
local Fonts = require("lite/fonts")
local FullImage = require("lite/fullimage")
local ImageBook = require("lite/imagebook")
local LineSpace = require("lite/linespace")
local Ruby = require("lite/ruby")
local Spread = require("lite/spread")

local ReaderLite = EventListener:extend{
    -- Set by ReaderUI:reloadDocument(): the document is reloaded (after a style
    -- change...), and not opened by the user: the position has to be kept.
    is_reload = false, -- static class member
}

local HORIZONTAL_CSS = "html, body, body * { writing-mode: horizontal-tb !important; }"

local comic_extensions = { cbz = true, cbr = true, cbt = true, cb7 = true }

function ReaderLite:isComic()
    local ext = self.document.file:match("%.(%w+)$")
    return ext ~= nil and comic_extensions[ext:lower()] == true
end

-- CSS appended by ReaderTypeset after the style tweaks
function ReaderLite:getCss()
    if self.is_image_book then return ImageBook.css end
    -- epub.css indents paragraphs: leave that to the book, whose own styles come after
    local css = "p { text-indent: 0; }\n" .. Ruby.getCss(self.document.configurable.line_spacing)
    if self.horizontal then
        css = css .. "\n" .. HORIZONTAL_CSS
    end
    css = css .. "\n" .. LineSpace.getCss(self.line_heights, self.document.configurable.line_spacing)
    css = css .. "\n" .. ImageBook.getImagePagesCss(self.image_pages)
    return css
end

-- Sent before ReadSettings: forget the position before any module reads it.
function ReaderLite:onDocSettingsLoad(config)
    if config:hasNot("lite_image_book") then
        config:saveSetting("lite_image_book", ImageBook.detect(self.document.file))
    end
    self.is_image_book = config:isTrue("lite_image_book")
    if config:hasNot("lite_images") then
        config:saveSetting("lite_images", ImageBook.findImagePages(self.document.file))
    end
    self.image_pages = config:readSetting("lite_images") or {}
    if config:hasNot("lite_line_heights") then
        config:saveSetting("lite_line_heights", LineSpace.read(self.document.file))
    end
    self.line_heights = config:readSetting("lite_line_heights")
    self.horizontal = config:isTrue("lite_horizontal")
    -- Comics use the whole screen, unless asked otherwise
    if self:isComic() or self.is_image_book then
        local footer = self.view.footer
        footer:applyFooterMode(G_reader_settings:isTrue("lite_comic_bar")
            and footer.mode_list.page_progress or footer.mode_list.off)
    end
    local is_reload = ReaderLite.is_reload
    ReaderLite.is_reload = false
    if config:isTrue("lite_finished") and not is_reload then
        config:delSetting("last_xpointer")
        config:delSetting("last_percent")
        config:delSetting("last_page")
        config:delSetting("page_positions")
        config:delSetting("lite_finished")
    end
end

-- Is the last page (of the main flow) on screen?
function ReaderLite:isAtEnd()
    local page = self.ui:getCurrentPage()
    local count = self.document:getPageCount()
    -- The count is outdated for a moment after a layout change
    if not page or page > count then return false end
    if self.ui.rolling and self.document:getVisiblePageCount() > 1 then
        page = page + 1
    elseif self.ui.paging then
        page = select(2, Spread.getPages(self.ui, page)) or page
    end
    -- (getNextPage() may rely on a page count from before the last layout)
    return page >= count
        or self.document:hasNonLinearFlows() and self.document:getNextPage(page) == 0
end

function ReaderLite:onSaveSettings()
    if self.ui.document then -- (when closing, this is called after onCloseDocument())
        self.at_end = self:isAtEnd()
    end
    self.ui.doc_settings:saveSetting("lite_finished", self.at_end or nil)
end

function ReaderLite:onCloseDocument()
    FullImage.free()
    self.at_end = self:isAtEnd()
    require("lite/quicklayout").onClose(self.ui)
end

-- (Registered after ReaderAutoDirection)
function ReaderLite:onReadSettings(config)
    -- Comics without direction metadata: Japanese UI, so assume right to left
    if (self:isComic() or self.is_image_book) and config:hasNot("lite_comic_direction_done") then
        config:makeTrue("lite_comic_direction_done")
        if config:readSetting("direction_auto_detected") == "none"
                and not config:isTrue("page_direction_user_override")
                and G_reader_settings:readSetting("language") == "ja" then
            self.view.inverse_reading_order = not BD.mirroredUILayout()
            self.view:refreshPageTurnInput()
            self.view:syncProgressBarDirection()
        end
    end
end

-- The document is loaded (so its language is known), but not laid out yet
function ReaderLite:onPreRenderDocument(config)
    local language = self.document:getProps().language
    self.is_japanese = type(language) == "string" and language:lower():match("^ja") ~= nil
    if self.is_japanese and (not config:readSetting("font_face")
            or config:readSetting("font_face") == (G_reader_settings:readSetting("cre_font") or self.document.default_font)) then
        local face = G_reader_settings:readSetting("lite_font_ja")
            or Fonts.findJapanese(CreDocument:engineInit().getFontFaces())
        if face then
            self.ui.font.font_face = face
            self.document:setFontFace(face)
        end
    end
end

-- Ruby and vertical writing are pointless in other languages
function ReaderLite:mayBeCJK()
    local language = self.document:getProps().language
    if type(language) ~= "string" or language == "" then return true end
    language = language:lower()
    return language:match("^ja") ~= nil or language:match("^zh") ~= nil or language:match("^und") ~= nil
        or self:getDirection() ~= "auto"
end

function ReaderLite:getFontName(face)
    local cre = CreDocument:engineInit()
    local file, index = cre.getFontFaceFilenameAndFaceIndex(face)
    return file and index and require("fontlist"):getLocalizedFontName(file, index) or face
end

-- A plain list; only fonts able to display it for a Japanese book
function ReaderLite:showFontList()
    local FontList = require("fontlist")
    local Menu = require("ui/widget/menu")
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local tr = require("lite/tr")
    local cre = CreDocument:engineInit()
    local list
    local items = {}
    for _, face in ipairs(cre.getFontFaces()) do
        local file, index = cre.getFontFaceFilenameAndFaceIndex(face)
        local info = file and index and FontList:getFaceInfo(file, index)
        if not self.is_japanese or (info and Fonts.isJapanese(info, face)) then
            table.insert(items, {
                text = self:getFontName(face),
                mandatory = face == self.ui.font.font_face and "✓" or nil,
                callback = function()
                    G_reader_settings:saveSetting(self.is_japanese and "lite_font_ja" or "cre_font", face)
                    self.ui:handleEvent(Event:new("SetFont", face))
                end,
            })
        end
    end
    list = Menu:new{
        title = tr("Font", "書体"),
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

-- Back to the list it was opened from
function ReaderLite:closeBook()
    local file = self.document.file
    self.ui:onClose()
    self.ui:showFileManager(file)
end

-- "auto", "vertical" or "horizontal"
function ReaderLite:getDirection()
    if self.horizontal then return "horizontal" end
    return self.ui.typeset.vertical_reading and "vertical" or "auto"
end

function ReaderLite:setDirection(direction)
    local config = self.ui.doc_settings
    config:saveSetting("lite_horizontal", direction == "horizontal" or nil)
    self.ui.typeset.vertical_reading = direction == "vertical"
    config:saveSetting("vertical_reading", direction == "vertical" or nil)
    -- Vertical documents get their page order from ReaderRolling
    self.view.inverse_reading_order = BD.mirroredUILayout()
    self.view.inverse_reading_order_forced = false
    if direction == "auto" and config:readSetting("direction_auto_detected") == "rtl" then
        self.view.inverse_reading_order = not BD.mirroredUILayout()
    end
    self.ui:reloadDocument()
end

return ReaderLite
