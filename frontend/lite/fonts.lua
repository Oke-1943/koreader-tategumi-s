-- Japanese fonts of the device

local Fonts = {}

-- For Japanese books when the user has not picked one, by order of preference
local preferred = { "Serif CJK JP", "Mincho", "Tsuku", "Sans CJK JP" }

local japanese_files = { "cjk", "jp", "mincho", "gothic", "tsuku", "hiragino", "kaku", "maru", "明朝", "ゴシック" }

-- Android ships hundreds of fonts, nearly all of them for scripts we do not need:
-- opening each of them would slow down every start.
function Fonts.isUsefulSystemFont(file)
    file = file:lower()
    if file:find("notosansgothic", 1, true) then return false end -- (the Gothic alphabet)
    for _, name in ipairs(japanese_files) do
        if file:find(name, 1, true) then return true end
    end
    return false
end

-- info: from FontList:getFaceInfo()
function Fonts.isJapanese(info, face)
    -- The CJK families have all the characters, but regional shapes
    -- (Fonts of the Kindle may lack a few rare characters, hence not be known as Japanese)
    return (info.langs and info.langs.ja ~= nil or face:find("Tsuku") ~= nil or face:find("Mincho") ~= nil)
        and not face:find("CJK [HKST][KRC]") and not face:find("Mono CJK")
end

function Fonts.findJapanese(faces)
    for _, name in ipairs(preferred) do
        for _, face in ipairs(faces) do
            if face:find(name, 1, true) then return face end
        end
    end
end

return Fonts
