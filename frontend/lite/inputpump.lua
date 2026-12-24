--[[--
Android shows "not responding" when a key or a system message is not taken from the
queue of the app for 5 seconds. Touches are already kept away during long work (see
Device:setIgnoreInput()), but not the back gesture nor the buttons of the device.

pump(), called from time to time during long work, takes what has arrived. System
messages are handed to KOReader once the work is done.
]]

local C = require("ffi").C
local time = require("ui/time")

local InputPump = {
    interval = time.ms(200),
}

local wait -- waitForEvent() of the backend
local kept = {}
local last = 0

-- backend: module with waitForEvent(seconds, microseconds)
function InputPump.install(backend)
    if wait then return end
    wait = backend.waitForEvent
    backend.waitForEvent = function(...)
        if kept[1] then
            local events = kept
            kept = {}
            return true, events
        end
        return wait(...)
    end
end

function InputPump.pump()
    if not wait then return end
    local now = time.now()
    if now - last < InputPump.interval then return end
    last = now
    for _ = 1, 50 do
        -- Does not block. One source of events at a time, until there is nothing left
        local ok, events = wait(0, 0)
        if ok then
            for _, event in ipairs(events) do
                -- Buttons pressed meanwhile are ignored, as touches are
                if event.type ~= C.EV_KEY or event.value == 0 then table.insert(kept, event) end
            end
        elseif events ~= C.EINTR then
            break
        end
    end
end

return InputPump
