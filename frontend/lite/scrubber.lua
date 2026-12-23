--[[--
A progress bar to drag: it shows the page that would be reached, and goes there when
the finger is lifted (rendering each page on the way would be too much for e-ink).
It follows the page turning direction of the book.
]]

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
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

function Scrubber:init()
    self.pages = self.ui.document:getPageCount()
    self.page = math.min(self.ui:getCurrentPage(), self.pages)
    local padding = Screen:scaleBySize(12)
    self.bar_width = self.width - 2 * padding
    self.label = TextWidget:new{
        text = self:getText(),
        face = Font:getFace("cfont", 18),
        max_width = self.bar_width,
    }
    self.bar = ProgressWidget:new{
        width = self.bar_width,
        height = Screen:scaleBySize(16),
        percentage = self.page / self.pages,
        invert_direction = self.ui.view:shouldInvertPageProgression(),
    }
    self[1] = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = padding,
        VerticalGroup:new{
            align = "center",
            self.label,
            VerticalSpan:new{ width = Screen:scaleBySize(6) },
            self.bar,
        },
    }
    self.dimen = self[1]:getSize()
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
end

function Scrubber:redraw()
    self.redraw_scheduled = false
    self.label:setText(self:getText())
    self.bar:setPercentage(self.page / self.pages)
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
    if pos then self:setPosition(pos.x) end
    if ges.ges ~= "pan" and ges.ges ~= "hold" and ges.ges ~= "hold_pan" then
        self:finish()
    end
    return true
end

function Scrubber:finish()
    self.active = false
    UIManager:unschedule(self.redraw_action)
    self:redraw()
    if self.done_callback then self.done_callback() end
    if self.page ~= self.ui:getCurrentPage() then
        self.ui.link:addCurrentLocationToStack()
        self.ui:handleEvent(Event:new("GotoPage", self.page))
    end
end

function Scrubber:onCloseWidget()
    UIManager:unschedule(self.redraw_action)
end

-- Take over a drag begun on the status bar
function Scrubber.showAtBottom(ui, x)
    local popup
    local scrubber = Scrubber:new{
        ui = ui,
        width = Screen:getWidth(),
        active = true,
        done_callback = function() UIManager:close(popup) end,
    }
    local sheet = VerticalGroup:new{
        LineWidget:new{
            background = Blitbuffer.COLOR_BLACK,
            dimen = Geom:new{ w = Screen:getWidth(), h = Screen:scaleBySize(1) },
        },
        scrubber,
    }
    local size = sheet:getSize()
    popup = BottomContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() },
        sheet,
    }
    local region = Geom:new{ x = 0, y = Screen:getHeight() - size.h, w = size.w, h = size.h }
    popup.onCloseWidget = function() UIManager:setDirty(nil, "ui", region) end
    scrubber.show_parent = popup
    UIManager:show(popup, "ui", region)
    scrubber:setPosition(x)
end

return Scrubber
