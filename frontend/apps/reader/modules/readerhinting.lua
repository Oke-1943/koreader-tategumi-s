local EventListener = require("ui/widget/eventlistener")
local Spread = require("lite/spread")

local DHINTCOUNT = G_defaults:readSetting("DHINTCOUNT")

local ReaderHinting = EventListener:extend{
    hinting_states = nil, -- array
}

function ReaderHinting:init()
    self.hinting_states = {}
end

function ReaderHinting:onHintPage()
    if not self.view.hinting then return true end
    -- (Facing pages: get both pages of the next pair ready)
    local _, last = Spread.getPages(self.ui, self.view.state.page)
    local offset = last and last - self.view.state.page or 0
    for i = 1 + offset, (last and 2 or DHINTCOUNT) + offset do
        if self.view.state.page + i <= self.document.info.number_of_pages then
            self.document:hintPage(
                self.view.state.page + i,
                self.zoom:getZoom(self.view.state.page + i),
                self.view.state.rotation,
                self.view.state.gamma,
                self.view.state.saturation)
        end
    end
    return true
end

function ReaderHinting:onSetHinting(hinting)
    self.view.hinting = hinting
end

function ReaderHinting:onDisableHinting()
    table.insert(self.hinting_states, self.view.hinting)
    self.view.hinting = false
    return true
end

function ReaderHinting:onRestoreHinting()
    self.view.hinting = table.remove(self.hinting_states)
    return true
end

return ReaderHinting
