--[[
    0.16.0: bank bills for BP scripts, attached by server/main.lua as Core.Framework.Bill. A script asks the
    player to pay through the bank instead of taking the money itself: the bill shows on the player's Bills page,
    named after the script, and is paid there.

      Core.Framework.Bill.Charge(player, amount, reason, opts?) -> true, answer | false, why   (pay now or a bill)
      Core.Framework.Bill.Ways()                              -> { now = true, invoice = bool }
      Core.Framework.Bill.Available()                        -> true | false (bp_bank runs and its Bills are on)
      Core.Framework.Bill.Send(player, amount, reason, opts?) -> true, bill | false, why
      Core.Framework.Bill.Get(id)                             -> bill | nil, why
      Core.Framework.Bill.Cancel(id)                          -> true, bill | false, why
      Core.Framework.Bill.Event                               'bp_bank:bill' (the server event when a bill is
                                                              paid or cancelled: filter on ev.script)

    player: a server id or a citizen id. opts = { account = 'police' | 'job:police' | 'gang:ballas' | an account
    number (left out: the money leaves the economy), reference = your own id (the same reference twice is one bill) }.
    id: the bill's code ('INV-XXXX-XXXX') or your reference. bill: { code, state ('open'|'paid'|'cancelled'),
    amount, reason, reference?, payer, account?, made, due, paidAt?, tx?, cancelledBy? }.
    why: 'no_bank' (bp_bank is not started), 'error' (it threw: bp_lib takes nothing then, the bank may have; retry with
    the same reference. A Charge reference that ended so answers 'error' while bp_bank is away: only the bank knows
    whether it took the money), else bp_bank's own answer: 'feature_off',
    'not_in_thread', 'too_fast', 'bad_amount', 'reason_needed', 'invalid', 'unknown_payer',
    'unknown_account', 'max_invoices', 'busy', 'unknown_bill', 'already_done', 'server_error'.

    Charge (billing system, bp_bank/[docs]/plans/billing-system-contract-draft.md): opts = { kind = 'now' | 'invoice'
    (default 'now'), flexible = true (the bank may turn it into the other kind), from = 'bank' | 'cash' (pay now),
    account (pay now's receiver, and the bill's unless invoiceAccount), invoiceAccount (the bill's receiver only; the
    fallback ignores it), reference }. Answers true, { kind = 'now', tx, amount, from, account?, reference?, again? } or
    true, { kind = 'invoice', code, ... as bill } or false, why ('not_enough_money', 'frozen', 'mismatch', ...).
    Without bp_bank, or when it answers feature_off / not_allowed (an older bp_bank): pay now (kind 'now', or any flexible
    charge) falls back to what BP scripts did before: Money.TryRemove from `from`, then Society.Add into `account`
    (answer gains fallback = true, and accountError = why when the account could not be paid; the player's money
    is taken either way, as before). An invoice that is not flexible answers false, 'not_available': charge now
    yourself. The fallback is idempotent on the reference while bp_lib runs (memory, the last 500).
    A reference whose call ended in 'error' at the bank is never charged by the fallback while bp_bank is away
    (it answers 'error' again): the bank may have taken the money before it failed, and it answers the reference
    first when it is back (again, or a fresh charge). Memory too, the last 500. Without a reference nothing can be
    remembered: a retry is a new charge.

    bp_bank only (owner 2026-11-27: no other bank or billing script yet). bp_bank sees bp_lib as its caller, so every
    call reads the script that called it (GetInvokingResource, at the top, before any wait) and hands it on as the
    last argument; bp_bank trusts that name only from bp_lib (as with Society). Call from a thread.
    An export is fetched through the game's export event at every call, never kept (a restarted bank leaves no dead
    function behind).
]]

local BANK = 'bp_bank'

local function ex(name, ...)
    local fn
    TriggerEvent(('__cfx_export_%s_%s'):format(BANK, name), function(f) fn = f end)
    if fn then return fn(...) end
    return exports[BANK][name](exports[BANK], ...)
end

local function runs()
    local s = GetResourceState(BANK)
    return s == 'started' or s == 'starting'
end

local function call(what, name, ...)
    local ok, a, b = pcall(ex, name, ...)
    if not ok then
        print(('^1[bp_lib] Bill.%s (%s): %s^0'):format(what, BANK, tostring(a)))
        return nil, 'error'
    end
    return a, b
end

-- the bank's answers that mean "not here": the fallback takes over. Not 'error' (review 26, R26-4): an error while
-- bp_bank runs (it stopped mid-call) may come after the bank took the money; the script retries its reference later
local FALL = { no_bank = true, feature_off = true, not_allowed = true }
local KEPT = 500
local done, order, running = {}, {}, {}   -- fallback answers by script and reference: [key] = answer; [key] = true while taking
-- references whose call ended in 'error' at the bank (it may have taken the money before it failed). While one is
-- here and the bank is away, the fallback never takes for it (bug 2026-11-27: the retry took a second time).
-- Cleared when the bank answers that reference for sure: ok, or "not here" (it reads a known reference first).
local unsure, unsureOrder = {}, {}
-- references whose fallback take came back 'mismatch' (it may have landed): never charged again, by bp_lib or the bank
local held, heldOrder = {}, {}

local function refKey(by, opts)
    return type(opts.reference) == 'string' and opts.reference ~= '' and ((by or '') .. '\0' .. opts.reference) or nil
end

local function mark(key)
    if not key or unsure[key] then return end
    unsure[key] = true
    unsureOrder[#unsureOrder + 1] = key
    if #unsureOrder > KEPT then unsure[table.remove(unsureOrder, 1)] = nil end
end

local function clear(key)
    if not key or not unsure[key] then return end
    unsure[key] = nil
    for i = #unsureOrder, 1, -1 do
        if unsureOrder[i] == key then table.remove(unsureOrder, i) break end
    end
end

local function whole(v)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v < 1 or v ~= math.floor(v) then return nil end
    return math.tointeger(v)
end

local function fallback(core, by, player, amount, reason, opts)
    local from = opts.from or 'bank'
    if from ~= 'bank' and from ~= 'cash' then return false, 'invalid' end
    local n = whole(amount)
    if not n then return false, 'bad_amount' end
    if type(reason) ~= 'string' or reason == '' then return false, 'reason_needed' end
    local src = math.tointeger(tonumber(player))
    if not src or type(player) ~= 'number' then return false, 'unknown_payer' end
    local key = refKey(by, opts)
    if key and done[key] then
        local a = done[key]
        if a.amount ~= n or a.from ~= from or a.account ~= opts.account then return false, 'mismatch' end
        local again = {}
        for k, v in pairs(a) do again[k] = v end
        again.again = true
        return true, again
    end
    if key and held[key] then return false, 'error' end
    local M = core.Framework and core.Framework.Money
    if not M or not M.TryRemove then return false, 'error' end
    if key and running[key] then return false, 'busy' end            -- the same reference is being taken now
    if key then running[key] = true end
    local ok, took, why = pcall(M.TryRemove, src, n, from, reason)
    -- the reference stays running until its answer is kept: paying the account below may wait
    if key and not (ok and took == true) then running[key] = nil end
    if ok and took ~= true and why == 'mismatch' then
        if key then
            held[key] = true
            heldOrder[#heldOrder + 1] = key
            if #heldOrder > KEPT then held[table.remove(heldOrder, 1)] = nil end
        end
        return false, 'error'
    end
    if not ok then
        print(('^1[bp_lib] Bill.Charge fallback (%s): %s^0'):format(tostring(by), tostring(took)))
        return false, 'error'
    end
    if took ~= true then return false, (why == 'busy' and 'busy') or 'not_enough_money' end
    local out = { kind = 'now', amount = n, from = from, account = opts.account, reference = opts.reference, fallback = true }
    if opts.account ~= nil then
        local S = core.Framework.Society
        local okA, added, whyA = false, false, 'no_bank'
        if S and S.Add then okA, added, whyA = pcall(S.Add, opts.account, n, reason) end
        if not okA or added ~= true then
            out.accountError = (okA and whyA) or 'error'
            print(('^3[bp_lib] Bill.Charge (%s): %d taken for %s, but the account could not be paid (%s)^0'):format(
                tostring(by), n, tostring(opts.account), tostring(out.accountError)))
        end
    end
    if key then
        done[key] = out
        order[#order + 1] = key
        if #order > KEPT then done[table.remove(order, 1)] = nil end
        running[key] = nil
    end
    return true, out
end

function AttachBill(core)
    local B = { Event = 'bp_bank:bill' }

    B.Charge = function(player, amount, reason, opts)
        local by = GetInvokingResource()
        if opts ~= nil and type(opts) ~= 'table' then return false, 'invalid' end
        opts = opts or {}
        local kind = opts.kind or 'now'
        if kind ~= 'now' and kind ~= 'invoice' then return false, 'invalid' end
        local key = refKey(by, opts)
        -- the fallback took it (or is taking it) while the bank was away: the bank does not know, so it is not asked
        if key and (done[key] or held[key] or running[key]) then return fallback(core, by, player, amount, reason, opts) end
        local why
        if runs() then
            local ok, v = call('Charge', 'Charge', player, amount, reason, opts, by)
            if ok == true then clear(key) return true, v end
            why = v or 'refused'
            if why == 'error' then mark(key) end
            if not FALL[why] then return false, why end
            clear(key)                                -- the bank read the reference and does not hold it: safe to take
        elseif key and unsure[key] then
            return false, 'error'                     -- the bank may hold this charge: wait for it, take nothing
        else
            why = 'no_bank'
        end
        if kind == 'invoice' and opts.flexible ~= true then return false, 'not_available' end
        return fallback(core, by, player, amount, reason, opts)
    end

    B.Ways = function()
        local by = GetInvokingResource()
        if not runs() then return { now = true, invoice = false } end
        local w = call('Ways', 'BillingFor', by)
        return { now = true, invoice = type(w) == 'table' and w.invoice == true or false }
    end

    B.Available = function()
        local by = GetInvokingResource()            -- the script that called (nil: bp_lib itself)
        if not runs() then return false end
        local yes = call('Available', 'CanBill', by)
        return yes == true
    end

    B.Send = function(player, amount, reason, opts)
        local by = GetInvokingResource()
        if not runs() then return false, 'no_bank' end
        local ok, v = call('Send', 'SendBill', player, amount, reason, opts, by)
        if ok ~= true then return false, v or 'refused' end
        return true, v
    end

    B.Get = function(id)
        local by = GetInvokingResource()
        if not runs() then return nil, 'no_bank' end
        local bill, why = call('Get', 'GetBill', id, by)
        if type(bill) ~= 'table' then return nil, why or 'unknown_bill' end
        return bill
    end

    B.Cancel = function(id)
        local by = GetInvokingResource()
        if not runs() then return false, 'no_bank' end
        local ok, v = call('Cancel', 'CancelBill', id, by)
        if ok ~= true then return false, v or 'refused' end
        return true, v
    end

    core.Framework = core.Framework or {}
    core.Framework.Bill = B
    return B
end
