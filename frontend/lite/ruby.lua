--[[--
Ruby (furigana) settings, turned into CSS appended after the style tweaks.
They apply to all books.
]]

local Ruby = {
    defaults = { show = true, size = 42, spacing = 0, gap = 160 }, -- (as in html5.css)
    -- In %. size: of the text; spacing: of the ruby; gap: line-height of the ruby
    ranges = {
        size = { min = 5, max = 300, step = 2 },
        spacing = { min = -50, max = 300, step = 5 },
        gap = { min = 0, max = 1000, step = 10 },
    },
}

function Ruby.get(key)
    local value = G_reader_settings:readSetting("lite_ruby", {})[key]
    if value == nil then
        return Ruby.defaults[key]
    end
    return value
end

function Ruby.set(key, value)
    G_reader_settings:readSetting("lite_ruby", {})[key] = value
end

-- The height of a line with ruby is the one of the ruby plus the one of the text, and
-- the characters are centered in each of these. crengine also applies the line spacing
-- setting to them when it is under 100%: both get lower than their characters, which
-- then overlap. So undo that here, to have the space between lines reduced and not the
-- one between the text and its ruby.
function Ruby.getCss(line_spacing)
    if not Ruby.get("show") then
        return "rt, rtc, rp, rubyBox[T=rt], rubyBox[T=rtc] { display: none !important; }"
    end
    local scale = 100 / math.min(line_spacing or 100, 100)
    local spacing = Ruby.get("spacing")
    local rules = ("font-size: %d%% !important; line-height: %.3f !important;"):format(
        Ruby.get("size"), Ruby.get("gap") / 100 * scale)
    if spacing ~= Ruby.defaults.spacing then
        rules = rules .. (" letter-spacing: %.2fem !important;"):format(spacing / 100)
    end
    return "rt, rubyBox[T=rt] { " .. rules .. " }\n"
        -- Some publishers style a <span> inside <rt>
        .. "rt span { font-size: 100% !important; letter-spacing: inherit !important; line-height: inherit !important; }\n"
        .. ("rb, rubyBox[T=rb] { line-height: %.3f !important; }"):format(scale)
end

return Ruby
