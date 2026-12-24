--[[--
Rows of a panel with a number: "−" and "+" for small steps, and a tap on the number for a
slider and the keyboard.

    NumberPanel.row{ label =, get = func, set = func(value, panel), min =, max =, step =,
        default =, format = "%d%%", get_panel = func, back = func }
`back` shows again the panel the row is in.
]]

local Panel = require("lite/panel")
local Screen = require("device").screen
local Scrubber = require("lite/scrubber")
local UIManager = require("ui/uimanager")
local tr = require("lite/tr")

local NumberPanel = {}

local Slider = Scrubber:extend{
    row = nil,
    panel = nil,
}

function Slider:setUp()
    local row = self.row
    self.pages = math.floor((row.max - row.min) / row.step + 0.5) + 1
    self.page = math.max(1, math.min(math.floor((row.get() - row.min) / row.step + 1.5), self.pages))
    self.value = row.get()
    self.initial_page = self.page
end

function Slider:getValue()
    -- (May have been typed, and be between two steps)
    if self.page == self.initial_page then return self.value end
    return self.row.min + (self.page - 1) * self.row.step
end

function Slider:getText()
    return self.row.label .. "　" .. self.row.format:format(self:getValue())
end

function Slider:getPercentage()
    return (self.page - 1) / (self.pages - 1)
end

function Slider:preview() end -- laying out the book takes time: only once released

function Slider:goToPage()
    local value = self:getValue()
    if value ~= self.row.get() then
        self.row.set(value, self.panel)
    end
end

local function clamp(row, value)
    return math.max(row.min, math.min(value, row.max))
end

local function typeNumber(row)
    local InputDialog = require("ui/widget/inputdialog")
    local dialog
    local function close()
        UIManager:close(dialog)
        NumberPanel.show(row)
    end
    -- A keypad: the keyboard of some languages has no digits in reach
    local function key(text)
        return { text = text, callback = function() dialog:addTextToInput(text) end }
    end
    local last = { key("0"), { text = "⌫", callback = function() dialog._input_widget:delChar() end } }
    if row.step % 1 ~= 0 then table.insert(last, 1, key(".")) end
    if row.min < 0 then table.insert(last, 1, key("-")) end
    dialog = InputDialog:new{
        title = row.label,
        description = tr("From %s to %s", "%s 〜 %s"):format(row.min, row.max),
        input = "", -- (ready to type, without deleting first)
        input_hint = ("%g"):format(row.get()),
        buttons = {
            { key("7"), key("8"), key("9") },
            { key("4"), key("5"), key("6") },
            { key("1"), key("2"), key("3") },
            last,
            {
                { text = tr("Cancel", "キャンセル"), id = "close", callback = close },
                { text = tr("OK", "決定"), is_enter_default = true, callback = function()
                    local value = tonumber(dialog:getInputText())
                    close()
                    if value then
                        row.set(clamp(row, value), NumberPanel.current)
                        NumberPanel.current:update()
                    end
                end },
            },
        },
    }
    UIManager:show(dialog)
end

local function stepBy(row, by, get_panel)
    local value = row.get()
    local new_value = clamp(row, value + by)
    return new_value ~= value and function() row.set(new_value, get_panel()) end or nil
end

function NumberPanel.show(row)
    local panel
    panel = Panel:new{
        rows_func = function()
            return { {
                step = "",
                get = function() return row.format:format(row.get()) end,
                dec = stepBy(row, -row.step, function() return panel end),
                inc = stepBy(row, row.step, function() return panel end),
                tap = function() typeNumber(row) end,
            } }
        end,
        header_func = function(parent)
            return Slider:new{
                row = row,
                panel = parent,
                width = Screen:getWidth(),
                show_parent = parent,
                done_callback = function()
                    UIManager:nextTick(function() parent:update() end)
                end,
            }
        end,
        nav = {
            { tr("Back", "戻る"), row.back },
            { tr("Type", "数値を入力"), function() typeNumber(row) end },
            { tr("Default", "初期値"), function()
                NumberPanel.show(row)
                row.set(row.default, NumberPanel.current)
                NumberPanel.current:update()
            end },
            { tr("Done", "閉じる"), function() end },
        },
    }
    NumberPanel.current = panel
    UIManager:show(panel)
end

function NumberPanel.row(row)
    return {
        step = row.label,
        get = function() return row.format:format(row.get()) end,
        dec = stepBy(row, -row.step, row.get_panel),
        inc = stepBy(row, row.step, row.get_panel),
        tap = function() NumberPanel.show(row) end,
        is_number = true,
    }
end

return NumberPanel
