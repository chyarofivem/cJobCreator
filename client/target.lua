local models = {
    storage = { 'prop_ld_int_safe_0', 'prop_ld_int_safe_01' },
    wardrobe = { 'p_cs_locker_01_s' },
    parking = { 'prop_parkingpay' },
    boss = { 'as_prop_as_laptop_01a' }
}

local targets = {}
local resourceName = GetCurrentResourceName()
local ownerKey = 'cJobCreator:prop:' .. resourceName
local overlapDistance = 0.45
JobTargets = {}

local function deleteOwnedProp(entity)
    if DoesEntityExist(entity) and not NetworkGetEntityIsNetworked(entity) and Entity(entity).state[ownerKey] then
        SetEntityAsMissionEntity(entity, true, true)
        DeleteEntity(entity)
        if DoesEntityExist(entity) then DeleteObject(entity) end
    end
end

local function removeTarget(point)
    point.loading = nil
    local zone, entity, owned = point.zone, point.entity, point.owned
    point.zone, point.entity, point.owned = nil, nil, nil

    -- A failed target export must not interrupt object cleanup.
    if (zone or entity) and GetResourceState('ox_target') == 'started' then
        local ok, err = pcall(function()
            if zone then
                exports.ox_target:removeZone(zone, true)
            else
                exports.ox_target:removeLocalEntity(entity, point.optionNames)
            end
        end)
        if not ok and Config.Debug then
            print(('[cJobCreator] Target removal failed: %s'):format(err))
        end
    end

    if owned then deleteOwnedProp(entity) end
end

local function addZone(point, radius)
    point.zone = exports.ox_target:addSphereZone({
        name = point.optionNames[1],
        coords = point.coords,
        radius = radius,
        drawSprite = false,
        options = point.options
    })
end

local function resolveModel(names)
    for _, name in ipairs(names) do
        local hash = joaat(name)
        if IsModelInCdimage(hash) and IsModelValid(hash) then
            return hash
        end
    end
end

local function findMapProp(pos, model)
    local entity = GetClosestObjectOfType(pos.x, pos.y, pos.z - 0.75, 1.0, model, true, false, false)
    if entity == 0 or not DoesEntityExist(entity) or IsEntityAMissionEntity(entity)
        or NetworkGetEntityIsNetworked(entity) then return end

    local coords = GetEntityCoords(entity)
    local dx, dy = coords.x - pos.x, coords.y - pos.y
    if dx * dx + dy * dy <= overlapDistance * overlapDistance then return entity end
end

local function spawnProp(point)
    if point.removed or point.loading or point.entity or point.zone
        or GetResourceState('ox_target') ~= 'started' then return end

    local mapProp = findMapProp(point.coords, point.model)
    if mapProp then
        point.entity = mapProp
        exports.ox_target:addLocalEntity(mapProp, point.options)
        return
    end

    local request = {}
    point.loading = request
    local model = point.model

    RequestModel(model)
    local timeout = GetGameTimer() + 5000
    while point.loading == request and not HasModelLoaded(model) and GetGameTimer() < timeout do
        Wait(0)
    end

    if point.loading == request and GetResourceState('ox_target') == 'started' then
        if HasModelLoaded(model) then
            local pos = point.coords
            local min = GetModelDimensions(model)
            local entity = CreateObjectNoOffset(model, pos.x, pos.y, pos.z - 1.0 - min.z, false, false, false)
            if entity ~= 0 and DoesEntityExist(entity) then
                point.entity, point.owned = entity, true
                Entity(entity).state:set(ownerKey, true, false)
                SetEntityAsMissionEntity(entity, true, true)
                SetEntityHeading(entity, point.heading)
                if type(PlaceObjectOnGroundProperly) == 'function' then
                    PlaceObjectOnGroundProperly(entity)
                end
                FreezeEntityPosition(entity, true)
                exports.ox_target:addLocalEntity(entity, point.options)
            end
        end

        if not point.entity then
            addZone(point, 1.2)
            if Config.Debug then print(('[cJobCreator] Target prop unavailable at %s'):format(point.optionNames[1])) end
        end
        point.loading = nil
    end

    SetModelAsNoLongerNeeded(model)
end

local function clearTargets()
    for _, point in ipairs(targets) do
        point.removed = true
        removeTarget(point)
        if point.remove then point:remove() end
    end
    targets = {}
end

function JobTargets.Replace(points)
    clearTargets()
    if GetResourceState('ox_target') ~= 'started' then return end

    local propPoints, usedNames = {}, {}
    for _, data in ipairs(points) do
        if usedNames[data.name] then goto continue end
        usedNames[data.name] = true

        local function canInteract()
            local grade = Framework.GetGroupGrade(data.job)
            return grade ~= nil and grade >= data.grade and (not data.canInteract or data.canInteract())
        end

        local returning = data.kind == 'returnVehicle'
        local option = {
            name = data.name,
            label = data.label,
            icon = data.icon,
            distance = returning and math.max(4.0, Config.InteractDistance) or Config.InteractDistance,
            canInteract = canInteract,
            onSelect = function()
                if canInteract() then data.action() end
            end
        }
        local pos = data.pos
        local coords = vector3(pos.x, pos.y, pos.z)
        local model = not returning and resolveModel(models[data.kind])
        if model then
            local nearby = propPoints[model] or {}
            propPoints[model] = nearby
            local point
            for _, candidate in ipairs(nearby) do
                if #(candidate.coords - coords) <= overlapDistance then
                    point = candidate
                    break
                end
            end
            if not point then
                point = lib.points.new({
                    coords = coords,
                    distance = 35.0,
                    options = {},
                    optionNames = {},
                    model = model,
                    heading = tonumber(pos.heading) or 0.0,
                    onEnter = function(self)
                        CreateThread(function()
                            if self.currentDistance then spawnProp(self) end
                        end)
                    end,
                    onExit = removeTarget
                })
                nearby[#nearby + 1] = point
                targets[#targets + 1] = point
            end
            point.options[#point.options + 1] = option
            point.optionNames[#point.optionNames + 1] = option.name
        else
            local point = { coords = coords, options = { option }, optionNames = { option.name } }
            addZone(point, returning and 3.0 or 1.2)
            targets[#targets + 1] = point
        end
        ::continue::
    end
end

AddEventHandler('onClientResourceStart', function(resource)
    if resource ~= resourceName then return end
    local propModels = {}
    for _, names in pairs(models) do
        for _, name in ipairs(names) do propModels[joaat(name)] = true end
    end
    for _, entity in ipairs(GetGamePool('CObject')) do
        if propModels[GetEntityModel(entity)] then
            deleteOwnedProp(entity)
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == resourceName then clearTargets() end
end)

AddEventHandler('onClientResourceStop', function(resource)
    if resource == resourceName or resource == 'ox_target' then
        clearTargets()
    end
end)
