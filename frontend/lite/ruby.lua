--[[--
Ruby (furigana) settings, turned into CSS appended after the style tweaks.
They apply to all books.
]]

local Ruby = {
    sizes = { 15, 20, 25, 30, 36, 42, 50, 58, 66, 80, 100, 130 },      -- % of the base text (42: html5.css)
    spacings = { 0, 5, 10, 20, 30, 40, 50, 60 },         -- letter-spacing, % of the ruby size
    gaps = { 50, 75, 100, 130, 160, 200, 240, 280, 320, 360, 400, 450, 500 }, -- line-height, % (160: html5.css)
    defaults = { show = true, size = 42, spacing = 0, gap = 160 },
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

-- Next value of a list in the given direction (+1/-1), or nil when at its end
function Ruby.neighbour(list, value, direction)
    local index = 1
    for i, v in ipairs(list) do
        if v <= value then index = i end
    end
    return list[index + direction]
end

function Ruby.getCss()
    if not Ruby.get("show") then
        return "rt, rtc, rp, rubyBox[T=rt], rubyBox[T=rtc] { display: none !important; }"
    end
    local rules = {}
    local size, spacing, gap = Ruby.get("size"), Ruby.get("spacing"), Ruby.get("gap")
    if size ~= Ruby.defaults.size then
        table.insert(rules, ("font-size: %d%% !important;"):format(size))
    end
    if spacing ~= Ruby.defaults.spacing then
        table.insert(rules, ("letter-spacing: %.2fem !important;"):format(spacing / 100))
    end
    if gap ~= Ruby.defaults.gap then
        table.insert(rules, ("line-height: %.1f !important;"):format(gap / 100))
    end
    if #rules == 0 then return "" end
    return "rt, rubyBox[T=rt] { " .. table.concat(rules, " ") .. " }\n"
        -- Some publishers style a <span> inside <rt>
        .. "rt span { font-size: 100% !important; letter-spacing: inherit !important; line-height: inherit !important; }"
end

return Ruby
