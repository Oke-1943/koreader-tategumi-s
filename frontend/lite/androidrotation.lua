--[[--
Rotation on Android devices whose natural orientation is landscape.

There, the launcher swaps the portrait and landscape requests: asking for portrait
locks the screen in landscape. Which devices do that is only known by trying: check
the shape of the screen after a request, and remember when requests are swapped.
]]

local C = require("ffi").C
local logger = require("logger")

local Rotation = {}

local SETTING = "lite_rotation_swapped"
local CHECK_DELAY = 1 -- second

-- What to request to get each rotation mode (0 to 3)
local normal = {
    [0] = C.ASCREEN_ORIENTATION_PORTRAIT, C.ASCREEN_ORIENTATION_LANDSCAPE,
    C.ASCREEN_ORIENTATION_REVERSE_PORTRAIT, C.ASCREEN_ORIENTATION_REVERSE_LANDSCAPE,
}
local swapped = {
    [0] = C.ASCREEN_ORIENTATION_REVERSE_LANDSCAPE, C.ASCREEN_ORIENTATION_PORTRAIT,
    C.ASCREEN_ORIENTATION_LANDSCAPE, C.ASCREEN_ORIENTATION_REVERSE_PORTRAIT,
}

function Rotation.install(screen, android)
    if not android.hasNativeRotation() then return end
    local last_mode

    local function hasShapeOf(mode)
        return (android.getScreenWidth() > android.getScreenHeight()) == (mode % 2 == 1)
    end
    local function request(mode)
        local requests = G_reader_settings:isTrue(SETTING) and swapped or normal
        android.orientation.set(requests[mode])
    end

    function screen:setRotationMode(mode)
        if not normal[mode] then return end
        last_mode = mode
        request(mode)
        -- (Not loaded yet when restoring the rotation at startup)
        local UIManager = package.loaded["ui/uimanager"]
        if type(UIManager) ~= "table" then return end
        UIManager:scheduleIn(CHECK_DELAY, function()
            if mode ~= last_mode or hasShapeOf(mode) then return end
            logger.info("Rotation: wrong shape, trying the other requests")
            G_reader_settings:flipNilOrFalse(SETTING)
            request(mode)
            UIManager:scheduleIn(CHECK_DELAY, function()
                if mode ~= last_mode then return end
                if hasShapeOf(mode) then
                    G_reader_settings:flush()
                    return
                end
                -- The system does not let us rotate (split screen...)
                G_reader_settings:flipNilOrFalse(SETTING)
            end)
        end)
    end
end

return Rotation
