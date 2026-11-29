--[[
    Core.Prompt, part 2: the looks (0.15.0).

    PromptDraw   the '3d' look and the small mark, drawn with natives under SetDrawOrigin. The game
                 projects a draw origin when it renders the frame, so what is drawn stays on the point.
                 Sizes are shares of the screen, so the prompt keeps one size at any distance.
    PromptBox    the 'textui' look: the server's own text box through Core.TextUI. It shows on a change
                 only, it never covers a text another script put on the box with Core.TextUI.Draw (the
                 prompt draws in 3D until the box is free), and it hides the box only when the text on
                 it is still its own. A box another script opened directly with its text box resource
                 (lib.showTextUI and the like) is invisible to bp_lib: the prompt may cover it and hide it.

    A frame has 32 draw origins for the whole client, shared with every other resource; a draw past the
    32nd lands in the screen's top-left corner (spike S8). main.lua never asks for more than PromptDraw.MAX.
]]

PromptDraw = { MAX = 24 }
PromptBox = {}

local D, B = PromptDraw, PromptBox

local function style()
    local s = Config.PromptStyle or {}
    return {
        font = s.font or 4,
        scale = s.scale or 0.36,
        key = s.key or { 24, 18, 34 },
        keyBack = s.keyBack or { 255, 250, 246 },
        text = s.text or { 255, 255, 255 },
        back = s.back or { 18, 14, 26 },
        backAlpha = s.backAlpha or 190,
        mark = s.mark or { 255, 250, 246 },
        markSize = s.markSize or 0.0045,
        fill = s.fill or { 255, 138, 92 },
        fillEnd = s.fillEnd or { 214, 92, 190 },
    }
end

local APPEAR_MS = 160   -- the prompt grows out of the mark in this time

local S            -- the style, read once per frame
local aspect = 1.78
local widths = {}  -- [font|scale|text] = width as a share of the screen

local function textWidth(text)
    local id = S.font .. '|' .. S.scale .. '|' .. text
    local w = widths[id]
    if w then return w end
    BeginTextCommandGetWidth('STRING')
    AddTextComponentSubstringPlayerName(text)
    SetTextFont(S.font)
    SetTextScale(0.0, S.scale)
    w = EndTextCommandGetWidth(true)
    widths[id] = w
    return w
end

local function text(str, x, y, colour, alpha, centre, outline)
    SetTextFont(S.font)
    SetTextScale(0.0, S.scale)
    SetTextColour(colour[1], colour[2], colour[3], alpha)
    SetTextCentre(centre)
    if outline then SetTextOutline() end
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(str)
    EndTextCommandDisplayText(x, y)
end

-- The shapes are white pixels made once at run time, so there is no image or stream file to ship.
local TXD = 'bp_lib_prompt'
local shapes = nil   -- nil: not made yet, true: ready, false: being made or the game refused

local function clamp01(v) return v < 0 and 0.0 or v > 1 and 1.0 or v end

local function makeShapes()
    shapes = false
    CreateThread(function()
        local txd = CreateRuntimeTxd(TXD)
        local function make(name, w, h, cover)
            local tex = CreateRuntimeTexture(txd, name, w, h)
            if not tex or tex == 0 then return false end
            for y = 0, h - 1 do
                for x = 0, w - 1 do
                    local a = math.floor(clamp01(cover(x + 0.5, y + 0.5)) * 255)
                    SetRuntimeTexturePixel(tex, x, y, 255, 255, 255, a)
                end
            end
            CommitRuntimeTexture(tex)
            Wait(0)
            return true
        end
        local function radial(size, fn)
            local c = size / 2
            return function(x, y) return fn(math.sqrt((x - c) ^ 2 + (y - c) ^ 2), c) end
        end
        local ok = make('disc', 64, 64, radial(64, function(d, c) return c - 1 - d end))
            and make('dot', 16, 16, radial(16, function(d, c) return c - 0.5 - d end))
            and make('ring', 32, 32, radial(32, function(d, c) return 1.6 - math.abs(d - (c - 2.5)) end))
            and make('glow', 64, 64, radial(64, function(d, c) return clamp01(1 - d / c) ^ 2 end))
            and make('fade', 64, 4, function(x) return clamp01((64 - x) / 40) end)
        shapes = ok
    end)
end

local function sprite(name, x, y, w, h, c, alpha)
    DrawSprite(TXD, name, x, y, w, h, 0.0, c[1], c[2], c[3], math.floor(alpha))
end

-- a box with round ends; w and h are shares of the screen
local function pill(x, y, w, h, c, alpha)
    local d = h / aspect
    if w <= d * 1.02 then return sprite('disc', x, y, d, h, c, alpha) end
    local mid = w - d
    local ex = mid / 2 + d / 4
    DrawRect(x, y, mid, h * 0.97, c[1], c[2], c[3], math.floor(alpha))
    DrawSpriteUv(TXD, 'disc', x - ex, y, d / 2, h, 0.0, 0.0, 0.5, 1.0, 0.0, c[1], c[2], c[3], math.floor(alpha))
    DrawSpriteUv(TXD, 'disc', x + ex, y, d / 2, h, 0.5, 0.0, 1.0, 1.0, 0.0, c[1], c[2], c[3], math.floor(alpha))
end

--- Call once at the start of a frame that draws.
function D.Begin()
    S = style()
    if shapes == nil then makeShapes() end
    aspect = GetAspectRatio(false)
    if not aspect or aspect <= 0 then aspect = 1.78 end
end

local BLACK = { 0, 0, 0 }

--- The small mark at a point: a dot in a slowly breathing ring, on a soft shadow. alpha 0..255.
function D.Mark(x, y, z, alpha)
    local w = S.markSize
    local h = w * aspect
    SetDrawOrigin(x, y, z, 0)
    if shapes then
        local ring = 2.5 + 0.2 * math.sin(GetGameTimer() / 420)
        sprite('glow', 0.0, 0.0, w * 5.0, h * 5.0, BLACK, alpha * 0.6)
        sprite('ring', 0.0, 0.0, w * ring, h * ring, S.mark, alpha * 0.75)
        sprite('dot', 0.0, 0.0, w, h, S.mark, alpha)
    else
        DrawRect(0.0, 0.0, w, h, S.mark[1], S.mark[2], S.mark[3], alpha)
    end
    ClearDrawOrigin()
end

local HOLD_DOTS = 36

-- dots around the cap, clockwise from the top, going from fill to fillEnd
local function holdRing(capW, capH, hold, alpha)
    local out = capH * 0.17
    local rx, ry = capW / 2 + out / aspect, capH / 2 + out
    local straight = math.max(rx - ry / aspect, 0.0)
    local h = capH * 0.13
    for i = 0, HOLD_DOTS - 1 do
        local f = i / HOLD_DOTS
        local on = f < hold
        local ang = f * 2 * math.pi
        local sx, cy = math.sin(ang), math.cos(ang)
        local x = sx * (rx - straight) + (sx > 0.001 and straight or sx < -0.001 and -straight or 0.0)
        local c = BLACK
        if on then
            c = {}
            for n = 1, 3 do c[n] = math.floor(S.fill[n] + (S.fillEnd[n] - S.fill[n]) * f) end
        end
        sprite('dot', x, -cy * ry, h / aspect, h, c, on and alpha or alpha * 0.35)
    end
end

--- The full prompt: the key cap sits exactly on the point, the label to its right.
--- hold: nil, or 0..1 for how far a hold has come. glyph: key is a GTA ~INPUT_~ token (a key with no
--- text name): the game draws the bound key's own icon in the cap (dark, the icon is light).
--- age: ms since the prompt came in reach, it grows out of the mark.
function D.Full(x, y, z, key, label, alpha, hold, glyph, age)
    local grow = 1 - (1 - clamp01((age or APPEAR_MS) / APPEAR_MS)) ^ 3
    local fade = alpha * grow
    local lineH = GetRenderedCharacterHeight(S.scale, S.font)
    local capH = lineH * 1.5
    local capW = glyph and capH / aspect or math.max(capH / aspect, textWidth(key) + 0.010)
    local gap = 0.005
    local size = 0.6 + 0.4 * grow
    local cw, ch = capW * size, capH * size
    local capC, keyC = S.keyBack, S.key
    if glyph then capC, keyC = S.back, S.text end
    local labelW = (label and label ~= '') and textWidth(label) or 0
    SetDrawOrigin(x, y, z, 0)
    if labelW > 0 then
        local plateH = capH * 0.9
        local plateW = labelW + gap * 2 + capH / aspect
        if shapes then
            sprite('fade', plateW / 2, 0.0, plateW, plateH, S.back, S.backAlpha * fade / 255)
        else
            DrawRect(plateW / 2, 0.0, plateW, plateH, S.back[1], S.back[2], S.back[3],
                math.floor(S.backAlpha * fade / 255))
        end
        text(label, capW / 2 + gap * grow, -lineH * 0.62, S.text, math.floor(fade), false, true)
    end
    if shapes then
        sprite('glow', 0.0, 0.0, cw + ch / aspect, ch * 2.0, BLACK, fade * 0.55)
        pill(0.0, 0.0, cw, ch, capC, fade)
        if hold and hold > 0 then holdRing(cw, ch, math.min(hold, 1.0), fade) end
    else
        DrawRect(0.0, 0.0, cw, ch, capC[1], capC[2], capC[3], math.floor(fade))
        if hold and hold > 0 then
            local w = cw * math.min(hold, 1.0)
            DrawRect(0.0, ch * 0.46, w, ch * 0.08, S.fill[1], S.fill[2], S.fill[3], math.floor(fade))
        end
    end
    text(key, 0.0, -lineH * 0.62, keyC, math.floor(fade), true, false)
    ClearDrawOrigin()
end

--- Test aid (setr bp_prompt_debug 2): a 3 pixel pure magenta dot exactly on the point.
function D.Dot(x, y, z)
    local sw, sh = GetActiveScreenResolution()
    if not sw or sw <= 0 or not sh or sh <= 0 then return end
    SetDrawOrigin(x, y, z, 0)
    DrawRect(0.0, 0.0, 3 / sw, 3 / sh, 255, 0, 255, 255)
    ClearDrawOrigin()
end

-- ------------------------------------------------------------------ the text box --

local shown = nil   -- the text this module put on the box

--- true when the server has a text box this module can use
function B.Usable()
    return Core ~= nil and Core.TextUI ~= nil and Core.TextUI.Draw ~= nil and Core.TextUI.Stop ~= nil
end

--- Shows the text on the server's text box. Does nothing when it already shows it. -> false when it
--- cannot: no text box, or another script's text is on it (that text is never covered).
function B.Show(str)
    if not B.Usable() then return false end
    local now = Core.TextUI.Text
    if shown == str and now == str then return true end
    if now ~= nil and now ~= '' and now ~= shown then
        shown = nil              -- another script drew over ours, or was there first: the box is theirs
        return false
    end
    local ok = pcall(Core.TextUI.Draw, str)
    shown = ok and str or nil
    return ok
end

--- Takes this module's text off the box. Another script's text is left alone.
function B.Hide()
    if not shown then return end
    local mine = shown
    shown = nil
    if not B.Usable() then return end
    if Core.TextUI.Text == nil or Core.TextUI.Text == mine then pcall(Core.TextUI.Stop) end
end

function B.Shown() return shown end

return D
