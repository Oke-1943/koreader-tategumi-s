-- The back key of Android, where there is nothing left to go back to: the previous app
-- or the home screen, as other apps do. This one stays ready where it was.

local Device = require("device")
local logger = require("logger")

-- The Java interface of the launcher is not public: take it from a function that uses it
local function getJNI(android)
    local i = 1
    while true do
        local name, value = debug.getupvalue(android.setIgnoreInput, i)
        if not name then return end
        if name == "JNI" then return value end
        i = i + 1
    end
end

return function()
    if not Device:isAndroid() then return false end
    local ffi = require("ffi")
    local android = require("android")
    -- What was changed is not lost if Android ends the app later
    G_reader_settings:flush()
    local ok, err = pcall(function()
        getJNI(android):context(android.app.activity.vm, function(jni)
            return jni:callBooleanMethod(android.app.activity.clazz, "moveTaskToBack", "(Z)Z", ffi.new("bool", true))
        end)
    end)
    if not ok then logger.warn("moveTaskToBack:", err) end
    return true
end
