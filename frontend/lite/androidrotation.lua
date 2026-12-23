--[[--
Screen orientation on Android: follow the system, or stay in portrait or landscape.

The launcher takes the shape of the screen when the app starts for the natural one of
the device. Started in landscape, it swaps the portrait and landscape requests, and
reports the wrong rotation. So:
- only make requests that it passes on unchanged (the "sensor" ones),
- tell the rotation from the shape of the screen.
The choice applies to the whole app, instead of being stored for each book.
]]

local C = require("ffi").C

local Rotation = {}

local SETTING = "lite_orientation"

local requests = {
    auto = C.ASCREEN_ORIENTATION_UNSPECIFIED,
    portrait = C.ASCREEN_ORIENTATION_SENSOR_PORTRAIT,
    landscape = C.ASCREEN_ORIENTATION_SENSOR_LANDSCAPE,
}

function Rotation.install(screen, android)
    if not android.hasNativeRotation() then return end
    Rotation.request = function(choice)
        android.orientation.set(requests[choice])
    end

    function screen:getRotationMode()
        return android.getScreenWidth() > android.getScreenHeight()
            and self.DEVICE_ROTATED_CLOCKWISE or self.DEVICE_ROTATED_UPRIGHT
    end

    function screen:setRotationMode(mode)
        -- Ignore the rotation restored at startup
        if Rotation.started and mode then
            Rotation.set(mode % 2 == 1 and "landscape" or "portrait")
        end
    end
end

-- Called once the settings are ready
function Rotation.start()
    if not Rotation.request then return end
    if G_reader_settings:hasNot(SETTING) then
        G_reader_settings:saveSetting(SETTING, "auto")
        G_reader_settings:delSetting("lite_rotation_swapped")
    end
    -- Opening a book or the library does not rotate the screen
    G_reader_settings:makeTrue("lock_rotation")
    Rotation.started = true
    Rotation.request(Rotation.get())
end

function Rotation.isSupported()
    return Rotation.started
end

function Rotation.get()
    local choice = G_reader_settings:readSetting(SETTING)
    return requests[choice] and choice or "auto"
end

function Rotation.set(choice)
    G_reader_settings:saveSetting(SETTING, choice)
    Rotation.request(choice)
end

return Rotation
