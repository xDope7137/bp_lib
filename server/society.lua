--[[
    0.16.0: job and gang account money (society money) in one place, attached by server/main.lua as
    Core.Framework.Society. Every BP script that pays into or out of a job account calls this, so a bank
    is supported once, here.

      Core.Framework.Society.Get(account)                  -> whole number | nil (no bank holds that account)
      Core.Framework.Society.Add(account, amount, reason?) -> true | false, why
      Core.Framework.Society.Remove(account, amount, reason?) -> true | false, why  (never below zero)
      Core.Framework.Society.Bank(account)                 -> the resource that answers for it now | nil
      Core.Framework.Society.Banks                         the order asked (below)

    account: a job name ('police'; 'society_police' works too) or 'gang:<name>' for a gang account.
    why: 'bad_account', 'bad_amount', 'no_bank', 'insufficient', 'refused', 'error'.

    Which bank: the first in Banks that runs (GetResourceState 'started') and reads a number for the
    account. Asked again at every call (a bank started or stopped is seen at once). bp_bank first, through
    its own exports (GetAccountMoney, AddAccountMoney, RemoveAccountMoney): its history names the calling
    script and shows the reason. bp_bank sees bp_lib as its caller, so Add and Remove read the script that
    called them (GetInvokingResource, at the top, before any wait) and hand it on as a 4th argument; bp_bank
    trusts that name only from bp_lib (as BP Laptop does for Alert). The rest by their own export names; only bp_bank and qb-banking keep the
    reason. ESX: the esx_addonaccount shared account 'society_<job>' (no gangs).

    An export is fetched through the game's export event at every call (as exports[] does the first time),
    never kept: a bank restarted leaves no dead function behind.
    Remove reads the balance first and refuses a take larger than it; the bank's own answer decides the rest
    (okokBanking answers nothing: only an error or a false is a refusal).
]]

local BANKS = { 'bp_bank', 'Renewed-Banking', 'qb-banking', 'qb-management', 'okokBanking', 'esx_addonaccount' }

local function ex(res, name, ...)
    local fn
    TriggerEvent(('__cfx_export_%s_%s'):format(res, name), function(f) fn = f end)
    if fn then return fn(...) end
    return exports[res][name](exports[res], ...)
end

local function esxShared(job, fn)
    local got
    TriggerEvent('esx_addonaccount:getSharedAccount', 'society_' .. job, function(acc) got = acc end)
    if type(got) ~= 'table' then return nil end
    return fn(got)
end

-- bank -> { read(name, gang), add(name, gang, n, why), take(name, gang, n, why) }; name has no prefix
local ADAPTERS = {
    bp_bank = {
        read = function(name, gang) return ex('bp_bank', 'GetAccountMoney', (gang and 'gang:' or 'job:') .. name) end,
        add = function(name, gang, n, why, by) return ex('bp_bank', 'AddAccountMoney', (gang and 'gang:' or 'job:') .. name, n, why, by) end,
        take = function(name, gang, n, why, by) return ex('bp_bank', 'RemoveAccountMoney', (gang and 'gang:' or 'job:') .. name, n, why, by) end,
    },
    ['Renewed-Banking'] = {
        read = function(name) return ex('Renewed-Banking', 'getAccountMoney', name) end,
        add = function(name, _, n) return ex('Renewed-Banking', 'addAccountMoney', name, n) end,
        take = function(name, _, n) return ex('Renewed-Banking', 'removeAccountMoney', name, n) end,
    },
    ['qb-banking'] = {
        read = function(name) return ex('qb-banking', 'GetAccountBalance', name) end,
        add = function(name, _, n, why) return ex('qb-banking', 'AddMoney', name, n, why) end,
        take = function(name, _, n, why) return ex('qb-banking', 'RemoveMoney', name, n, why) end,
    },
    ['qb-management'] = {
        read = function(name, gang) return ex('qb-management', gang and 'GetGangAccount' or 'GetAccount', name) end,
        add = function(name, gang, n) return ex('qb-management', gang and 'AddGangMoney' or 'AddMoney', name, n) end,
        take = function(name, gang, n) return ex('qb-management', gang and 'RemoveGangMoney' or 'RemoveMoney', name, n) end,
    },
    okokBanking = {
        read = function(name) return ex('okokBanking', 'GetAccount', name) end,
        add = function(name, _, n) return ex('okokBanking', 'AddMoney', name, n) end,
        take = function(name, _, n) return ex('okokBanking', 'RemoveMoney', name, n) end,
    },
    esx_addonaccount = {
        read = function(name, gang) if gang then return nil end return esxShared(name, function(a) return tonumber(a.money) end) end,
        add = function(name, gang, n) if gang then return false end return esxShared(name, function(a) a.addMoney(n) return true end) end,
        take = function(name, gang, n) if gang then return false end return esxShared(name, function(a) a.removeMoney(n) return true end) end,
    },
}

local function runs(res)
    local s = GetResourceState(res)
    return s == 'started' or s == 'starting'
end

-- 'police' / 'society_police' -> 'police', false; 'gang:ballas' -> 'ballas', true; nil when unusable
local function parse(account)
    if type(account) ~= 'string' then return nil end
    local gang = account:match('^gang:(.+)$')
    local name = gang or account:match('^job:(.+)$') or account
    name = name:gsub('^society_', '')
    if name == '' or #name > 64 then return nil end
    return name, gang ~= nil
end

local function whole(v)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v < 1 or v ~= math.floor(v) then return nil end
    return math.tointeger(v)
end

local function read(bank, name, gang)
    local ok, v = pcall(ADAPTERS[bank].read, name, gang)
    v = ok and tonumber(v) or nil
    if not v or v ~= v then return nil end
    return v
end

-- the bank that holds the account now, and its balance
local function pick(name, gang)
    for _, bank in ipairs(BANKS) do
        if runs(bank) then
            local v = read(bank, name, gang)
            if v then return bank, v end
        end
    end
    return nil
end

local function call(bank, what, name, gang, n, why, by)
    local ok, res = pcall(ADAPTERS[bank][what], name, gang, n, why, by)
    if not ok then
        print(('^1[bp_lib] Society.%s on %s (%s): %s^0'):format(what == 'add' and 'Add' or 'Remove', name, bank, tostring(res)))
        return false, 'error'
    end
    if res == false then return false, 'refused' end
    return true
end

function AttachSociety(core)
    local S = { Banks = BANKS }

    S.Get = function(account)
        local name, gang = parse(account)
        if not name then return nil end
        local _, v = pick(name, gang)
        return v and math.floor(v) or nil
    end

    S.Bank = function(account)
        local name, gang = parse(account)
        if not name then return nil end
        return (pick(name, gang))
    end

    S.Add = function(account, amount, reason)
        local by = GetInvokingResource()            -- the script that called (nil: bp_lib itself)
        local name, gang = parse(account)
        if not name then return false, 'bad_account' end
        local n = whole(amount)
        if not n then return false, 'bad_amount' end
        local bank = pick(name, gang)
        if not bank then return false, 'no_bank' end
        return call(bank, 'add', name, gang, n, type(reason) == 'string' and reason or nil, by)
    end

    S.Remove = function(account, amount, reason)
        local by = GetInvokingResource()
        local name, gang = parse(account)
        if not name then return false, 'bad_account' end
        local n = whole(amount)
        if not n then return false, 'bad_amount' end
        local bank, have = pick(name, gang)
        if not bank then return false, 'no_bank' end
        if have < n then return false, 'insufficient' end
        return call(bank, 'take', name, gang, n, type(reason) == 'string' and reason or nil, by)
    end

    core.Framework = core.Framework or {}
    core.Framework.Society = S
    return S
end
