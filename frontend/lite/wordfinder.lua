--[[--
Finds the Japanese word around a character.

The text around it is cut into the fewest words, that are in the list made from the
bundled dictionary (resources/dict/words.txt, see tools/lite/dictionaries.py), or are
inflected forms of them. This only runs on a long press, takes a few milliseconds,
starts no other program, and keeps nothing in memory.
]]

local ffiUtil = require("ffi/util")

local WordFinder = {
    before = 12, -- characters to look at, on each side
    after = 14,
}

local WORDS_FILE = "resources/dict/words.txt"
local MAX_WORD = 12

local function set(text)
    local items = {}
    for item in text:gmatch("%S+") do items[item] = true end
    return items
end
-- Cost less, as they are everywhere
local PARTICLES = set("は が を に で と も の へ や か ね よ な だ わ ぞ さ")
local COMMON = set("だけ から まで など より ので のに こと もの する した して です ます ない よう だった でした という")

local function kind(char)
    local code = ffiUtil.utf8charcode(char) or 0
    if code >= 0x3041 and code <= 0x3096 then return "hiragana" end
    if code >= 0x30A1 and code <= 0x30FA or code == 0x30FC then return "katakana" end
    if code >= 0x4E00 and code <= 0x9FFF or code >= 0x3400 and code <= 0x4DBF
            or code >= 0x20000 and code <= 0x323AF or code == 0x3005 or code == 0x3006 then
        return "kanji"
    end
end
WordFinder.kind = kind

local function loadWords()
    local file = io.open(WORDS_FILE, "rb")
    if not file then return end
    local data = file:read("*all") -- (sorted lines, starting and ending with a newline)
    file:close()
    local known = {}
    return function(word)
        if known[word] ~= nil then return known[word] end
        local low, high, found = 1, #data, false
        while low < high do
            local first = math.floor((low + high) / 2)
            while data:byte(first) ~= 10 and first > low do first = first - 1 end
            local last = data:find("\n", first + 1, true)
            if not last then break end
            local line = data:sub(first + 1, last - 1)
            if line == word then
                found = true
                break
            elseif line < word then
                low = last
            else
                high = first
            end
        end
        known[word] = found
        return found
    end
end

--- Returns the indexes of the first and last characters of the word that `chars[index]`
-- belongs to, or nil.
function WordFinder.find(chars, index, deinflector)
    local isWord = loadWords()
    if not isWord then return end
    local count = #chars
    local kinds = {}
    for i = 1, count do
        kinds[i] = kind(chars[i])
    end

    local function getCost(first, last)
        local text = table.concat(chars, "", first, last)
        local length = last - first + 1
        local all_hiragana, all_katakana = true, true
        for i = first, last do
            all_hiragana = all_hiragana and kinds[i] == "hiragana"
            all_katakana = all_katakana and kinds[i] == "katakana"
        end
        if length == 1 then
            if PARTICLES[text] then return 1 end
            return all_hiragana and 2.2 or all_katakana and 4 or 1.7
        end
        if all_katakana or COMMON[text] then return 1 end
        local cost = 1
        if not isWord(text) then
            if kinds[last] ~= "hiragana" or (all_hiragana and length < 3) then return end
            local found = false
            for i, result in ipairs(deinflector:deinflectVerbatim(text)) do
                if i > 1 and #result.term > 3 and isWord(result.term) then
                    found = true
                    break
                end
            end
            if not found then return end
            cost = 1.15
        end
        if all_hiragana then
            cost = cost + (length == 2 and 0.7 or 0.35)
        end
        return cost
    end

    -- costs[i]: of the best way to cut the i first characters; from[i]: where its last word starts
    local costs, from = { [0] = 0 }, {}
    for first = 1, count do
        for last = first, math.min(count, first + MAX_WORD - 1) do
            local cost = getCost(first, last)
            if cost then
                -- Do not cut foreign words
                if kinds[first] == "katakana" and kinds[first - 1] == "katakana" then cost = cost + 3 end
                if kinds[last] == "katakana" and kinds[last + 1] == "katakana" then cost = cost + 3 end
                cost = costs[first - 1] + cost
                if not costs[last] or cost < costs[last] - 1e-9 then
                    costs[last], from[last] = cost, first
                end
            end
        end
    end

    local words, last = {}, count
    while last > 0 do
        table.insert(words, 1, { from[last], last })
        last = from[last] - 1
    end
    for i, word in ipairs(words) do
        if index >= word[1] and index <= word[2] then
            local first
            first, last = word[1], word[2]
            if first == last and kinds[first] == "kanji" then
                -- A word that is not known, most likely
                local function isLoneKanji(other)
                    return other and other[1] == other[2] and kinds[other[1]] == "kanji"
                end
                local j = i
                while isLoneKanji(words[j - 1]) do j = j - 1 end
                first = words[j][1]
                while isLoneKanji(words[i + 1]) do i = i + 1 end
                last = words[i][2]
            end
            return first, last
        end
    end
end

return WordFinder
