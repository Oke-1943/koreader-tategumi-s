--[[--
Settings for what Android itself takes care of: not available there.
]]

local Device = require("device")

local ids = {
    -- Network
    "network", "network_wifi", "network_proxy", "network_powersave", "network_restore",
    "network_info", "network_before_wifi_action", "network_after_wifi_action",
    "network_dismiss_scan", "ssh",
    -- Light and power
    "frontlight", "autodim", "autowarmth", "auto_frontlight", "screen_timeout",
    "autostandby", "autosuspend", "autoshutdown", "ignore_battery_optimizations",
    "battery_statistics", "device_status_alarm", "keep_alive",
    -- Clock, vibration
    "synchronize_time", "android_haptic_feedback",
    -- The back key does what it does in other apps
    "back_to_exit", "back_in_filemanager", "back_in_reader",
}

local plugins = {
    autodim = true, autowarmth = true, autostandby = true, autosuspend = true,
    batterystat = true, keepalive = true, SSH = true, timesync = true,
}

local actions = { -- of gestures
    "wifi_on", "wifi_off", "toggle_wifi", "show_network_info",
    "show_frontlight_dialog", "toggle_frontlight", "set_frontlight",
    "increase_frontlight", "decrease_frontlight", "set_frontlight_warmth",
    "increase_frontlight_warmth", "decrease_frontlight_warmth", "battery_statistics",
}

local SystemItems = {}

function SystemItems.isPluginHidden(name)
    return Device:isAndroid() and plugins[name] or false
end

-- gestures: { [gesture] = { [action] = argument } }, for each mode
function SystemItems.removeActions(...)
    if not Device:isAndroid() then return end
    for _, gestures in ipairs{ ... } do
        for _, assigned in pairs(gestures) do
            if type(assigned) == "table" then
                for _, action in ipairs(actions) do assigned[action] = nil end
            end
        end
    end
end

-- item_table: the items by id, before they are sorted into menus
function SystemItems.remove(item_table)
    if not Device:isAndroid() then return end
    for _, id in ipairs(ids) do
        item_table[id] = nil
    end
end

return SystemItems
