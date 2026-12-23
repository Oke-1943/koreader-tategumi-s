--[[--
Physical UI scaling.

Upstream's Screen:scaleBySize() is min(width, height) / 600: it never looks at the
pixel density, so a 10.3" screen gets widgets 1.7 times larger than a 6" one. Here,
widgets keep (roughly) the physical size they have on a 6" 300 dpi Kindle, whose
factor is unchanged.
]]

local Scale = {
    -- User-selectable multipliers, "lite_ui_size" is an index in this table
    -- (from -1 to 7: the saved indexes of version 1 were 1 to 5)
    steps = { [-1] = 0.6, [0] = 0.7, 0.8, 0.9, 1, 1.12, 1.25, 1.37, 1.5 },
    default_step = 3,
}

-- Factor of a 1072 px wide, 300 dpi screen, per dpi
local FACTOR_PER_DPI = 1072 / 600 / 300

function Scale.compute(width, height, dpi)
    local by_width = math.min(width, height) / 600
    -- Some Android firmwares report a bogus density
    dpi = math.max(160, math.min(dpi or 300, 330))
    local physical = dpi * FACTOR_PER_DPI
    if by_width > physical then
        -- Large screen: grow only slightly
        return physical * (by_width / physical) ^ 0.2
    end
    -- Narrow screen (phone format): shrink halfway, so rows still fit
    return math.sqrt(physical * by_width)
end

function Scale.getStep()
    local step = G_reader_settings:readSetting("lite_ui_size")
    return Scale.steps[step] and step or Scale.default_step
end

function Scale.install(screen)
    local upstream = screen.scaleBySize
    local multiplier = Scale.steps[Scale.getStep()]
    local last_w, last_h, factor
    local function getFactor(this)
        local w, h = this:getWidth(), this:getHeight()
        if w ~= last_w or h ~= last_h then
            last_w, last_h = w, h
            factor = Scale.compute(w, h, this:getDPI())
        end
        return factor
    end
    screen.scaleBySize = function(this, px)
        if this.dpi_override then -- explicit "Screen DPI" setting
            return upstream(this, px)
        end
        return math.ceil(px * getFactor(this) * multiplier)
    end
    -- For book text and margins, which have their own settings
    screen.scaleTextBySize = function(this, px)
        if this.dpi_override then
            return upstream(this, px)
        end
        return math.ceil(px * getFactor(this))
    end
end

return Scale
