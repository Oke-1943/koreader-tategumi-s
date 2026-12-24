--[[--
The list a book was opened from (recent books, favorites, search results), to show it
again when the book is closed.
]]

local Origin = {}

local restore

-- Returns the callback to close a list with, when a book is opened from it.
-- The list is the one that ui[module][method](ui[module], argument) shows.
function Origin.wrap(menu, module, method, argument)
    return function()
        if not menu.ui.document then
            local page = menu.page
            restore = function(ui)
                ui[module][method](ui[module], argument)
                local list = ui[module].booklist_menu
                if list and page and page > 1 and page <= list.page_num then
                    list:onGotoPage(page)
                end
            end
        end
        menu.close_callback()
    end
end

-- The file manager has just been shown
function Origin.onFileManagerShown(ui)
    local func = restore
    restore = nil
    if func then func(ui) end
end

return Origin
