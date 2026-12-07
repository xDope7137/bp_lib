--[[
    Core.Inventory.AllowStash (0.16.1): a server script lets one player open one stash, once, within 10
    seconds. The player's client then opens it with Core.Inventory.OpenStash. Names in
    Config.StashesOpenToAll (shared/config.lua) need no AllowStash.
]]

local ALLOW_MS = 10000
local LINE_MS = 10000       -- at most one "not opened" line in this time
local allowed = {}          -- [src][stash name] = { till, weight, slots }
local names, prefixes = {}, {}
local lastLine

local function clean(text)
    return (tostring(text):sub(1, 80):gsub('[%c%^]', '?'))
end

local function readList()
    local list = Config.StashesOpenToAll
    if list == nil then return end
    if type(list) ~= 'table' then
        print("^1[bp_lib] Config.StashesOpenToAll must be a list, like { 'trash_can', 'locker_*' }. Ignored.^0")
        return
    end
    local used = {}
    for _, entry in pairs(list) do
        local name = type(entry) == 'string' and entry:match('^%s*(.-)%s*$') or ''
        local prefix = name:match('^([^%*]+)%*$')
        if prefix and #prefix >= 3 then
            prefixes[#prefixes + 1] = prefix
            used[#used + 1] = clean(name)
        elseif name ~= '' and not name:find('*', 1, true) then
            names[name] = true
            used[#used + 1] = clean(name)
        else
            print(("^1[bp_lib] Config.StashesOpenToAll: '%s' is ignored. Use a full stash name, or at least 3 letters and one * at the end.^0"):format(clean(entry)))
        end
    end
    if #used > 0 then
        print(('^3[bp_lib] Config.StashesOpenToAll: any player, cheaters too, can open these from anywhere: %s^0'):format(table.concat(used, ', ')))
    end
end
readList()

local function listed(name)
    if names[name] then return true end
    for _, prefix in ipairs(prefixes) do
        if name:sub(1, #prefix) == prefix then return true end
    end
    return false
end

--- Lets player src open stash `name` once in the next 10 seconds. Call it after your own checks, right before
--- the client calls OpenStash. maxWeight and slots, when given, win over what the client sends.
function AllowStash(src, name, maxWeight, slots)
    src = tonumber(src)
    if not src or src <= 0 or not GetPlayerName(src) or type(name) ~= 'string' or name == '' then return false end
    local now, mine = GetGameTimer(), allowed[src] or {}
    for other, a in pairs(mine) do
        if now > a.till then mine[other] = nil end
    end
    mine[name] = { till = now + ALLOW_MS, weight = tonumber(maxWeight), slots = tonumber(slots) }
    allowed[src] = mine
    return true
end

--- For the inventory files: may src open `name` now? -> { weight, slots } (either may be nil) or nil.
--- Uses the permission up, unless keep is true.
function StashAllowed(src, name, keep)
    src = tonumber(src)
    local mine = allowed[src]
    local a = mine and mine[name]
    if a and not keep then mine[name] = nil end
    if a and GetGameTimer() <= a.till then return a end
    if listed(name) then return {} end
    local now = GetGameTimer()
    if not lastLine or now - lastLine >= LINE_MS then
        lastLine = now
        print(("^3[bp_lib] Stash '%s' was not opened for player %s: no server script allowed it. Update the script it belongs to. If that script is not from BP Development, see Config.StashesOpenToAll in bp_lib/shared/config.lua.^0"):format(clean(name), tostring(src)))
    end
    return nil
end

AddEventHandler('playerDropped', function() allowed[source] = nil end)

function AttachStashes(core)
    if core.Inventory then core.Inventory.AllowStash = AllowStash end
end
