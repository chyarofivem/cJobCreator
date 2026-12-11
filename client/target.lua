local models = {
    storage = { 'prop_ld_int_safe_0', 'prop_ld_int_safe_01' },
    wardrobe = { 'p_cs_locker_01_s' },
    parking = { 'prop_parkingpay' },
    boss = { 'as_prop_as_laptop_01a' }
}

local targets = {}
JobTargets = {}

local function removeTarget(point)
    point.loading = nil
    if GetResourceState('ox_target') == 'started' then
        if point.zone then
            exports.ox_target:removeZone(point.zone, true)
        elseif point.entity then
            exports.ox_target:removeLocalEntity(point.entity, point.option.name)
        end
    end

    if point.entity then
        DeleteEntity(point.entity)
    end
    point.zone, point.entity = nil, nil
end

local function addZone(point, radius)
    point.zone = exports.ox_target:addSphereZone({
        name = point.option.name,
        coords = point.coords,
        radius = radius,
        drawSprite = false,
        options = { point.option }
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

local function spawnProp(point)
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
                SetEntityAsMissionEntity(entity, true, true)
                SetEntityHeading(entity, point.heading)
                if type(PlaceObjectOnGroundProperly) == 'function' then
                    PlaceObjectOnGroundProperly(entity)
                end
                FreezeEntityPosition(entity, true)
                point.entity = entity
                exports.ox_target:addLocalEntity(entity, { point.option })
            end
        end

        if not point.entity then
            addZone(point, 1.2)
            if Config.Debug then print(('[cJobCreator] Target prop unavailable at %s'):format(point.option.name)) end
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

    for _, data in ipairs(points) do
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
        local point

        if model then
            point = lib.points.new({
                coords = coords,
                distance = 35.0,
                option = option,
                model = model,
                heading = tonumber(pos.heading) or 0.0,
                onEnter = function(self)
                    CreateThread(function()
                        if not self.removed and self.currentDistance then spawnProp(self) end
                    end)
                end,
                onExit = removeTarget
            })
        else
            point = { coords = coords, option = option }
            addZone(point, returning and 3.0 or 1.2)
        end

        targets[#targets + 1] = point
    end
end

AddEventHandler('onClientResourceStop', function(resource)
    if resource == GetCurrentResourceName() or resource == 'ox_target' then
        clearTargets()
    end
end)
