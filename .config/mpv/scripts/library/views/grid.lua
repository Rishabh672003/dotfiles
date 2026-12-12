-- A tab's titles as a grid of 16:9 thumbnails (Continue, Movies, Series, ...).
local app = require 'app'
local fs = require 'fs'
local canvas = require 'canvas'
local catalog = require 'catalog'
local history = require 'history'
local nav = require 'nav'
local actions = require 'actions'
local header = require 'views.header'

local grid = {}

local C, MARGIN = canvas.colors, canvas.MARGIN
local TOP = 100
local GAP = 24
local MIN_TILE_W = 260
local CAPTION_H = 64 -- name and caption under each thumbnail

-- "12 files", "12 files  ·  resume", or on the Continue tab "resume 3 of 12"
local function caption(title, on_continue_tab)
    for _, file in ipairs(title.files) do
        if fs.is_incomplete(file) then return 'downloading' end
    end
    local count = #title.files > 1 and (#title.files .. ' files') or ''
    local last = history.last_played(title)
    if not last then return count end
    if on_continue_tab then
        if #title.files == 1 then return 'resume' end
        return ('resume %d of %d'):format(fs.index_of(title.files, last), #title.files)
    end
    return count .. (count ~= '' and '  ·  ' or '') .. 'resume'
end

-- Where the grid stops, above the key hints
local function bottom(c)
    return c.h - 52
end

-- Columns and tile size that fill the page width, and how many whole rows fit
local function layout(c, count)
    local width = c.w - 2 * MARGIN
    local cols = math.max(2, math.min(8, math.floor((width + GAP) / (MIN_TILE_W + GAP))))
    local tile_w = (width - (cols - 1) * GAP) / cols
    local tile_h = tile_w * 9 / 16
    -- the last row doesn't need the space under its caption
    local height = bottom(c) - TOP + (CAPTION_H - 50)
    local rows, visible_h = canvas.rows_with_peek(height, tile_h + CAPTION_H, math.ceil(count / cols))
    return cols, rows, tile_w, tile_h, TOP + math.min(visible_h, bottom(c) - TOP)
end

-- Scroll so the selected row is on screen
local function scroll_to_selection(rows, cols)
    local ui = app.ui
    local row = math.floor((ui.sel - 1) / cols)
    if row < ui.top then
        ui.top = row
    elseif row >= ui.top + rows then
        ui.top = row - rows + 1
    end
end

local function draw_tile(c, i, title, x, y, w, h, on_continue_tab)
    local selected = i == app.ui.sel
    if selected then c:frame(x, y, w, h, C.accent, 3) end
    c:poster(title, x, y, w, h)
    if y + h + 50 <= c.cover_y then -- a tile cut off at the bottom has no caption
        c:text(x, y + h + 10, title.name, { bold = selected, clip = w })
        c:text(x, y + h + 32, caption(title, on_continue_tab), { size = 13, color = C.muted })
    end
    c:on_click(x, y, w, math.min(h + 50, c.cover_y - y), function() actions.click_item(i) end)
end

-- Under the tabs: which titles are on screen, and (in library tabs) the order, clickable
local function draw_status(c, section, first, last, total)
    local y = TOP - 16
    if total > 0 then
        c:text(MARGIN, y, ('%d–%d of %d'):format(first, last, total), { size = 13, align = 'left', color = C.muted })
    end
    if section.resume then return end
    local label = 'Sorted by ' .. catalog.ORDERS[catalog.order].name .. '   ( s )'
    c:text(c.w - MARGIN, y, label, { size = 13, align = 'right', color = C.muted })
    c:on_click(c.w - MARGIN - 220, y - 12, 220, 24, actions.next_order)
end

function grid.draw(c)
    local ui = app.ui
    local section = nav.section()
    local items = nav.items()
    ui.sel = math.max(1, math.min(ui.sel, #items))

    local cols, rows, tile_w, tile_h, grid_bottom = layout(c, #items)
    ui.cols = cols
    scroll_to_selection(rows, cols)

    local first = ui.top * cols + 1
    local last = math.min(#items, first + rows * cols - 1)
    draw_status(c, section, first, last, #items)
    c:scrollbar(c.w - MARGIN / 2 - 2, TOP, bottom(c) - TOP, rows, math.ceil(#items / cols), ui.top)

    -- the full rows, plus the next row cut off at the bottom so it's clear there's more
    c.cover_y = grid_bottom
    for i = first, math.min(#items, last + cols) do
        local slot = i - first
        local x = MARGIN + (slot % cols) * (tile_w + GAP)
        local y = TOP + math.floor(slot / cols) * (tile_h + CAPTION_H)
        if y < c.cover_y then draw_tile(c, i, items[i], x, y, tile_w, tile_h, section.resume) end
    end
    c.cover_y = math.huge

    if #items == 0 then c:message(ui.search ~= '' and 'No matches' or 'Nothing here yet') end
    if ui.searching then
        c:hint(header.SEARCH_HINT)
    else
        c:hint('arrows / hjkl move     Enter ' .. (section.resume and 'resume' or 'open')
            .. '     r resume     i info     c copy     s sort     / search     (Shift+)Tab section     Ctrl+r refresh     Esc ' .. (section.dir and 'back to Files' or 'close'))
    end
end

return grid
