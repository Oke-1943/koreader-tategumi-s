--[[--
Display mode of each folder in the library: a list where there are only folders,
covers where there are books. A mode chosen by the user is remembered for its folder.
]]

local FolderView = {}

local SETTING = "lite_folder_views" -- { [path] = display mode of CoverBrowser }

function FolderView.remember(path, mode)
    G_reader_settings:readSetting(SETTING, {})[path] = mode or "classic"
end

local function getMode(path, items)
    local views = G_reader_settings:readSetting(SETTING)
    if views and views[path] then return views[path] end
    for _, item in ipairs(items) do
        if item.is_file then return "mosaic_image" end
    end
    return "list_image_meta"
end

-- Called when a folder is about to be shown
function FolderView.apply(chooser, items)
    local coverbrowser = chooser.is_fm and chooser.ui and chooser.ui.coverbrowser
    if coverbrowser and coverbrowser:setFolderDisplayMode(getMode(chooser.path, items)) then
        -- The number of items per page is needed to find the page to show
        chooser.item_table = items
        chooser.page = chooser.page or 1
        chooser:_recalculateDimen()
    end
end

return FolderView
