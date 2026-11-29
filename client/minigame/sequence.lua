--[[
    Core.Minigame 'sequence' (0.16.0): a row of keys; press them in order before the time bar runs out.
    One row per round. A wrong key is a miss (the row stays where it was); more misses than opts.misses
    (default 0) loses the game, and so does a row the time ran out on.

    Own options: length (keys in a row, 1 to 10), timeMs (time for one row), keys (the key names to pick
    from, default { 'W', 'A', 'S', 'D' }). The keys show as the player has them bound.
]]

local LEVEL = {
    easy = { length = 4, time = 6000 },
    medium = { length = 5, time = 4500 },
    hard = { length = 7, time = 4000 },
}
local POOL = { 'W', 'A', 'S', 'D' }
local FLASH_MS = 220
local WRONG_MS = 250
local STEP = 0.028   -- room per key, as a share of the screen width

local function makeRow(ctx, pool, length, last)
    for _ = 1, 20 do
        local row = {}
        for i = 1, length do row[i] = pool[ctx.random(#pool)] end
        local id = table.concat(row, ',')
        if id ~= last or #pool < 2 then return row, id end
    end
    local row = {}
    for i = 1, length do row[i] = pool[(i % #pool) + 1] end
    return row, table.concat(row, ',')
end

local function draw(ctx, opts, round, row, idx, left, wrong)
    local S = ctx.style
    local n = #row
    local L = ctx.panel({ right = ('%d/%d'):format(round, opts.rounds), height = 0.05, width = n * STEP + 0.01 })
    local x0 = L.x - (n * STEP) / 2 + STEP / 2
    local ty = L.top + 0.002
    for i, key in ipairs(row) do
        local x = x0 + (i - 1) * STEP
        local done, now = i < idx, i == idx
        ctx.text(ctx.keyLabel(key), x, ty, { scale = S.scale * 1.15, align = 'centre', alpha = done and 110 or 255 })
        local c, a = S.track, 50
        if done then c, a = S.fill, 255
        elseif now and wrong then c, a = S.miss, 255
        elseif now then c, a = S.text, 230 end
        ctx.rect(x, L.top + 0.034, STEP * 0.7, 0.003, c, a)
    end
    ctx.bar(L.x, L.bottom - 0.004, L.width, left, left < 0.25 and S.miss or S.fill, 0.005)
end

return {
    label = 'Key sequence',
    Run = function(ctx, opts)
        local lv = ctx.level(LEVEL)
        local length = math.max(1, math.min(10, math.floor(tonumber(opts.length) or lv.length)))
        local time = math.max(500, tonumber(opts.timeMs) or lv.time)
        local pool = {}
        for _, k in ipairs(type(opts.keys) == 'table' and opts.keys or POOL) do
            if ctx.isKey(k) then pool[#pool + 1] = k:upper() end
        end
        if #pool == 0 then pool = POOL end
        local last
        for round = 1, opts.rounds do
            local row
            row, last = makeRow(ctx, pool, length, last)
            local idx, t0, wrongUntil = 1, ctx.time(), 0
            while idx <= length do
                if ctx.stop() then return false end
                local left = 1.0 - (ctx.time() - t0) / time
                if left <= 0 then
                    ctx.miss()
                    return false
                end
                local k = ctx.anyPressed(pool)
                if k then
                    if k == row[idx] then
                        idx = idx + 1
                    else
                        wrongUntil = ctx.time() + WRONG_MS
                        if ctx.miss() > opts.misses then
                            local t1 = ctx.time()
                            while ctx.time() - t1 < FLASH_MS and not ctx.stop() do
                                draw(ctx, opts, round, row, idx, left, true)
                                Wait(0)
                            end
                            return false
                        end
                    end
                end
                draw(ctx, opts, round, row, idx, left, ctx.time() < wrongUntil)
                Wait(0)
            end
            local t1 = ctx.time()
            while ctx.time() - t1 < FLASH_MS do
                if ctx.stop() then return false end
                draw(ctx, opts, round, row, idx, 1.0, false)
                Wait(0)
            end
        end
        return true
    end,
}
