-- Builds the library's tabs from the configured folders.
--
-- A tab ("section") is { name, titles }, plus resume = true for Continue and
-- browse = true for Files.
-- A title is { name, path, files }, plus dir = path when it's a folder. It is either a
-- folder directly inside a library folder (with every media file under it) or a loose file.
local utils = require 'mp.utils'
local app = require 'app'
local fs = require 'fs'
local history = require 'history'

local catalog = {}

-- "The.Devils.1971.BFI.Upscale.1080p..." -> "The Devils (1971)"
function catalog.pretty_name(name)
    local s = name:gsub('[._-]', ' '):gsub('%s+', ' ')
    local title, year = s:match('^(.-)%s+[%(%[]?(%d%d%d%d)%f[^%d]')
    -- "Na Willa (Ryan Adriandhy, 2026)": drop the bracket still open before the year
    title = title and title:gsub('%s*[%(%[][^%)%]]*$', ''):gsub('[%s,]+$', '')
    if title and title ~= '' and tonumber(year) >= 1900 and tonumber(year) <= 2099 then
        s = title .. ' (' .. year .. ')'
    else
        s = s:gsub('%s%d%d%d%d?p%f[^%w].*$', '') -- drop "1080p ..." and what follows
    end
    local capitalised = (' ' .. s):gsub(' (%l)', function(c) return ' ' .. c:upper() end)
    return capitalised:sub(2)
end

local function file_title(root, name)
    local path = utils.join_path(root, name)
    return { name = catalog.pretty_name(fs.basename(name)), path = path, files = { path } }
end

local function folder_title(root, name)
    local path = utils.join_path(root, name)
    local files = fs.collect(path)
    if #files == 0 then return nil end
    -- a movie folder with one video is named after the file, so renaming the file renames it
    -- (not in Series: a show with one episode keeps its folder's name)
    local is_movie = #files == 1 and root:match('/[Mm]ovies$')
    local shown = is_movie and fs.basename(files[1]) or name
    return { name = catalog.pretty_name(shown), path = path, dir = path, files = files }
end

local function titles_in(root)
    local titles = {}
    for _, name in ipairs(utils.readdir(root, 'files') or {}) do
        if fs.is_media(name) then titles[#titles + 1] = file_title(root, name) end
    end
    for _, name in ipairs(utils.readdir(root, 'dirs') or {}) do
        if name:sub(1, 1) ~= '.' then titles[#titles + 1] = folder_title(root, name) end
    end
    -- a folder's modified time changes when files are added to it
    for _, title in ipairs(titles) do
        local info = utils.file_info(title.path)
        title.added = info and info.mtime or 0
    end
    return titles
end

local function by_name(a, b)
    return fs.natural_key(a.name) < fs.natural_key(b.name)
end

-- The orders `s` cycles through in the Movies / Series tabs; ties fall back to A–Z
catalog.ORDERS = {
    { name = 'A–Z', before = by_name },
    { name = 'Recently added', before = function(a, b)
        if a.added ~= b.added then return a.added > b.added end
        return by_name(a, b)
    end },
    { name = 'Recently played', before = function(a, b)
        local pa, pb = history.played_at(a), history.played_at(b)
        if pa ~= pb then return pa > pb end
        return by_name(a, b)
    end },
}

-- The chosen order is kept in <cache>/order, as its index in ORDERS
local order_file = app.cache_dir .. '/order'

local function load_order()
    local f = io.open(order_file, 'r')
    if not f then return 1 end
    local i = tonumber(f:read('*l'))
    f:close()
    return catalog.ORDERS[i or 0] and i or 1
end

catalog.order = load_order()

-- Sort every library tab (not Continue or Files) by the current order
function catalog.sort(sections)
    for _, section in ipairs(sections) do
        if not section.resume and not section.browse then
            table.sort(section.titles, catalog.ORDERS[catalog.order].before)
        end
    end
end

-- A temporary tab showing any folder as a library (v in the Files tab); dir = that folder
function catalog.folder_section(dir)
    local section = { name = dir:match('([^/]+)$') or dir, titles = titles_in(dir), dir = dir }
    catalog.sort({ section })
    return section
end

-- Switch to the next order, remember it and re-sort
function catalog.next_order(sections)
    catalog.order = catalog.order % #catalog.ORDERS + 1
    local f = io.open(order_file, 'w')
    if f then
        f:write(catalog.order)
        f:close()
    end
    catalog.sort(sections)
end

-- Titles with a last played file, most recently played first
local function continue_tab(sections)
    local started = {}
    for _, section in ipairs(sections) do
        for _, title in ipairs(section.titles) do
            if history.last_played(title) then started[#started + 1] = title end
        end
    end
    if #started == 0 then return nil end
    table.sort(started, function(a, b) return history.played_at(a) > history.played_at(b) end)
    return { name = 'Continue', titles = started, resume = true }
end

-- Continue first, one tab per library folder name (same-named folders share a tab), Files last
function catalog.scan()
    local sections, section_named = {}, {}
    for _, root in ipairs(app.roots) do
        local name = root:match('([^/]+)$') or root
        local section = section_named[name:lower()]
        if not section then
            section = { name = name, titles = {} }
            section_named[name:lower()] = section
            sections[#sections + 1] = section
        end
        for _, title in ipairs(titles_in(root)) do section.titles[#section.titles + 1] = title end
    end
    catalog.sort(sections)

    local continue = continue_tab(sections)
    if continue then table.insert(sections, 1, continue) end
    sections[#sections + 1] = { name = 'Files', titles = {}, browse = true }
    return sections
end

return catalog
