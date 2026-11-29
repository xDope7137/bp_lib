--[[
    Core.Minigame (0.16.0): small timed games drawn with natives, in the look of bp_lib's progress bar.

        local won, res = Core.Minigame.Play('skillcheck', { rounds = 4, difficulty = 'medium',
            anim = { dict = 'mp_common', clip = 'givetake1_a', flag = 49 } })
        -- res = { reason = 'won' | 'failed' | 'cancelled' | 'busy' | 'unknown_game' | 'dead' | 'stopped'
        --         | 'timeout', misses = n, ms = n }

    The runner (this file) does everything that is the same for every game: one game at a time on the
    client, the animation through Core.Anim, controls blocked every frame, the cancel key, ending on death,
    ragdoll, falling, swimming or cuffs, a hard time cap, the owner script or bp_lib stopping, cleanup.
    A game only plays: client/minigame/<name>.lua returns { label, Run = function(ctx, opts) -> won, misses }.
    Its Run runs in its own thread, calls Wait(0) once per frame and leaves as soon as ctx.stop() is true.
    ctx has the drawing helpers (the bp look) and the key reads, so a new game is a short file.

    Other scripts add games with Core.Minigame.Register(name, game). A game registered by a resource is
    dropped when that resource stops (a running one ends as 'stopped').
]]

local MG = { Version = 1 }
Core.Minigame = MG

local BUILTIN = { 'skillcheck', 'sequence' }
local LIMIT_MS = 120000                 -- the default hard cap of one game
local MIN_LIMIT, MAX_LIMIT = 100, 600000
local MAX_ROUNDS = 20
local DIFFICULTY = { easy = true, medium = true, hard = true }

-- Controls left on while a game runs: looking around, chat, push to talk. Everything else is off, the
-- game reads its keys with IsDisabledControlJustPressed.
local KEEP = { 1, 2, 245, 249 }

-- Keys a game can read. Name = { control, the ~INPUT_~ token that shows the player's own binding }.
local KEYS = {
    E = { 38, 'INPUT_PICKUP' },
    Q = { 44, 'INPUT_COVER' },
    W = { 32, 'INPUT_MOVE_UP_ONLY' },
    S = { 33, 'INPUT_MOVE_DOWN_ONLY' },
    A = { 34, 'INPUT_MOVE_LEFT_ONLY' },
    D = { 35, 'INPUT_MOVE_RIGHT_ONLY' },
    SPACE = { 22, 'INPUT_JUMP' },
    ENTER = { 191, 'INPUT_FRONTEND_RDOWN' },
    UP = { 172, 'INPUT_CELLPHONE_UP' },
    DOWN = { 173, 'INPUT_CELLPHONE_DOWN' },
    LEFT = { 174, 'INPUT_CELLPHONE_LEFT' },
    RIGHT = { 175, 'INPUT_CELLPHONE_RIGHT' },
}
MG.Keys = {}
for name in pairs(KEYS) do MG.Keys[#MG.Keys + 1] = name end
table.sort(MG.Keys)

local games = {}   -- [name] = { name, label, Run, owner, builtin }
local cur = nil    -- the running game

local function owner() return GetInvokingResource() or GetCurrentResourceName() end

local function style()
    local s = Config.MinigameStyle or {}
    return {
        font = s.font or 4, scale = s.scale or 0.36,
        text = s.text or { 255, 255, 255 }, back = s.back or { 17, 24, 29 }, backAlpha = s.backAlpha or 220,
        track = s.track or { 255, 255, 255 }, fill = s.fill or { 86, 229, 184 }, miss = s.miss or { 240, 98, 98 },
        zone = s.zone or s.fill or { 86, 229, 184 }, mark = s.mark or { 255, 255, 255 },
        x = s.x or 0.5, y = s.y or 0.8, width = s.width or 0.2,
        cancelText = s.cancelText or 'Cancel', hitText = s.hitText or 'Hit',
    }
end

-- ------------------------------------------------------------------- the cancel key --

local keyReady = false
local function ensureKey()
    if keyReady then return end
    keyReady = true
    RegisterCommand('+bp_minigame_cancel', function()
        if cur and cur.opts.canCancel and not cur.reason then cur.reason = 'cancelled' end
    end, false)
    RegisterCommand('-bp_minigame_cancel', function() end, false)
    RegisterKeyMapping('+bp_minigame_cancel', 'Cancel minigame', 'keyboard', Config.MinigameCancelKey or 'X')
end

local function cancelToken()
    local hash = joaat('+bp_minigame_cancel') | 0x80000000
    return ('~INPUT_%08X~'):format(hash & 0xFFFFFFFF)
end

-- --------------------------------------------------------------------------- ctx --

local function upper(name) return type(name) == 'string' and name:upper() or nil end

-- The table a game's Run gets. Every helper is a no-op (or false) once the game is over, so a game that
-- is late to see ctx.stop() never draws or reads a key after the runner returned.
local function makeCtx(me)
    local S = me.S
    local ctx = { difficulty = me.opts.difficulty, style = S, keys = MG.Keys }
    local widths = {}

    local function over() return me.over or me.reason ~= nil end

    local function width(str, scale)
        local id = scale .. '|' .. str
        if widths[id] then return widths[id] end
        BeginTextCommandGetWidth('STRING')
        AddTextComponentSubstringPlayerName(str)
        SetTextFont(S.font)
        SetTextScale(0.0, scale)
        local w = EndTextCommandGetWidth(true)
        widths[id] = w
        return w
    end

    local function rect(x, y, w, h, c, a)
        DrawRect(x, y, w, h, c[1], c[2], c[3], math.floor(a or 255))
    end

    local function text(str, x, y, scale, c, a, centre, outline)
        SetTextFont(S.font)
        SetTextScale(0.0, scale)
        SetTextColour(c[1], c[2], c[3], math.floor(a or 255))
        SetTextCentre(centre == true)
        if outline ~= false then SetTextOutline() end
        BeginTextCommandDisplayText('STRING')
        AddTextComponentSubstringPlayerName(str)
        EndTextCommandDisplayText(x, y)
    end

    --- true when the game must end now (won or lost does not matter any more): leave Run at once.
    function ctx.stop() return over() end
    --- ms since the game started.
    function ctx.now() return GetGameTimer() - me.start end
    --- the game clock (GetGameTimer).
    function ctx.time() return GetGameTimer() end
    --- math.random, for games that want chance.
    function ctx.random(a, b)
        if a and b then return math.random(a, b) end
        if a then return math.random(a) end
        return math.random()
    end
    --- t[difficulty]: ctx.level({ easy = 1600, medium = 1200, hard = 850 })
    function ctx.level(t) return t[me.opts.difficulty] or t.medium end
    --- counts one miss -> the misses so far (the runner reports them even when the game is cancelled).
    function ctx.miss()
        me.misses = me.misses + 1
        return me.misses
    end
    function ctx.misses() return me.misses end

    --- true when the key (a name of Core.Minigame.Keys) was pressed this frame.
    function ctx.pressed(name)
        if over() then return false end
        local k = KEYS[upper(name)]
        return k ~= nil and IsDisabledControlJustPressed(0, k[1]) == true
    end
    --- the first key of `list` (default: every key) pressed this frame, or nil.
    function ctx.anyPressed(list)
        if over() then return nil end
        for _, name in ipairs(type(list) == 'table' and list or MG.Keys) do
            local k = KEYS[upper(name)]
            if k and IsDisabledControlJustPressed(0, k[1]) then return upper(name) end
        end
        return nil
    end
    --- the text that draws the key as the player has it bound ('~INPUT_JUMP~'), or the name itself.
    function ctx.keyLabel(name)
        local k = KEYS[upper(name)]
        return k and ('~' .. k[2] .. '~') or tostring(name)
    end
    function ctx.isKey(name) return KEYS[upper(name)] ~= nil end

    --- A rectangle (centre x, y; sizes as shares of the screen). colour = { r, g, b }.
    function ctx.rect(x, y, w, h, colour, alpha)
        if over() then return end
        rect(x, y, w, h, colour or S.text, alpha)
    end
    --- Text. o = { scale, colour, alpha, align = 'left' | 'centre' | 'right', outline }
    function ctx.text(str, x, y, o)
        if over() then return end
        o = o or {}
        str = tostring(str)
        local scale = o.scale or S.scale
        local align = o.align or 'left'
        if align == 'right' then x = x - width(str, scale) / 2 end
        text(str, x, y, scale, o.colour or S.text, o.alpha, align ~= 'left', o.outline)
    end
    function ctx.textWidth(str, scale) return width(tostring(str), scale or S.scale) end

    --- A bar: faint track, then `frac` (0..1) filled from the left.
    function ctx.bar(x, y, w, frac, colour, h)
        if over() then return end
        h = h or 0.006
        frac = math.max(0.0, math.min(1.0, frac or 0))
        rect(x, y, w, h, S.track, 48)
        if frac > 0 then rect(x - w / 2 + w * frac / 2, y, w * frac, h, colour or S.fill, 255) end
    end

    --- A row of small squares centred at x: list[i] = 'hit' | 'miss' | 'now' | nil, count squares.
    function ctx.pips(x, y, list, count)
        if over() then return end
        count = count or #list
        local aspect = GetAspectRatio(false)
        if not aspect or aspect <= 0 then aspect = 1.78 end
        local size, gap = 0.005, 0.004
        local total = count * size + (count - 1) * gap
        for i = 1, count do
            local px = x - total / 2 + size / 2 + (i - 1) * (size + gap)
            local s = list[i]
            local c, a = S.track, 60
            if s == 'hit' then c, a = S.fill, 255
            elseif s == 'miss' then c, a = S.miss, 255
            elseif s == 'now' then c, a = S.text, 220 end
            rect(px, y, size, size * aspect, c, a)
        end
    end

    --- The plate every game sits on: title (left), `right` text (right, in the fill colour), a content
    --- area `height` tall, and the key hints (`hint`, then the cancel key when the game can be cancelled).
    --- p = { title, right, height, width, hint } -> { x, y, left, right, width, top, bottom } of the content.
    function ctx.panel(p)
        p = p or {}
        local title = tostring(p.title or me.opts.title)
        local right = p.right ~= nil and tostring(p.right) or nil
        local hints = {}
        if p.hint then hints[#hints + 1] = tostring(p.hint) end
        if me.opts.canCancel then hints[#hints + 1] = me.cancelHint end
        local hint = table.concat(hints, '    ')
        local hs = S.scale * 0.8
        local w = math.max(S.width, tonumber(p.width) or 0,
            width(title, S.scale) + (right and width(right, S.scale) + 0.012 or 0),
            hint ~= '' and width(hint, hs) or 0)
        local pad = 0.008
        local titleH = 0.006 + S.scale * 0.065
        local h = tonumber(p.height) or 0.02
        local hintH = hint ~= '' and (0.004 + S.scale * 0.05) or 0
        local total = pad + titleH + h + hintH + pad
        local top = S.y - total / 2
        local left, rx = S.x - w / 2, S.x + w / 2
        local out = { x = S.x, left = left, right = rx, width = w, top = top + pad + titleH }
        out.bottom = out.top + h
        out.y = out.top + h / 2
        if over() then return out end
        rect(S.x, S.y, w + 0.016, total, S.back, S.backAlpha)
        rect(S.x, top + 0.001, w + 0.016, 0.002, S.fill, 210)   -- the accent along the top edge
        text(title, left, top + pad, S.scale, S.text, 255, false)
        if right then text(right, rx - width(right, S.scale) / 2, top + pad, S.scale, S.fill, 255, true) end
        if hint ~= '' then text(hint, S.x, out.bottom + 0.002, hs, S.text, 230, true) end
        return out
    end

    return ctx
end

-- ------------------------------------------------------------------------ runner --

local function interrupted(o)
    local ped = PlayerPedId()
    if IsEntityDead(ped) then return 'dead' end
    if not o.allowRagdoll and IsPedRagdoll(ped) then return 'cancelled' end
    if not o.allowFalling and IsPedFalling(ped) then return 'cancelled' end
    if not o.allowSwimming and IsPedSwimming(ped) then return 'cancelled' end
    if not o.allowCuffed and IsPedCuffed(ped) then return 'cancelled' end
    return nil
end

local function controls()
    DisableAllControlActions(0)
    for _, c in ipairs(KEEP) do EnableControlAction(0, c, true) end
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- The options every game gets: the caller's own fields too (a game can read its own), the common ones
-- checked. anim is taken out: only the runner plays it.
local function normal(options, g)
    local o = {}
    for k, v in pairs(options) do o[k] = v end
    o.anim = nil
    o.rounds = clamp(math.floor(tonumber(options.rounds) or 3), 1, MAX_ROUNDS)
    o.difficulty = DIFFICULTY[options.difficulty] and options.difficulty or 'medium'
    o.canCancel = options.canCancel ~= false
    o.title = type(options.title) == 'string' and options.title ~= '' and options.title or g.label
    o.timeLimit = clamp(math.floor(tonumber(options.timeLimit) or LIMIT_MS), MIN_LIMIT, MAX_LIMIT)
    o.misses = math.max(0, math.floor(tonumber(options.misses) or 0))
    o.allowRagdoll = options.allowRagdoll == true
    o.allowFalling = options.allowFalling == true
    o.allowSwimming = options.allowSwimming == true
    o.allowCuffed = options.allowCuffed == true
    return o
end

--- Plays a game. Blocks the calling thread. -> won (boolean), { reason, misses, ms }
function MG.Play(name, options)
    local t0 = GetGameTimer()
    options = type(options) == 'table' and options or {}
    if cur then return false, { reason = 'busy', misses = 0, ms = 0 } end
    local g = type(name) == 'string' and games[name:lower()] or nil
    if not g then return false, { reason = 'unknown_game', misses = 0, ms = 0 } end
    local o = normal(options, g)
    local why = interrupted(o)
    if why then return false, { reason = why, misses = 0, ms = 0 } end
    ensureKey()

    local me = { name = g.name, game = g, owner = owner(), opts = o, start = t0, misses = 0,
        over = false, done = false, S = style(), cancelHint = cancelToken() }
    me.cancelHint = me.cancelHint .. ' ' .. me.S.cancelText
    cur = me

    local animId = nil
    if type(options.anim) == 'table' then
        animId = Core.Anim._PlayFor(me.owner, options.anim)
    end

    local ctx = makeCtx(me)
    local gameOpts = {}
    for k, v in pairs(o) do gameOpts[k] = v end
    CreateThread(function()
        local ok, won, misses = pcall(g.Run, ctx, gameOpts)
        me.ok, me.won = ok, ok and won == true
        if ok and tonumber(misses) then me.misses = math.floor(tonumber(misses)) end
        if not ok and Config.Debug then print(('[bp_lib] minigame %s failed: %s'):format(g.name, tostring(won))) end
        me.done = true
    end)

    local limit = t0 + o.timeLimit
    while not me.done and not me.reason do
        controls()
        local stop = interrupted(o)
        if stop then me.reason = stop
        elseif GetGameTimer() >= limit then me.reason = 'timeout' end
        if not me.reason then Wait(0) end
    end
    me.over = true
    if cur == me then cur = nil end
    if animId then Core.Anim._StopAny(animId) end

    local reason = me.reason
    if not reason then reason = me.won and 'won' or 'failed' end
    return reason == 'won', { reason = reason, misses = me.misses, ms = GetGameTimer() - t0 }
end

local function add(name, game, res, builtin)
    games[name] = { name = name, label = type(game.label) == 'string' and game.label or name,
        Run = game.Run, owner = res, builtin = builtin }
end

--- Adds a game. game = { label, Run = function(ctx, opts) -> won, misses }. -> true, or false and
--- 'bad_name' / 'bad_game' / 'taken'. The same script may register a name again (it replaces its own).
function MG.Register(name, game)
    if type(name) ~= 'string' or #name > 32 or not name:match('^[%w_%-]+$') then return false, 'bad_name' end
    if type(game) ~= 'table' or game.Run == nil then return false, 'bad_game' end
    name = name:lower()
    local res = owner()
    local old = games[name]
    if old and (old.builtin or old.owner ~= res) then return false, 'taken' end
    add(name, game, res, false)
    return true
end

--- The names of every game: the built-in ones first, then the added ones A to Z.
function MG.List()
    local out, extra = {}, {}
    for _, name in ipairs(BUILTIN) do if games[name] then out[#out + 1] = name end end
    for name, g in pairs(games) do if not g.builtin then extra[#extra + 1] = name end end
    table.sort(extra)
    for _, name in ipairs(extra) do out[#out + 1] = name end
    return out
end

--- true (and the game's name) while a game runs.
function MG.Active()
    if cur then return true, cur.name end
    return false
end

--- Ends the running game as 'cancelled' (even when the player may not cancel it). -> true when one ran.
function MG.Cancel()
    if not cur or cur.reason then return false end
    cur.reason = 'cancelled'
    return true
end

AddEventHandler('onClientResourceStop', function(res)
    local all = res == GetCurrentResourceName()
    if cur and not cur.reason and (all or res == cur.owner or res == cur.game.owner) then cur.reason = 'stopped' end
    for name, g in pairs(games) do
        if not g.builtin and g.owner == res then games[name] = nil end
    end
end)

for _, name in ipairs(BUILTIN) do
    local ok, game = pcall(LoadModule, 'minigame', name)
    if ok and type(game) == 'table' and game.Run then
        add(name, game, GetCurrentResourceName(), true)
    else
        print(('^1[bp_lib] minigame %s did not load: %s^0'):format(name, tostring(game)))
    end
end

return MG
