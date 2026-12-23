--[[--
Tight line spacing without overlapping lines.

Text without any line-height keeps some room when the line spacing setting is reduced,
but the line-heights set by the book are just scaled by it. Many books only set one on
their notices and colophons: their lines overlap with a spacing that suits the text.
The rules of the book that would do that get a minimum.

Headings are not tightened at all, so that they stay clearly apart from the text.
]]

local LineSpace = {}

local MIN = 1.1 -- of the font size
local HEADING = 1.2 -- when the book says nothing
-- Only blocks: they decide the height of the lines, and annotations are left alone
local blocks = { "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "dd", "dt", "td", "blockquote", "section" }
local is_block = {}
for _, tag in ipairs(blocks) do is_block[tag] = true end

local function getFactor(value)
    value = value:lower():gsub("!important", ""):gsub("%s", "")
    local number, unit = value:match("^([%d.]+)(%D*)$")
    number = tonumber(number)
    if not number then return end
    if unit == "" or unit == "em" then return number end
    if unit == "%" then return number / 100 end
end

local function toBlocks(selectors)
    local result, headings = {}, {}
    for selector in selectors:gmatch("[^,]+") do
        selector = selector:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
        local parents, last = selector:match("^(.* )(%S+)$")
        parents, last = parents or "", last or selector
        local tag = last:match("^%w+")
        if tag then
            if is_block[tag:lower()] then
                table.insert(tag:match("^[hH]%d$") and headings or result, selector)
            end
        elseif last:match("^[.#]") then
            for _, block in ipairs(blocks) do
                table.insert(block:match("^h%d$") and headings or result, parents .. block .. last)
            end
        end
    end
    return table.concat(result, ", "), table.concat(headings, ", ")
end

-- Returns { { selectors, factor, selectors of headings }, ... }
function LineSpace.parse(css, rules)
    css = css:gsub("/%*.-%*/", "")
    for selectors, body in css:gmatch("([^{};]+){([^{}]*)}") do
        local value = (";" .. body):match(".*[;%s]line%-height%s*:%s*([^;]+)")
        local factor = value and getFactor(value)
        if factor and not selectors:find("@") then
            local others, headings = toBlocks(selectors)
            if others ~= "" or headings ~= "" then
                table.insert(rules, { others, factor, headings })
            end
        end
    end
    return rules
end

function LineSpace.read(file)
    local rules = {}
    if not file:lower():match("%.epub3?$") then return rules end
    local reader = require("ffi/archiver").Reader:new()
    if not reader:open(file) then return rules end
    local paths = {}
    for entry in reader:iterate() do
        if entry.mode == "file" and entry.path:lower():match("%.css$") and entry.size < 500000 then
            table.insert(paths, entry.path)
        end
    end
    for _, path in ipairs(paths) do
        LineSpace.parse(reader:extractToMemory(path) or "", rules)
    end
    reader:close()
    return rules
end

function LineSpace.getCss(rules, percent)
    percent = percent or 100
    if percent >= 100 then return "" end
    local min = MIN * 100 / percent
    local css = { ("h1, h2, h3, h4, h5, h6 { line-height: %.3f; }"):format(HEADING * 100 / percent) }
    local rule_css = "%s { line-height: %.3f !important; }"
    for _, rule in ipairs(rules) do
        if rule[2] < min and rule[1] ~= "" then
            table.insert(css, rule_css:format(rule[1], min))
        end
        if rule[3] ~= "" then
            table.insert(css, rule_css:format(rule[3], math.max(rule[2] * 100 / percent, min)))
        end
    end
    return table.concat(css, "\n")
end

return LineSpace
