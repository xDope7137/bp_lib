--[[
    Core.Minigame 'skillcheck' (0.16.0): a marker runs once along a bar; press the key while it is inside
    the lit zone. One run of the marker per round. A press outside the zone, or no press before the
    marker reaches the end, is a miss. More misses than opts.misses (default 0) loses the game.

    Own options: key (a Core.Minigame key name, default 'SPACE'), sweepMs (one run of the marker),
    zone (the zone's size as a share of the bar, 0.03 to 0.5).
]]

local LEVEL = {
    easy = { sweep = 1700, zone = 0.17 },
    medium = { sweep = 1250, zone = 0.12 },
    hard = { sweep = 900, zone = 0.08 },
}
local FIRST, LAST = 0.35, 0.92   -- the zone always lies here, so there is time to see it coming
local FLASH_MS = 260

local function draw(ctx, opts, round, marks, zs, size, pos, key, flash)
    local S = ctx.style
    local L = ctx.panel({ right = ('%d/%d'):format(round, opts.rounds), height = 0.036,
        hint = ctx.keyLabel(key) .. ' ' .. S.hitText })
    local w, left = L.width, L.left
    local y = L.top + 0.011
    ctx.rect(L.x, y, w, 0.010, S.track, 40)
    local zc = flash == 'hit' and S.fill or flash == 'miss' and S.miss or S.zone
    ctx.rect(left + w * (zs + size / 2), y, w * size, 0.010, zc, flash and 255 or 220)
    if pos then ctx.rect(left + w * pos, y, 0.0025, 0.022, S.mark, 255) end
    ctx.pips(L.x, L.bottom - 0.006, marks, opts.rounds)
end

return {
    label = 'Skill check',
    Run = function(ctx, opts)
        local lv = ctx.level(LEVEL)
        local sweep = math.max(250, tonumber(opts.sweepMs) or lv.sweep)
        local size = math.max(0.03, math.min(0.5, tonumber(opts.zone) or lv.zone))
        local key = ctx.isKey(opts.key) and opts.key:upper() or 'SPACE'
        local marks = {}
        for round = 1, opts.rounds do
            local zs = FIRST + ctx.random() * math.max(0.0, LAST - size - FIRST)
            local t0 = ctx.time()
            local shown = 0.0       -- where the marker was drawn last frame: what the player saw
            local hit = nil
            marks[round] = 'now'
            while hit == nil do
                if ctx.stop() then return false end
                if ctx.pressed(key) then
                    hit = shown >= zs and shown <= zs + size
                else
                    local pos = (ctx.time() - t0) / sweep
                    if pos >= 1.0 then
                        hit = false
                    else
                        shown = pos
                        draw(ctx, opts, round, marks, zs, size, shown, key)
                        Wait(0)
                    end
                end
            end
            marks[round] = hit and 'hit' or 'miss'
            local lost = false
            if not hit then lost = ctx.miss() > opts.misses end
            local t1 = ctx.time()
            while ctx.time() - t1 < FLASH_MS do
                if ctx.stop() then return false end
                draw(ctx, opts, round, marks, zs, size, shown, key, hit and 'hit' or 'miss')
                Wait(0)
            end
            if lost then return false end
        end
        return true
    end,
}
