-- A spawn no client carries out (an unknown model, nobody near) never exists: stop waiting after 30 s.
local function exists(entity)
    local deadline = GetGameTimer() + 30000
    while not DoesEntityExist(entity) do
        if GetGameTimer() > deadline then return false end
        Wait(10)
    end
    return true
end

-- Waits until a client owns the entity. false when the entity is gone.
local function owned(entity)
    while DoesEntityExist(entity) do
        if NetworkGetEntityOwner(entity) ~= -1 then return true end
        Wait(100)
    end
    return false
end

--- One bucket for every spawn a client can ask for (server/main.lua, server/framework/qbx.lua).
function SpawnAllowed(src)
    return Helpers.Bucket(src, 'spawn', 30, 60000)
end

EntitySync = {
    CreateEntity = function(model, pos, args)
        if not model or not pos then return false end

        model = joaat(model)
        local entity = CreateObjectNoOffset(model, pos.x, pos.y, pos.z, true, true, false)
        if not exists(entity) then return false end

        if args?.freeze then
            FreezeEntityPosition(entity, true)
        end

        if pos?.w then
            SetEntityHeading(entity, pos.w)
        end

        SetEntityIgnoreRequestControlFilter(entity, true)
        local netId = NetworkGetNetworkIdFromEntity(entity)

        if not owned(entity) then return false end

        return { entity = entity, netId = netId }
    end,

    CreatePed = function(model, pos, args)
        if not model or not pos then return false end

        model = joaat(model)
        local entity = CreatePed(0, model, pos.x, pos.y, pos.z, pos.w or 0, true, true)
        if not exists(entity) then return false end

        if args?.freeze then
            FreezeEntityPosition(entity, true)
        end

        if pos?.w then
            SetEntityHeading(entity, pos.w)
        end

        SetEntityIgnoreRequestControlFilter(entity, true)
        local netId = NetworkGetNetworkIdFromEntity(entity)

        if not owned(entity) then return false end

        return { entity = entity, netId = netId }
    end,

    CreateVehicle = function(model, pos, args)
        if not model or not pos then return false end

        model = joaat(GetHashKey(model))
        local vehicle = CreateVehicle(model, pos.x, pos.y, pos.z, pos.w or 0, true, true)
        if not exists(vehicle) then return false end

        if args?.freeze then
            FreezeEntityPosition(vehicle, true)
        end

        SetEntityIgnoreRequestControlFilter(vehicle, true)
        local netId = NetworkGetNetworkIdFromEntity(vehicle)
        
        if not owned(vehicle) then return false end

        return { entity = vehicle, netId = netId }
    end,
}

return EntitySync