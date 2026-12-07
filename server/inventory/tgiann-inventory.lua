Inventory = {
    AddItem = function(source, item, amount, metadata) 
        return exports[Config.InventoryResource]:AddItem(source, item, amount, metadata)
    end,
    RemoveItem = function(source, item, amount, metadata)
        return exports[Config.InventoryResource]:RemoveItem(source, item, amount, metadata)
    end,
    GetItem = function(source, item, metadata)
        local itemData = exports[Config.InventoryResource]:GetItemByName(source, item)
        if not itemData then return nil end
        return {
            item = itemData.name,
            count = itemData.amount,
            metadata = itemData.info,
        }
    end,
    GetItems = function(source)
        local items = exports[Config.InventoryResource]:GetPlayerItems(source)
        if not items then return {} end

        local formattedItems = {}
        for k, v in pairs(items) do
            formattedItems[#formattedItems+1] = {
                item = v.name,
                count = v.amount,
                metadata = v.metadata,
            }
        end
        return formattedItems
    end,
    HasPlayerItem = function(source, item, count)
        local result = exports[Config.InventoryResource]:HasItem(source, item, count)
        return result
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

Core.Framework.RegisterCallback("bp_lib:inventory:RegisterStash", function(player, cb, data)
    local name = type(data) == 'table' and data.stashName
    local allow = type(name) == 'string' and name ~= '' and StashAllowed(player, name)
    if not allow then return cb(false) end
    exports[Config.InventoryResource]:RegisterStash(name, name, allow.slots or data.slots, allow.weight or data.weight)
    cb(true)
end)

return Inventory