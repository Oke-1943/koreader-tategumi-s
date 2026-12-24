--[[--
Title of a book, below its cover in the grids of CoverBrowser.
]]

local BD = require("ui/bidi")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local util = require("util")
local Screen = Device.screen

local FONT_SIZE = 14
local LINES = 2

local Caption = InputContainer:extend{
    width = nil,
    height = nil,
    entry = nil, -- the one of the menu
    menu = nil,
    text = nil,
}

function Caption.isEnabled()
    return G_reader_settings:nilOrTrue("lite_cover_titles")
end

function Caption.setEnabled(value)
    G_reader_settings:saveSetting("lite_cover_titles", value)
end

local function makeText(text, width)
    return TextBoxWidget:new{
        text = text,
        face = Font:getFace("cfont", FONT_SIZE),
        width = width,
        alignment = "center",
        line_height = 0.1,
    }
end

-- Room to keep below each cover
function Caption.getHeight(needed)
    if not needed and not Caption.isEnabled() then return 0 end
    local sample = makeText("あ\nあ", Screen:scaleBySize(100))
    local height = sample:getSize().h
    sample:free(true)
    return height + Screen:scaleBySize(6)
end

-- Shortened in the middle when too long, as the volume number is at the end
local function fit(text, width)
    local function make(candidate)
        local widget = makeText(BD.auto(candidate), width)
        if #widget.vertical_string_list <= LINES then return widget end
        widget:free(true)
    end
    local widget = make(text)
    if widget then return widget end
    -- "Title 5 (Collection)"
    if not text:match("%(%d+%)$") then
        text = text:gsub("%s*%([^()]*%)%s*$", ""):gsub("%s*（[^（）]*）%s*$", "")
    end
    widget = text ~= "" and make(text)
    if widget then return widget end
    local volume = text:match("%s*%(?%d+%)?%s*$") or ""
    local chars = util.splitToChars(text:sub(1, #text - #volume))
    local low, high = 0, #chars -- longest beginning that fits
    while low < high do
        local middle = math.ceil((low + high) / 2)
        widget = make(table.concat(chars, "", 1, middle) .. "…" .. volume)
        if widget then
            widget:free(true)
            low = middle
        else
            high = middle - 1
        end
    end
    return makeText(BD.auto(table.concat(chars, "", 1, low) .. "…" .. volume), width)
end

function Caption:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = {
        TapSelect = { GestureRange:new{ ges = "tap", range = self.dimen } },
        HoldSelect = { GestureRange:new{ ges = "hold", range = self.dimen } },
    }
    self:setText(self.text)
end

-- Returns true if it changed
function Caption:setText(text)
    if self[1] then
        if text == self.text then return end
        self[1]:free()
    end
    self.text = text
    self[1] = fit(text or "", self.width)
    return true
end

function Caption:onTapSelect()
    self.menu:onMenuSelect(self.entry)
    return true
end

function Caption:onHoldSelect()
    self.menu:onMenuHold(self.entry)
    return true
end

return Caption
