Inventory = {
    AddItem = function(source, item, amount, metadata) 
        local canCarry = exports[Config.InventoryResource]:CanCarryItem(source, item, amount)
        if not canCarry then return false end
        return exports[Config.InventoryResource]:AddItem(source, item, amount, metadata)
    end,
    RemoveItem = function(source, item, amount, metadata)
        return exports[Config.InventoryResource]:RemoveItem(source, item, amount, metadata)
    end,
    CanCarryItem = function(source, item, amount)
        return exports[Config.InventoryResource]:CanCarryItem(source, item, amount)
    end,
    GetItem = function(source, item, metadata)
        local itemData = exports[Config.InventoryResource]:GetItem(source, item, metadata)
        if not itemData then return nil end
        return {
            item = itemData.name,
            count = itemData.count,
            metadata = itemData.metadata,
        }
    end,
    GetItems = function(source)
        local items = exports[Config.InventoryResource]:GetInventoryItems(source)
        if not items then return {} end

        local formattedItems = {}
        for k, v in pairs(items) do
            formattedItems[#formattedItems+1] = {
                item = v.name,
                count = v.count,
                metadata = v.metadata,
            }
        end
        return formattedItems
    end,
    HasPlayerItem = function(source, item, count)
        local item = exports[Config.InventoryResource]:GetItem(source, item)
        if not item then return false end
        if not count and item then return true end
        return count <= item.count
    end,
    RegisterUsableItem = function(item, callback)
        if Config.Framework == "qb" then
            QBCore.Functions.CreateUseableItem(item, callback)
        elseif Config.Framework == "esx" then
            ESX.RegisterUsableItem(item, callback)
        elseif Config.Framework == "qbx" then
            exports.qbx_core:CreateUseableItem(item, callback)
        end
    end
}

Core.Framework.RegisterCallback("bp_lib:GetPlayerInventory", function(player, cb)
    cb(Inventory.GetItems(player))
end)

-- A stash another script or ox_inventory's data file registered is left as it is, with its own rules. A stash
-- made here opens only for a player who has the server's permission (server/stashes.lua).
local madeHere, guarded = {}, false

AddEventHandler('onResourceStop', function(name)
    if name == Config.InventoryResource then madeHere, guarded = {}, false end
end)

local function guard()
    if guarded then return end
    local ok, err = pcall(function()
        exports[Config.InventoryResource]:registerHook('openInventory', function(p)
            if madeHere[p.inventoryId] and not StashAllowed(p.source, p.inventoryId) then return false end
        end)
    end)
    guarded = ok
    if not ok then print('^1[bp_lib] ox_inventory has no registerHook, update ox_inventory: ' .. tostring(err) .. '^0') end
end

Core.Framework.RegisterCallback("bp_lib:inventory:RegisterStash", function(player, cb, data)
    local name = type(data) == 'table' and data.stashName
    if type(name) ~= 'string' or name == '' then return cb(false) end
    -- ox_inventory builds these ids itself, they are never a registered stash
    if name:find('^glove') or name:find('^trunk') or name:find('^evidence%-') then return cb(true) end
    -- the made-up owner keeps a personal stash from being loaded as a shared one
    local ok, known = pcall(function() return exports[Config.InventoryResource]:GetInventory(name, 'bp_lib') end)
    if ok and known and not madeHere[name] then return cb(true) end
    if ok and known and (known.groups or known.coords or known.owner) then
        madeHere[name] = nil        -- a script has given it rules since
        return cb(true)
    end
    local allow = StashAllowed(player, name, true)      -- used up when ox_inventory opens it (guard)
    if not allow then return cb(false) end
    madeHere[name] = true
    guard()
    exports[Config.InventoryResource]:RegisterStash(name, name, allow.slots or data.slots, allow.weight or data.weight)
    cb(true)
end)

return Inventory