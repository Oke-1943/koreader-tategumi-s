--[[--
A progress bar to drag: it shows the page that would be reached, and goes there when
the finger is lifted (rendering each page on the way would be too much for e-ink).
It follows the page turning direction of the book.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local ProgressWidget = require("ui/widget/progresswidget")
local Screen = require("device").screen
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local BD = require("ui/bidi")

local Scrubber = InputContainer:extend{
    ui = nil, -- ReaderUI
    width = nil,
    show_parent = nil,
    active = false, -- being dragged
    done_callback = nil, -- called after a drag
    redraw_delay = 0.12, -- seconds
}

local gestures = { "tap", "pan", "pan_release", "swipe", "multiswipe", "hold", "hold_pan", "hold_release" }

function Scrubber:setUp()
    self.pages = self.ui.document:getPageCount()
    self.page = math.min(self.ui:getCurrentPage(), self.pages)
    self.invert_direction = self.ui.view:shouldInvertPageProgression()
end

function Scrubber:getPercentage()
    return self.page / self.pages
end

function Scrubber:init()
    self:setUp()
    local padding = Screen:scaleBySize(12)
    self.bar_width = self.width - 2 * padding
    self.label = TextWidget:new{
        text = self:getText(),
        face = Font:getFace("cfont", 18),
        max_width = self.bar_width,
    }
    self.bar = ProgressWidget:new{
        width = self.bar_width,
        height = Screen:scaleBySize(20),
        percentage = self:getPercentage(),
        invert_direction = self.invert_direction,
    }
    self[1] = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = padding,
        -- What is around the bar belongs to it, so that a finger missing it by a
        -- little does not press something else
        padding_top = Screen:scaleBySize(14),
        padding_bottom = Screen:scaleBySize(28),
        VerticalGroup:new{
            align = "center",
            self.label,
            VerticalSpan:new{ width = Screen:scaleBySize(12) },
            self.bar,
        },
    }
    self.dimen = self[1]:getSize()
    self.preview_action = function() self:preview() end
    self.redraw_action = function() self:redraw() end
    -- The whole screen: a drag may leave the bar
    local screen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    for _, ges in ipairs(gestures) do
        self.ges_events["Scrub_" .. ges] = { GestureRange:new{ ges = ges, range = screen }, event = "Scrub" }
    end
end

function Scrubber:getText()
    local text = ("%d / %d"):format(self.page, self.pages)
    local title = self.ui.toc:getTocTitleByPage(self.page)
    return title and title ~= "" and text .. "　" .. BD.auto(title) or text
end

function Scrubber:setPosition(x)
    local ratio = (x - (Screen:getWidth() - self.bar_width) / 2) / self.bar_width
    ratio = math.max(0, math.min(ratio, 1))
    if self.bar.invert_direction ~= BD.mirroredUILayout() then
        ratio = 1 - ratio
    end
    local page = math.floor(ratio * (self.pages - 1) + 1.5)
    if page == self.page then return end
    self.page = page
    if not self.redraw_scheduled then
        self.redraw_scheduled = true
        UIManager:scheduleIn(self.redraw_delay, self.redraw_action)
    end
    -- Show the page once the finger rests, rather than all those it goes over
    UIManager:unschedule(self.preview_action)
    UIManager:scheduleIn(0.4, self.preview_action)
end

-- The finger rests
function Scrubber:preview()
    self:goToPage()
end

function Scrubber:goToPage()
    if self.page == self.ui:getCurrentPage() then return end
    if not self.left_origin then -- (once for each drag)
        self.left_origin = true
        self.ui.link:addCurrentLocationToStack()
    end
    self.ui:handleEvent(Event:new("GotoPage", self.page))
end

function Scrubber:redraw()
    self.redraw_scheduled = false
    self.label:setText(self:getText())
    self.bar:setPercentage(self:getPercentage())
    UIManager:setDirty(self.show_parent, function() return "ui", self[1].dimen end)
end

function Scrubber:onScrub(_, ges)
    if not self.active then
        local start = ges.start_pos or ges.pos
        if ges.ges == "pan_release" or ges.ges == "hold_release"
                or not self[1].dimen or not self[1].dimen:contains(start) then
            return
        end
        if (ges.ges == "pan" or ges.ges == "swipe")
                and (ges.direction == "north" or ges.direction == "south") then
            return
        end
        self.active = true
    end
    local pos = ges.end_pos or ges.pos -- (a swipe tells where it began)
    if ges.ges ~= "hold" and ges.ges ~= "hold_release" then
        self.moved = true
    end
    if pos and self.moved then self:setPosition(pos.x) end
    if ges.ges ~= "pan" and ges.ges ~= "hold" and ges.ges ~= "hold_pan" then
        self:finish()
    end
    return true
end

function Scrubber:finish()
    self.active = false
    self.moved = false
    UIManager:unschedule(self.redraw_action)
    UIManager:unschedule(self.preview_action)
    self:redraw()
    if self.done_callback then self.done_callback() end
    self:goToPage()
    self.left_origin = nil
end

function Scrubber:onCloseWidget()
    UIManager:unschedule(self.redraw_action)
    UIManager:unschedule(self.preview_action)
end

return Scrubber
