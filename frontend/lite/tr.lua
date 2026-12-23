-- Texts specific to this fork: tr("English", "日本語")
local GetText = require("gettext")

return function(en, ja)
    return GetText.current_lang:sub(1, 2) == "ja" and ja or en
end
