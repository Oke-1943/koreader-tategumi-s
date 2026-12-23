-- Rows shared by the reader and library panels

local Device = require("device")
local Event = require("ui/event")
local Scale = require("lite/scale")
local tr = require("lite/tr")

local common = {}

function common.lightRows(ui)
    if not Device:hasFrontlight() then return {} end -- (never on Android)
    local powerd = Device:getPowerDevice()
    local level = powerd:isFrontlightOn() and powerd:frontlightIntensity() or powerd.fl_min
    local delta = math.max(1, math.floor((powerd.fl_max - powerd.fl_min) / 12 + 0.5))
    local function change(by)
        return function()
            powerd:setIntensity(math.max(powerd.fl_min, math.min(level + by, powerd.fl_max)))
        end
    end
    return { {
        step = tr("Front light", "画面の明るさ"),
        get = function() return tostring(level) end,
        dec = level > powerd.fl_min and change(-delta) or nil,
        inc = level < powerd.fl_max and change(delta) or nil,
        tap = function() ui:handleEvent(Event:new("ShowFlDialog")) end,
    } }
end

-- Android: for the whole app
function common.orientationRows(get_panel)
    local Rotation = require("lite/androidrotation")
    if not Rotation.isSupported() then return {} end
    return { {
        choice = tr("Screen", "画面の向き"),
        options = {
            { tr("System", "端末に従う"), "auto" },
            { tr("Portrait", "縦"), "portrait" },
            { tr("Landscape", "横"), "landscape" },
        },
        get = Rotation.get,
        set = function(value)
            get_panel():onClose() -- everything is going to be laid out again
            Rotation.set(value)
        end,
    } }
end

function common.sizeRow(get_panel)
    local step = Scale.getStep()
    local function change(by)
        return Scale.steps[step + by] and function()
            G_reader_settings:saveSetting("lite_ui_size", step + by)
            get_panel().needs_restart = true
        end or nil
    end
    return {
        step = tr("Interface size", "画面部品の大きさ"),
        get = function() return ("%d%%"):format(Scale.steps[step] * 100 + 0.5) end,
        dec = change(-1),
        inc = change(1),
    }
end

return common
