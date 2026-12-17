--[[
    Client-only helpers (see shared/helpers.lua). client/main.lua copies them onto Core.
]]

-- ------------------------------------------------------------------ notify --

--- Notifies with a locale key of the calling script. kind: 'info' (default), 'success',
--- 'error', 'warning'.
function Helpers.NotifyKey(key, kind, ...)
    if Core and Core.Notify then Core.Notify(locale(key, ...), nil, kind or 'info') end
end

-- -------------------------------------------------------------------- menu --

-- onSelect for the menus that only know events (qb, nh-context, ps-ui). A row with onSelect
-- gets this local event and its number instead of its own event; its own event follows after.
local menuRows = {}

AddEventHandler('bp_lib:menu:picked', function(id)
    if type(id) == 'table' then id = id[1] end
    local row = menuRows[id]
    if not row then return end
    menuRows = {}
    Wait(50) -- the menu closes itself after the event; onSelect may open the next one
    local v = row.option
    v.onSelect(v.args)
    if not v.event then return end
    local send = v.isServer and TriggerServerEvent or TriggerEvent
    if row.spread then send(v.event, table.unpack(v.args or {})) else send(v.event, v.args) end
end)

--- Used by client/menu/ only. Starts a new menu and returns a function that gives each option's
--- event, args and isServer. spread: this menu hands an event its args one by one.
function Helpers.MenuPicks(spread)
    local rows = {}
    menuRows = rows
    return function(option)
        if not option.onSelect or option.disabled then return option.event, option.args, option.isServer end
        rows[#rows + 1] = { option = option, spread = spread }
        return 'bp_lib:menu:picked', { #rows }, false
    end
end

-- ------------------------------------------------------------------ locale --

local uiCache = {}  -- [resource][prefix list] = { key = text }

--- Every key in the calling script's locales/en.json, translated to the server language,
--- for its NUI. prefixes (optional): only keys starting with one of them, like { 'ui_', 'err_' }.
function Helpers.UILocale(prefixes)
    local res = Helpers.Caller()
    local id = type(prefixes) == 'table' and table.concat(prefixes, '|') or '*'
    uiCache[res] = uiCache[res] or {}
    if uiCache[res][id] then return uiCache[res][id] end
    local out = {}
    local ok, keys = pcall(json.decode, LoadResourceFile(res, 'locales/en.json') or '{}')
    for key in pairs(ok and type(keys) == 'table' and keys or {}) do
        local take = type(prefixes) ~= 'table'
        if not take then
            for _, p in ipairs(prefixes) do
                if key:sub(1, #p) == p then take = true; break end
            end
        end
        if take then out[key] = locale(key) end
    end
    uiCache[res][id] = out
    return out
end

AddEventHandler('onClientResourceStop', function(res) uiCache[res] = nil end)

-- --------------------------------------------------------------- streaming --

--[[
    The game counts a streaming request against the script whose runtime called the native. These
    helpers run inside bp_lib, so the request is bp_lib's, and a SetModelAsNoLongerNeeded in the
    calling script never frees it (it only drops the caller's own requests). Before 0.16.0 every model
    another script loaded here stayed in memory under bp_lib until bp_lib stopped (resmon "Streaming").

    So bp_lib keeps its own count, per script:
      - a plain request holds the asset for HOLD_MS after it loads (time to create the entity or play
        the clip; a spawned entity or a playing clip keeps what it uses), then bp_lib lets it go.
        Callers that never release anything are covered by this.
      - keep = true holds it until Core.ReleaseModel / Core.ReleaseAnimDict, or until the script stops.
      - Core.ReleaseModel / Core.ReleaseAnimDict drop the calling script's hold at once.
      - a script that stops loses every hold it had.
    bp_lib calls the release native when no script holds the asset any more.
]]

local HOLD_MS = 10000
local holds = { model = {}, dict = {} }   -- [kind][asset] = { [resource] = { keep, until_ } }
local sweeping = false

local function free(kind, asset)
    if kind == 'model' then SetModelAsNoLongerNeeded(asset) else RemoveAnimDict(asset) end
end

local function drop(kind, asset, res)
    local byRes = holds[kind][asset]
    if not byRes or not byRes[res] then return end
    byRes[res] = nil
    if next(byRes) == nil then
        holds[kind][asset] = nil
        free(kind, asset)
    end
end

--- Ends every timed hold that ran out. -> true while any timed hold is left.
local function sweep(now)
    local left = false
    for kind, list in pairs(holds) do
        for asset, byRes in pairs(list) do
            for res, h in pairs(byRes) do
                if not h.keep and h.until_ then
                    if now >= h.until_ then drop(kind, asset, res) else left = true end
                elseif not h.keep then
                    left = true      -- still loading
                end
            end
        end
    end
    return left
end
Helpers._streamSweep, Helpers._streamHolds = sweep, holds     -- tests only

local function startSweep()
    if sweeping or not CreateThread then return end
    sweeping = true
    CreateThread(function()
        repeat Wait(1000) until not sweep(GetGameTimer())
        sweeping = false
    end)
end

-- Takes (or refreshes) the caller's hold before the request, so a request that times out is freed too.
local function hold(kind, asset, res, keep)
    local list = holds[kind]
    list[asset] = list[asset] or {}
    local h = list[asset][res] or {}
    h.keep = h.keep or keep == true
    h.until_ = nil
    list[asset][res] = h
    return h
end

local function loaded(h)
    if not h.keep then
        h.until_ = GetGameTimer() + HOLD_MS
        startSweep()
    end
end

--- Loads a model (name or hash). Returns the hash once loaded, or nil when the model does
--- not exist or did not load within `timeout` ms (5000 when left out). Needs a thread.
--- bp_lib holds the model for 10 s after it loads; keep = true holds it until Core.ReleaseModel.
function Helpers.RequestModel(model, timeout, keep)
    local hash = type(model) == 'number' and model or joaat(tostring(model))
    if not IsModelInCdimage(hash) or not IsModelValid(hash) then return nil end
    local h = hold('model', hash, Helpers.Caller(), keep)
    RequestModel(hash)
    local deadline = GetGameTimer() + (timeout or 5000)
    while not HasModelLoaded(hash) do
        if GetGameTimer() > deadline then loaded(h) return nil end
        Wait(10)
    end
    loaded(h)
    return hash
end

--- Loads an animation dictionary. true once loaded, false when it does not exist or did
--- not load within `timeout` ms (5000 when left out). Needs a thread.
--- bp_lib holds the dictionary for 10 s after it loads; keep = true holds it until Core.ReleaseAnimDict.
function Helpers.RequestAnimDict(dict, timeout, keep)
    if type(dict) ~= 'string' or not DoesAnimDictExist(dict) then return false end
    local h = hold('dict', dict, Helpers.Caller(), keep)
    RequestAnimDict(dict)
    local deadline = GetGameTimer() + (timeout or 5000)
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > deadline then loaded(h) return false end
        Wait(10)
    end
    loaded(h)
    return true
end

--- Drops the calling script's hold on a model loaded with Core.RequestModel (name or hash).
function Helpers.ReleaseModel(model)
    local hash = type(model) == 'number' and model or joaat(tostring(model))
    drop('model', hash, Helpers.Caller())
end

--- Drops the calling script's hold on a dictionary loaded with Core.RequestAnimDict.
function Helpers.ReleaseAnimDict(dict)
    if type(dict) == 'string' then drop('dict', dict, Helpers.Caller()) end
end

AddEventHandler('onClientResourceStop', function(res)
    for kind, list in pairs(holds) do
        for asset, byRes in pairs(list) do
            if byRes[res] then drop(kind, asset, res) end
        end
    end
end)

-- -------------------------------------------------------------------- keys --
-- (0.17.0, owner 2026-12-01) A mode that takes the keyboard for a while (a photo mode, a walk mode) says so here.
-- A key binding (RegisterKeyMapping) fires whatever controls are disabled, so every BP script that acts on a
-- binding asks KeysTaken() first and skips its key while another script holds them.

local keysBy = {}  -- [resource] = true

--- The calling script holds the keys until FreeKeys() or until it stops.
function Helpers.TakeKeys()
    keysBy[Helpers.Caller()] = true
end

--- The calling script lets the keys go.
function Helpers.FreeKeys()
    keysBy[Helpers.Caller()] = nil
end

--- The name of another script that holds the keys now, or nil. A script never sees its own hold.
function Helpers.KeysTaken()
    local me = Helpers.Caller()
    for res in pairs(keysBy) do
        if res ~= me then return res end
    end
    return nil
end

AddEventHandler('onClientResourceStop', function(res) keysBy[res] = nil end)

Helpers.Client = { 'NotifyKey', 'UILocale', 'RequestModel', 'RequestAnimDict', 'ReleaseModel', 'ReleaseAnimDict',
    'TakeKeys', 'FreeKeys', 'KeysTaken' }
