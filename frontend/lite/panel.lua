--[[--
The single settings panel of this fork: a sheet at the bottom of the screen, that
leaves the text visible above it while settings are changed.

`rows_func` returns an array of rows, each being one of:
    { step = "Label", get = func, dec = func|nil, inc = func|nil, tap = func|nil }
      (with first = { "Text", func } and last = { "Text", func }: buttons on both ends)
    { choice = "Label", get = func, options = { { "Text", value }, ... }, set = func(value) }
    { link = "Label", get = func, tap = func }
`header_func`, optional, returns a widget shown above the rows.
`nav` is an array of { "Text", func } shown at the bottom.

Nothing is animated, and only the area of the sheet is refreshed.
]]

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Screen = Device.screen

local Panel = InputContainer:extend{
    name = "lite_panel",
    rows_func = nil,
    header_func = nil,
    nav = nil,
    -- Changes needing the document to be laid out again are grouped: tapping "+"
    -- three times renders the book once.
    apply_delay = 0.6,
    font_size = 18,
}

function Panel:init()
    self.pending = {}
    self.apply_action = function() self:applyPending() end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:build()
end

function Panel:build()
    if self[1] then self[1]:free() end
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
    if Device:isTouchDevice() then
        self.ges_events = {
            TapOutside = { GestureRange:new{ ges = "tap", range = self.dimen } },
            Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        }
    end

    local rows = self.rows_func()
    local header = self.header_func and self.header_func(self)
    -- Everything is measured in units of a 6" screen: two columns as soon as each
    -- of them is still comfortable (large or rotated screens).
    local unit_width = screen_w / Screen:scaleBySize(100) * 100
    local columns = unit_width >= 800 and #rows > 1 and 2 or 1
    local per_column = math.ceil(#rows / columns)
    local padding = Size.padding.large
    local column_gap = columns > 1 and Screen:scaleBySize(30) or 0
    self.row_width = math.floor((screen_w - 2 * padding - column_gap * (columns - 1)) / columns)
    self.nav_height = Screen:scaleBySize(44)
    -- Never let the sheet outgrow the screen (landscape)
    self.row_height = math.min(Screen:scaleBySize(38),
        math.floor((screen_h - self.nav_height - 6 * padding - (header and header:getSize().h or 0)) / per_column))

    local body = HorizontalGroup:new{ align = "top" }
    for column = 1, columns do
        local group = VerticalGroup:new{ align = "left" }
        for i = (column - 1) * per_column + 1, math.min(column * per_column, #rows) do
            table.insert(group, self:buildRow(rows[i]))
        end
        if column > 1 then
            table.insert(body, HorizontalSpan:new{ width = column_gap })
        end
        table.insert(body, group)
    end

    self.sheet = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = 0,
        VerticalGroup:new{
            align = "center",
            LineWidget:new{
                background = Blitbuffer.COLOR_BLACK,
                dimen = Geom:new{ w = screen_w, h = Size.line.thick },
            },
            header or VerticalSpan:new{ width = padding },
            body,
            VerticalSpan:new{ width = padding },
            LineWidget:new{
                background = Blitbuffer.COLOR_DARK_GRAY,
                dimen = Geom:new{ w = screen_w, h = Size.line.medium },
            },
            self:buildNav(screen_w),
        },
    }
    self[1] = BottomContainer:new{ dimen = self.dimen, self.sheet }
end

function Panel:buildButton(text, width, height, callback, options)
    options = options or {}
    local border = options.bordersize or Size.border.thin
    return Button:new{
        text = text,
        width = width,
        height = height - 2 * border,
        padding = 0,
        padding_h = Size.padding.small,
        bordersize = border,
        radius = 0,
        text_font_size = options.font_size or self.font_size,
        text_font_bold = options.bold or false,
        preselect = options.selected,
        enabled = callback ~= nil,
        callback = callback,
        show_parent = self,
    }
end

function Panel:buildNav(width)
    local group = HorizontalGroup:new{}
    local button_width = math.floor(width / #self.nav)
    -- Keep the labels on one line on narrow screens
    local font_size = 16
    while font_size > 11 do
        local widest = 0
        for _, item in ipairs(self.nav) do
            local label = TextWidget:new{ text = item[1], face = Font:getFace("cfont", font_size), bold = true }
            widest = math.max(widest, label:getSize().w)
            label:free()
        end
        if widest <= button_width - 2 * Size.padding.small then break end
        font_size = font_size - 1
    end
    for _, item in ipairs(self.nav) do
        table.insert(group, self:buildButton(item[1], button_width, self.nav_height, function()
            -- Some of these show another widget, some close the document
            self:onClose()
            item[2]()
        end, { bordersize = 0, bold = true, font_size = font_size }))
    end
    return group
end

function Panel:buildRow(row)
    local label = row.step or row.choice or row.link
    local label_width = label == "" and 0 or math.floor(self.row_width * 0.34)
    local controls_width = self.row_width - label_width
    local height = self.row_height - 2 * Size.padding.small
    local controls = HorizontalGroup:new{}

    if row.step then
        local side = math.floor(controls_width * (row.first and 0.19 or 0.24))
        local middle = controls_width - (row.first and 4 or 2) * side
        if row.first then
            table.insert(controls, self:buildButton(row.first[1], side, height, self:wrap(row.first[2])))
        end
        table.insert(controls, self:buildButton(row.dec_text or "−", side, height, self:wrap(row.dec), { bold = not row.dec_text }))
        table.insert(controls, self:buildButton(row.get(), middle, height,
            row.tap and function() self:onClose() row.tap() end or function() end,
            { bordersize = row.is_number and Size.border.thin or 0 }))
        table.insert(controls, self:buildButton(row.inc_text or "＋", side, height, self:wrap(row.inc), { bold = not row.inc_text }))
        if row.last then
            table.insert(controls, self:buildButton(row.last[1], side, height, self:wrap(row.last[2])))
        end
    elseif row.choice then
        local current = row.get()
        local width = math.floor(controls_width / #row.options)
        for _, option in ipairs(row.options) do
            local text, value = option[1], option[2]
            local selected = value == current
            local button = self:buildButton(text, width, height, function()
                row.set(value)
                self:update()
            end, { selected = selected })
            if selected then
                -- Nothing to do, and Button's tap feedback would drop the inversion
                button.onTapSelectButton = function() return true end
            end
            table.insert(controls, button)
        end
    else
        table.insert(controls, self:buildButton(row.get() .. " ▸", controls_width, height, function()
            self:onClose()
            row.tap()
        end))
    end

    return CenterContainer:new{
        dimen = Geom:new{ w = self.row_width, h = self.row_height },
        HorizontalGroup:new{
            label ~= "" and LeftContainer:new{
                dimen = Geom:new{ w = label_width, h = height },
                TextWidget:new{
                    text = label,
                    face = Font:getFace("cfont", self.font_size),
                    max_width = label_width - Size.padding.default,
                },
            } or HorizontalSpan:new{ width = 0 },
            controls,
        },
    }
end

function Panel:wrap(action)
    return action and function()
        action()
        self:update()
    end
end

function Panel:update()
    if self.closed then return end
    local previous = self.sheet.dimen
    self:build()
    UIManager:setDirty(self, function()
        return "ui", previous and previous:combine(self.sheet.dimen) or self.sheet.dimen
    end)
end

-- Run `func` once no other change has been made for a short while. A later call with
-- the same key replaces the previous one.
function Panel:defer(key, func)
    self.pending[key] = func
    UIManager:unschedule(self.apply_action)
    UIManager:scheduleIn(self.apply_delay, self.apply_action)
end

function Panel:applyPending()
    UIManager:unschedule(self.apply_action)
    local pending = self.pending
    self.pending = {}
    for _, func in pairs(pending) do
        func()
    end
    -- Not only when the app is closed properly
    if next(pending) then G_reader_settings:flush() end
end

function Panel:onShow()
    UIManager:setDirty(self, function()
        return "ui", self.sheet.dimen
    end)
    return true
end

function Panel:onTapOutside(_, ges)
    if self.sheet.dimen and ges.pos:notIntersectWith(self.sheet.dimen) then
        self:onClose()
    end
    return true
end

function Panel:onSwipe(_, ges)
    if ges.direction == "south" then
        self:onClose()
    end
    return true
end

function Panel:onClose()
    if self.closed then return true end
    self.closed = true
    UIManager:close(self)
    self:applyPending()
    if self.needs_restart then
        G_reader_settings:flush()
        local tr = require("lite/tr")
        UIManager:askForRestart(tr("The new interface size will be used after a restart.",
            "部品の大きさは、次に起動したときから変わります。"))
    end
    return true
end

function Panel:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "ui", self.sheet.dimen
    end)
end

function Panel:onSetDimensions()
    if not self.closed then
        self:update()
    end
end

return Panel
