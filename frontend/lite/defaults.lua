--[[--
Settings of a new installation. Only applied once, so anything changed later
(from the command list) is kept.
]]

local Defaults = {}

-- Not loaded unless enabled in "Plugin management": each one costs startup time,
-- memory and, for some, background work.
local plugins_off = {
    "archiveviewer", "autodim", "autoturn", "autowarmth", "batterystat", "bookshortcuts",
    "calibre", "cloudstorage", "coverimage", "docsettingtweak", "exporter",
    "externalkeyboard", "hello", "hotkeys", "httpinspector", "keepalive", "kosync",
    "movetoarchive", "newsdownloader", "opds", "perceptionexpander", "profiles",
    "qrclipboard", "readtimer", "SSH", "statistics", "systemstat", "terminal",
    "texteditor", "timesync", "vocabbuilder", "wallabag",
}

-- Called before the UI language is set up
function Defaults.apply()
    local settings = G_reader_settings
    if settings:hasNot("lite_footer_tap_done") then -- (since version 2)
        settings:makeTrue("lite_footer_tap_done")
        local footer = settings:readSetting("footer")
        if footer then footer.lock_tap = true end
    end
    if settings:isTrue("lite_defaults_done") then return end
    settings:makeTrue("lite_defaults_done")
    if settings:hasNot("last_migration_date") and not require("libs/libkoreader-lfs").attributes(settings.file, "mode") then
        -- New installation: nothing to convert from older versions. (Value of
        -- CURRENT_MIGRATION_DATE in ui/data/onetime_migration when this was written)
        settings:saveSetting("last_migration_date", 20260804)
        settings:saveSetting("duration_format", "classic")
    end
    if settings:hasNot("language") then
        settings:saveSetting("language", "ja")
    end
    if settings:hasNot("plugins_disabled") then
        local disabled = {}
        for _, name in ipairs(plugins_off) do
            disabled[name] = true
        end
        settings:saveSetting("plugins_disabled", disabled)
    end
    -- Comics and PDF: one whole page on each screen, without any cropping
    for key, value in pairs{ zoom_mode_genus = 4, zoom_mode_type = 2, page_scroll = 0, trim_page = 3 } do
        if settings:hasNot("kopt_" .. key) then
            settings:saveSetting("kopt_" .. key, value)
        end
    end
    if settings:hasNot("quickstart_shown_version") then
        settings:saveSetting("quickstart_shown_version", 999999999999)
    end
end

-- Called once the device is known
function Defaults.applyForDevice(device)
    if device:hasColorScreen() and G_reader_settings:hasNot("color_rendering") then
        G_reader_settings:makeTrue("color_rendering") -- (skips the startup message)
    end
    if device:isAndroid() and G_reader_settings:hasNot("system_fonts") then
        G_reader_settings:makeTrue("system_fonts") -- (only the Japanese ones, see lite/fonts)
    end
    if device:isAndroid() then
        require("lite/androidrotation").start()
        -- The back key goes to the previous screen: book, its folder, parent folders
        for key, value in pairs{ back_in_reader = "filebrowser", back_in_filemanager = "parent_folder" } do
            if G_reader_settings:hasNot(key) then
                G_reader_settings:saveSetting(key, value)
            end
        end
    end
    if G_reader_settings:hasNot("home_dir") and device.home_dir then
        -- Start where books usually are
        for _, name in ipairs{ "Books", "documents" } do
            local dir = device.home_dir .. "/" .. name
            if require("libs/libkoreader-lfs").attributes(dir, "mode") == "directory" then
                G_reader_settings:saveSetting("home_dir", dir)
                break
            end
        end
    end
    -- The updater would replace this fork with a build of the upstream repository
    device.hasOTAUpdates = function() return false end
end

return Defaults
