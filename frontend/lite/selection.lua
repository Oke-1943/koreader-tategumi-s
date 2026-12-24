--[[--
What a long press on the text of an EPUB (& co) leads to: the selection stays, with a
handle to drag at each of its ends, and a sheet shows its meaning and what can be done
with it. The dictionary can be turned off from there: nothing is searched then.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local Notification = require("ui/widget/notification")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local util = require("util")
local tr = require("lite/tr")
local Screen = Device.screen

local MAX_LOOKUP_CHARS = 24
local MAX_TEXT_LINES = 6

local Selection = InputContainer:extend{
    name = "lite_selection",
    highlight = nil, -- ReaderHighlight
    results = nil, -- of the dictionary
}

-- Whether this can be used for what is being selected
function Selection.canHandle(highlight)
    local text = highlight.selected_text
    if not (highlight.ui.rolling and Device:isTouchDevice() and text and text.pos0 and text.pos1) then
        return false
    end
    -- (people may have asked for something to be done at once)
    if highlight.is_word_selection and G_reader_settings:nilOrFalse("highlight_action_on_single_word") then
        return true
    end
    return G_reader_settings:readSetting("default_highlight_action", "ask") == "ask"
end

function Selection.isDictionaryEnabled()
    return G_reader_settings:nilOrTrue("lite_dictionary")
end

-- Returns the text of a range, without the ruby
function Selection.getText(document, pos0, pos1)
    return document:getTextFromXPointers(pos0, pos1, false) or ""
end

function Selection.open(highlight)
    local selection = Selection:new{ highlight = highlight }
    local selected = highlight.selected_text
    selection:select(selected.pos0, selected.pos1)
    selection:lookup(function(cancelled)
        if cancelled then
            highlight:clear()
        elseif highlight.selected_text then
            selection:build()
            UIManager:show(selection)
        end
    end)
end

function Selection:init()
    self.document = self.highlight.ui.document
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.knob = Screen:scaleBySize(7)
    self.reach = Screen:scaleBySize(38)
    self.ges_events = {}
    for name, ges in pairs{
        Tap = "tap", Pan = "pan", PanRelease = "pan_release", Swipe = "swipe",
        Hold = "hold", HoldPan = "hold_pan", HoldRelease = "hold_release",
    } do
        self.ges_events[name] = { GestureRange:new{ ges = ges, range = self.dimen } }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
end

-- Selection

function Selection:select(pos0, pos1)
    local highlight = self.highlight
    local boxes = self.document:getScreenBoxesFromPositions(pos0, pos1, true)
    highlight.is_word_selection = false
    highlight.selected_text = {
        text = Selection.getText(self.document, pos0, pos1),
        pos0 = pos0,
        pos1 = pos1,
        sboxes = boxes,
        is_exact = true, -- (not to be extended to the punctuation around it)
    }
    -- Not drawn by crengine, which would show each word apart
    self.document:clearSelection()
    highlight.view.highlight.temp = { [highlight.hold_pos.page] = boxes }

    self.handles = {}
    if #boxes == 0 then return end
    local first, last = boxes[1], boxes[#boxes]
    self.vertical = self.document:isVerticalAtPosition(first:center())
    -- { x, y }: the point to hold, between the lines; { char_x, char_y }: the character that it moves
    local half = math.floor(self.knob / 2)
    if self.document:isXPointerInCurrentPage(pos0) then
        self.handles.first = self.vertical
            and { x = first.x + first.w + half, y = first.y,
                  char_x = first.x + first.w / 2, char_y = first.y + 2 }
            or { x = first.x, y = first.y - half, char_x = first.x + 2, char_y = first.y + first.h / 2 }
    end
    if self.document:isXPointerInCurrentPage(pos1) then
        self.handles.last = self.vertical
            and { x = last.x - half, y = last.y + last.h,
                  char_x = last.x + last.w / 2, char_y = last.y + last.h - 2 }
            or { x = last.x + last.w, y = last.y + last.h + half,
                 char_x = last.x + last.w - 2, char_y = last.y + last.h / 2 }
    end
end

-- The part of the screen with the selection and its handles
function Selection:getArea()
    local boxes = self.highlight.selected_text and self.highlight.selected_text.sboxes
    if not boxes or #boxes == 0 then return end
    local area = Geom.boundingBox(boxes)
    local margin = 3 * self.knob
    return Geom:new{ x = area.x - margin, y = area.y - margin, w = area.w + 2 * margin, h = area.h + 2 * margin }
        :intersect(self.dimen)
end

function Selection:startDrag(pos)
    local best, best_distance
    for name, handle in pairs(self.handles) do
        -- The selected character itself can be held as well
        local distance = math.min(pos:distance(Geom:new{ x = handle.x, y = handle.y }),
                                  pos:distance(Geom:new{ x = handle.char_x, y = handle.char_y }))
        if distance <= self.reach and (not best or distance < best_distance) then
            best, best_distance = name, distance
        end
    end
    if not best then return false end
    local handle, text = self.handles[best], self.highlight.selected_text
    self.drag = {
        -- The finger stays beside the character that it moves
        dx = handle.char_x - pos.x, dy = handle.char_y - pos.y,
        anchor = best == "first" and text.pos1 or text.pos0,
        anchor_is_end = best == "first",
        -- Kept if the finger goes past the other end
        other = best == "first" and text.pos0 or text.pos1,
    }
    -- Everything can be selected, also what is below the sheet
    if self[1] then
        local sheet = self.sheet.dimen
        self[1] = nil
        UIManager:setDirty(self.highlight.dialog, "ui", sheet)
    end
    return true
end

function Selection:dragTo(pos)
    local drag = self.drag
    local point = Geom:new{ x = pos.x + drag.dx, y = pos.y + drag.dy, w = 0, h = 0 }
    local word = self.document:getWordFromPosition(self.highlight.view:screenToPageTransform(point), true)
    if not (word and word.pos0 and word.pos1) then return end
    local pos0, pos1
    if drag.anchor_is_end then
        pos0, pos1 = word.pos0, drag.anchor
        if self.document:compareXPointers(pos0, pos1) ~= 1 then
            pos0, pos1 = drag.anchor, word.pos1
        end
    else
        pos0, pos1 = drag.anchor, word.pos1
        if self.document:compareXPointers(pos0, pos1) ~= 1 then
            pos0, pos1 = word.pos0, drag.anchor
        end
    end
    local text = self.highlight.selected_text
    if self.document:compareXPointers(pos0, pos1) ~= 1 or (pos0 == text.pos0 and pos1 == text.pos1) then return end
    local before = self:getArea()
    self:select(pos0, pos1)
    local area = self:getArea()
    UIManager:setDirty(self.highlight.dialog, "ui", before and area and before:combine(area) or before or area)
end

function Selection:endDrag(pos)
    self:dragTo(pos)
    self.drag = nil
    self:lookup(function(cancelled)
        if self.closed then return end
        if cancelled then self.results = nil end
        self:build()
        UIManager:setDirty(self, function() return "ui", self.sheet.dimen end)
    end)
end

-- Dictionary

function Selection:lookup(callback)
    self.results = nil
    local dictionary = self.highlight.ui.dictionary
    local word = dictionary:cleanSelection(util.cleanupSelectedText(self.highlight.selected_text.text))
    if not Selection.isDictionaryEnabled() or word == "" or word:find("\n") or word:find("。", 1, true) or word:find("、", 1, true)
            or #util.splitToChars(word) > MAX_LOOKUP_CHARS then
        callback()
        return
    end
    self.word = word
    Trapper:wrap(function()
        local results = dictionary:startSdcv(word, dictionary.enabled_dict_names, false)
        if results.lookup_cancelled or (results[1] and results[1].lookup_cancelled) then
            callback(true)
            return
        end
        self.results = results
        callback()
    end)
end

function Selection:getDefinition()
    local parts, length = {}, 0
    for _, result in ipairs(self.results) do
        local text = util.htmlToPlainTextIfHtml(result.definition):gsub("^%s+", "")
        if result.no_result then
            text = tr("Not in the dictionaries.", "辞書にない語です。")
        elseif result.word ~= self.word then
            text = result.word .. "\n" .. text
        end
        table.insert(parts, text)
        length = length + #text
        if length > 1500 then break end -- (more than what fits)
    end
    return (util.fixUtf8(table.concat(parts, "\n"):sub(1, 3000), ""))
end

-- Sheet

function Selection:build()
    if self[1] then self[1]:free() end
    local padding = Size.padding.large
    local width = self.dimen.w
    local content = VerticalGroup:new{ align = "left" }
    local text_widget
    if self.results then
        local found = not self.results[1].no_result
        local more = TextWidget:new{
            text = found and tr("More ▸", "全文 ▸") or "",
            face = Font:getFace("cfont", 16),
        }
        local title = TextWidget:new{
            text = self.word,
            face = Font:getFace("cfont", 20),
            bold = true,
            max_width = width - 3 * padding - more:getSize().w,
        }
        local face = Font:getFace("cfont", 17)
        text_widget = TextBoxWidget:new{
            text = self:getDefinition(),
            face = face,
            width = width - 2 * padding,
        }
        local line_height = text_widget:getLineHeight()
        local lines = math.min(#text_widget.vertical_string_list, MAX_TEXT_LINES,
            math.max(2, math.floor(self.dimen.h * 0.25 / line_height)))
        text_widget:free()
        text_widget = TextBoxWidget:new{
            text = self:getDefinition(),
            face = face,
            width = width - 2 * padding,
            height = lines * line_height,
            height_adjust = true,
            height_overflow_show_ellipsis = true,
        }
        table.insert(content, VerticalSpan:new{ width = Size.padding.default })
        table.insert(content, HorizontalGroup:new{
            HorizontalSpan:new{ width = padding },
            title,
            HorizontalSpan:new{ width = width - 2 * padding - title:getSize().w - more:getSize().w },
            more,
        })
        table.insert(content, HorizontalGroup:new{ HorizontalSpan:new{ width = padding }, text_widget })
        table.insert(content, VerticalSpan:new{ width = Size.padding.default })
        table.insert(content, LineWidget:new{
            background = Blitbuffer.COLOR_DARK_GRAY,
            dimen = Geom:new{ w = width, h = Size.line.medium },
        })
    end
    table.insert(content, self:buildButtons(width))

    local line = LineWidget:new{
        background = Blitbuffer.COLOR_BLACK,
        dimen = Geom:new{ w = width, h = Size.line.thick },
    }
    self.sheet = FrameContainer:new{ background = Blitbuffer.COLOR_WHITE, bordersize = 0, padding = 0, content }
    -- At the bottom, unless this would hide more of the selection than at the top
    local height = content:getSize().h + Size.line.thick
    local top = 0
    local function hidden(y)
        local total = 0
        for _, box in ipairs(self.highlight.selected_text.sboxes) do
            total = total + math.max(0, math.min(box.y + box.h + 2 * self.knob, y + height) - math.max(box.y - 2 * self.knob, y))
        end
        return total
    end
    if hidden(self.dimen.h - height) <= hidden(0) then
        top = self.dimen.h - height
        table.insert(content, 1, line)
    else
        table.insert(content, line)
    end
    content:resetLayout()
    self[1] = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = top },
        self.sheet,
    }
    self.sheet.dimen = Geom:new{ x = 0, y = top, w = width, h = height }
end

function Selection:buildButtons(width)
    local highlight = self.highlight
    local buttons = {
        { tr("Highlight", "ハイライト"), function() self:leave() highlight:showHighlightPrompt() end },
        { tr("Note", "メモ"), function() self:leave() highlight:addNote() end },
        { tr("Copy", "コピー"), function()
            Device.input.setClipboardText(util.cleanupSelectedText(highlight.selected_text.text))
            self:onClose()
            UIManager:show(Notification:new{ text = tr("Copied.", "コピーした。") })
        end },
        { tr("Search", "検索"), function() self:leave() highlight:onHighlightSearch() end },
        { Selection.isDictionaryEnabled() and tr("Dictionary off", "辞書をオフ") or tr("Dictionary on", "辞書をオン"),
          function() self:toggleDictionary() end },
        { tr("Other", "その他"), function() self:leave() highlight:onShowHighlightMenu() end },
    }
    local button_width = math.floor(width / #buttons)
    -- Keep the labels on one line on narrow screens
    local font_size = 16
    while font_size > 10 do
        local widest = 0
        for _, item in ipairs(buttons) do
            local label = TextWidget:new{ text = item[1], face = Font:getFace("cfont", font_size), bold = true }
            widest = math.max(widest, label:getSize().w)
            label:free()
        end
        if widest <= button_width - 2 * Size.padding.small then break end
        font_size = font_size - 1
    end
    local group = HorizontalGroup:new{}
    for _, item in ipairs(buttons) do
        table.insert(group, Button:new{
            text = item[1],
            width = button_width,
            height = Screen:scaleBySize(46),
            padding = 0,
            padding_h = Size.padding.small,
            bordersize = 0,
            radius = 0,
            text_font_size = font_size,
            callback = item[2],
            show_parent = self,
        })
    end
    return group
end

function Selection:toggleDictionary()
    G_reader_settings:saveSetting("lite_dictionary", not Selection.isDictionaryEnabled())
    G_reader_settings:flush()
    local before = self.sheet.dimen
    self:lookup(function()
        if self.closed then return end
        self:build()
        UIManager:setDirty(self.highlight.dialog, function() return "ui", before:combine(self.sheet.dimen) end)
    end)
end

-- Widget

function Selection:paintTo(bb, x, y)
    InputContainer.paintTo(self, bb, x, y)
    self.dimen.x, self.dimen.y = 0, 0
    local line = Size.line.thick
    for name, handle in pairs(self.handles) do
        local boxes = self.highlight.selected_text.sboxes
        local box = name == "first" and boxes[1] or boxes[#boxes]
        local inside = not (self[1] and self.sheet.dimen:contains(Geom:new{ x = handle.x, y = handle.y, w = 0, h = 0 }))
        if inside then
            if self.vertical then
                bb:paintRect(box.x, name == "first" and box.y - line or box.y + box.h, box.w, line, Blitbuffer.COLOR_BLACK)
            else
                bb:paintRect(name == "first" and box.x - line or box.x + box.w, box.y, line, box.h, Blitbuffer.COLOR_BLACK)
            end
            bb:paintCircle(handle.x, handle.y, self.knob + 2, Blitbuffer.COLOR_WHITE)
            bb:paintCircle(handle.x, handle.y, self.knob, Blitbuffer.COLOR_BLACK)
        end
    end
end

function Selection:onShow()
    UIManager:setDirty(self, function()
        local area = self:getArea()
        return "ui", area and area:combine(self.sheet.dimen) or self.sheet.dimen
    end)
    return true
end

function Selection:onTap(_, ges)
    if self[1] and ges.pos:intersectWith(self.sheet.dimen) then
        if self.results and not self.results[1].no_result then
            -- The whole text
            self:leave()
            self.highlight:lookupDictWord()
        end
    else
        self:onClose()
    end
    return true
end

function Selection:onPan(_, ges)
    if self.drag or self:startDrag(ges.start_pos or ges.pos) then
        self:dragTo(ges.pos)
    end
    return true
end
Selection.onHoldPan = Selection.onPan

function Selection:onPanRelease(_, ges)
    if self.drag then self:endDrag(ges.pos) end
    return true
end
Selection.onHoldRelease = Selection.onPanRelease

function Selection:onSwipe(_, ges)
    if self.drag or self:startDrag(ges.pos) then
        self:endDrag(ges.end_pos or ges.pos)
    end
    return true
end

function Selection:onHold(_, ges)
    if self[1] and ges.pos:intersectWith(self.sheet.dimen) then return true end
    if not self:startDrag(ges.pos) then
        -- Select something else
        self:onClose()
        self.highlight:onHold(nil, ges)
    end
    return true
end

-- Close this, and keep the selection for what comes next
function Selection:leave()
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
end

function Selection:onClose()
    self:leave()
    self.highlight:clear()
    return true
end
Selection.onScreenResize = Selection.onClose

function Selection:onCloseWidget()
    local area = self:getArea()
    UIManager:setDirty(nil, "ui", self[1] and (area and area:combine(self.sheet.dimen) or self.sheet.dimen) or area)
end

return Selection
