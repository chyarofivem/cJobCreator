lib.locale(Config.Locale)
local defaultBossGrade = (Config.IfNotGrades[#Config.IfNotGrades] or {}).grade or 3

-- Helper function for debug logging
local function DebugLog(message)
    if Config.Debug then
        print('[hPoslovi DEBUG] ' .. message)
    end
end

local datafaz = {} 
local AllJobsData = nil

exports('HasBossMenu', function(jobName)
    if not AllJobsData then return false end
    for _, v in pairs(AllJobsData) do
        if v.job == jobName and v.bossmenu and v.bossmenu.pos then
            return true
        end
    end
    return false
end)

-- HELPER: Get Locales Table for NUI Translation
local function GetLocalesTable()
    local fileContent = LoadResourceFile(GetCurrentResourceName(), 'locales/' .. Config.Locale .. '.json')
    if fileContent then
        local decoded = json.decode(fileContent)
        if decoded then
            return decoded
        end
    end
    return {}
end

-- =======================================================
-- OX_LIB MENUS (wardrobe, garage, helipad)
-- =======================================================

local WARDROBE_MENU = 'hPoslovi_wardrobe'
local WARDROBE_DELETE_MENU = 'hPoslovi_wardrobe_delete'
local GARAGE_MENU = 'hPoslovi_garage'
local HELIPAD_MENU = 'hPoslovi_helipad'

-- HELPER: Sorted keys of an outfits table
local function SortedOutfitNames(outfits)
    local names = {}
    for name in pairs(outfits or {}) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

local function WearOutfit(outfitName, outfitData)
    exports['illenium-appearance']:setPlayerAppearance(outfitData)
    Framework.Notify(locale('outfit_applied', outfitName))
end

local function PromptSaveOutfit(job)
    local input = lib.inputDialog(locale('ui_save_outfit'), {
        {
            type = 'input',
            label = locale('ui_outfit_name'),
            description = locale('ui_save_outfit_desc'),
            required = true,
            min = 3,
            max = 50
        }
    })
    if not input or not input[1] then return end

    local outfitName = input[1]:match('^%s*(.-)%s*$')
    if #outfitName < 3 then
        Framework.Notify(locale('ui_err_outfit_name'))
        return
    end

    local appearance = exports['illenium-appearance']:getPedAppearance(PlayerPedId())
    if appearance then
        TriggerServerEvent('hPoslovi:server:saveJobOutfit', job, outfitName, appearance)
    else
        Framework.Notify(locale('failed_appearance'))
    end
end

local function ConfirmDeleteOutfit(job, outfitName)
    local answer = lib.alertDialog({
        header = locale('ui_delete_outfit_title', outfitName),
        content = locale('ui_delete_outfit_body'),
        size = 'xs',
        centered = false,
        cancel = true,
        labels = { confirm = locale('ui_delete_outfit'), cancel = locale('ui_cancel') }
    })
    if answer == 'confirm' then
        TriggerServerEvent('hPoslovi:server:deleteJobOutfit', job, outfitName)
    end
end

-- WARDROBE FUNCTION - ILLENIUM APPEARANCE + OX_LIB CONTEXT MENU
function OpenWardrobe(job)
    local jobGrade = Framework.GetGroupGrade(job)
    if not jobGrade then return end

    -- Get boss grade for this job from database via callback
    lib.callback('hPoslovi:server:getBossGrade', false, function(bossGrade)
        local canManageOutfits = bossGrade and jobGrade >= bossGrade

        lib.callback('hPoslovi:server:getJobOutfits', false, function(outfits)
            outfits = outfits or {}
            local names = SortedOutfitNames(outfits)
            local options = {}

            for _, outfitName in ipairs(names) do
                options[#options + 1] = {
                    title = outfitName,
                    icon = 'shirt',
                    onSelect = function()
                        WearOutfit(outfitName, outfits[outfitName])
                    end
                }
            end

            if #names == 0 then
                options[#options + 1] = {
                    title = canManageOutfits and locale('ui_no_outfits_manage') or locale('ui_no_outfits'),
                    disabled = true
                }
            end

            options[#options + 1] = {
                title = locale('ui_change_appearance'),
                description = locale('ui_change_appearance_desc'),
                icon = 'user-pen',
                onSelect = function()
                    TriggerEvent('illenium-appearance:client:openClothingShop', true)
                end
            }

            if canManageOutfits then
                options[#options + 1] = {
                    title = locale('ui_save_outfit'),
                    description = locale('ui_save_outfit_desc'),
                    icon = 'floppy-disk',
                    onSelect = function()
                        PromptSaveOutfit(job)
                    end
                }

                if #names > 0 then
                    local deleteOptions = {}
                    for _, outfitName in ipairs(names) do
                        deleteOptions[#deleteOptions + 1] = {
                            title = outfitName,
                            icon = 'trash',
                            iconColor = '#f87171',
                            onSelect = function()
                                ConfirmDeleteOutfit(job, outfitName)
                            end
                        }
                    end

                    lib.registerContext({
                        id = WARDROBE_DELETE_MENU,
                        title = locale('ui_delete_outfit'),
                        menu = WARDROBE_MENU,
                        options = deleteOptions
                    })

                    options[#options + 1] = {
                        title = locale('ui_delete_outfit'),
                        description = locale('ui_delete_outfit_desc'),
                        icon = 'trash',
                        menu = WARDROBE_DELETE_MENU
                    }
                end
            end

            lib.registerContext({
                id = WARDROBE_MENU,
                title = locale('ui_wardrobe'),
                options = options
            })
            lib.showContext(WARDROBE_MENU)
        end, job)
    end, job)
end

-- HELPER: Context menu of the vehicles a player's rank can take out
local function ShowVehicleMenu(menuId, title, vehicles, icon, emptyText, job, onPick)
    local jobGrade = Framework.GetGroupGrade(job)
    if not jobGrade then return end
    local options = {}

    for _, vehicle in ipairs(vehicles or {}) do
        local minGrade = tonumber(vehicle.min_grade) or 0
        if jobGrade >= minGrade then
            local rank = minGrade > 0 and locale('ui_from_rank', minGrade) or locale('ui_any_rank')
            local r = tonumber(vehicle.color_r) or 255
            local g = tonumber(vehicle.color_g) or 255
            local b = tonumber(vehicle.color_b) or 255
            local metadata = nil
            if vehicle.plate and vehicle.plate ~= '' then
                metadata = { { label = locale('ui_plate'), value = vehicle.plate } }
            end

            options[#options + 1] = {
                title = vehicle.label,
                description = ('%s · %s'):format(vehicle.model, rank),
                icon = icon,
                iconColor = ('#%02x%02x%02x'):format(r, g, b),
                metadata = metadata,
                onSelect = function()
                    onPick(vehicle)
                end
            }
        end
    end

    if #options == 0 then
        options[1] = { title = emptyText, disabled = true }
    end

    lib.registerContext({ id = menuId, title = title, options = options })
    lib.showContext(menuId)
end

-- GARAGE FUNCTION (Player Usage) - OX_LIB CONTEXT MENU
function OpenGarage(data, job)
    local jobData = nil
    for k,v in pairs(data) do
        if v.job == job then 
            jobData = v 
            break 
        end
    end

    if not jobData then 
        Framework.Notify(locale('job_data_not_found'))
        return 
    end

    -- Ensure garage structure exists
    if not jobData.garage then
        Framework.Notify(locale('garage_not_configured'))
        return
    end

    -- Load car vehicles from database (car type only)
    lib.callback('hPoslovi:server:getJobVehicles', false, function(vehicles)
        ShowVehicleMenu(GARAGE_MENU, locale('ui_nav_garage'), vehicles, 'car', locale('ui_no_vehicles_rank'), job, function(vehicle)
            SpawnJobVehicle(vehicle, jobData.garage, job)
        end)
    end, job, 'car')
end

-- SPAWN VEHICLE FUNCTION - DATABASE VERSION
function SpawnJobVehicle(vehicleData, garageData, job)
    local jobGrade = Framework.GetGroupGrade(job)
    if not jobGrade then return end
    
    -- Support both old format (args) and new database format
    local args = vehicleData.args or vehicleData
    local gradoJob = tonumber(args.grado or args.min_grade) or 0
    
    -- Grade Check
    if jobGrade < gradoJob then
        Framework.Notify(locale('gradobasso'))
        return
    end

    -- Validate spawn point
    if not garageData.pos2 then 
        Framework.Notify(locale('garage_spawn_not_set')) 
        return 
    end

    local spawnCoords = vector3(garageData.pos2.x, garageData.pos2.y, garageData.pos2.z)
    local heading = garageData.heading or 0.0

    -- Check if spawn point is clear
    if not Framework.IsSpawnPointClear(spawnCoords, 3.0) then
        Framework.Notify(locale('placeoccupat'))
        return
    end

    -- Model validation
    local model = args.model or vehicleData.model
    local modelHash = type(model) == 'string' and joaat(model) or model
    
    if not IsModelInCdimage(modelHash) then 
        Framework.Notify(locale('invalid_model_msg', tostring(model))) 
        return 
    end

    if not IsModelAVehicle(modelHash) then
        Framework.Notify(locale('model_not_vehicle', tostring(model)))
        return
    end

    -- Load model
    RequestModel(modelHash)
    local timeout = 0
    while not HasModelLoaded(modelHash) and timeout < 5000 do 
        Wait(10) 
        timeout = timeout + 10
    end

    if not HasModelLoaded(modelHash) then
        Framework.Notify(locale('failed_load_veh'))
        return
    end

    -- Create vehicle
    local vehicle = CreateVehicle(modelHash, spawnCoords.x, spawnCoords.y, spawnCoords.z, heading, true, false)
    
    if not DoesEntityExist(vehicle) then
        Framework.Notify(locale('failed_create_veh'))
        SetModelAsNoLongerNeeded(modelHash)
        return
    end

    -- Wait for vehicle to be fully created
    local vehicleTimeout = 0
    while not DoesEntityExist(vehicle) and vehicleTimeout < 2000 do
        Wait(10)
        vehicleTimeout = vehicleTimeout + 10
    end

    -- Essential Network & Entity setup
    SetEntityAsMissionEntity(vehicle, true, true)
    SetVehicleHasBeenOwnedByPlayer(vehicle, true)
    SetVehicleNeedsToBeHotwired(vehicle, false)
    SetVehRadioStation(vehicle, 'OFF')
    
    -- Handle Color (Supports database format color_r/g/b and old colore format)
    local r, g, b = nil, nil, nil
    if vehicleData.color_r and vehicleData.color_g and vehicleData.color_b then
        r = tonumber(vehicleData.color_r)
        g = tonumber(vehicleData.color_g)
        b = tonumber(vehicleData.color_b)
    elseif args and args.colore then
        r = tonumber(args.colore.r or args.colore.x)
        g = tonumber(args.colore.g or args.colore.y)
        b = tonumber(args.colore.b or args.colore.z)
    end

    if r and g and b then
        SetVehicleColours(vehicle, 0, 0)
        SetVehicleCustomPrimaryColour(vehicle, r, g, b)
        SetVehicleCustomSecondaryColour(vehicle, r, g, b)
    end

    -- Handle Plate (supports both formats)
    local plate = vehicleData.plate or args.targa
    if plate and plate ~= "" then
        SetVehicleNumberPlateText(vehicle, tostring(plate))
    end

    -- Handle Mods (supports both formats)
    local fullkit = args.fullkit == true or tonumber(args.fullkit) == 1
    if fullkit then
        SetVehicleModKit(vehicle, 0)
        SetVehicleMod(vehicle, 11, 3, false) -- Engine
        SetVehicleMod(vehicle, 12, 2, false) -- Brakes
        SetVehicleMod(vehicle, 13, 2, false) -- Transmission
        SetVehicleMod(vehicle, 15, 3, false) -- Suspension
        ToggleVehicleMod(vehicle, 18, true) -- Turbo
        ToggleVehicleMod(vehicle, 22, true) -- Xenon
    end

    -- Clean up model
    SetModelAsNoLongerNeeded(modelHash)

    -- Put player in vehicle
    TaskWarpPedIntoVehicle(PlayerPedId(), vehicle, -1)
    Framework.GiveVehicleKeys(vehicle)
    Framework.Notify(locale('vehspawned'))
end

-- HELIPAD GARAGE FUNCTION (Player Usage) - OX_LIB CONTEXT MENU
function OpenHelipad(data, job)
    local jobData = nil
    for k,v in pairs(data) do
        if v.job == job then 
            jobData = v 
            break 
        end
    end

    if not jobData then 
        Framework.Notify(locale('job_data_not_found'))
        return 
    end

    -- Ensure helipad structure exists
    if not jobData.helipad then
        Framework.Notify(locale('helipad_not_configured'))
        return
    end

    -- Load helicopter vehicles from database (heli type only)
    lib.callback('hPoslovi:server:getJobVehicles', false, function(vehicles)
        ShowVehicleMenu(HELIPAD_MENU, locale('ui_nav_helipad'), vehicles, 'helicopter', locale('ui_no_helicopters_rank'), job, function(vehicle)
            SpawnJobHelicopter(vehicle, jobData.helipad, job)
        end)
    end, job, 'heli')
end

-- SPAWN HELICOPTER FUNCTION
function SpawnJobHelicopter(vehicleData, helipadData, job)
    local jobGrade = Framework.GetGroupGrade(job)
    if not jobGrade then return end
    
    local args = vehicleData.args or vehicleData
    local gradoJob = tonumber(args.grado or args.min_grade) or 0
    
    -- Grade Check
    if jobGrade < gradoJob then
        Framework.Notify(locale('gradobasso'))
        return
    end

    -- Validate spawn point
    if not helipadData.pos2 then 
        Framework.Notify(locale('helipad_spawn_not_set')) 
        return 
    end

    local spawnCoords = vector3(helipadData.pos2.x, helipadData.pos2.y, helipadData.pos2.z)
    local heading = helipadData.heading or 0.0

    if not Framework.IsSpawnPointClear(spawnCoords, 5.0) then
        Framework.Notify(locale('placeoccupat'))
        return
    end

    -- Model validation
    local model = args.model or vehicleData.model
    local modelHash = type(model) == 'string' and joaat(model) or model
    
    if not IsModelInCdimage(modelHash) then 
        Framework.Notify(locale('invalid_model_msg', tostring(model))) 
        return 
    end

    if not IsModelAVehicle(modelHash) then
        Framework.Notify(locale('model_not_vehicle', tostring(model)))
        return
    end

    -- Load model
    RequestModel(modelHash)
    local timeout = 0
    while not HasModelLoaded(modelHash) and timeout < 5000 do 
        Wait(10) 
        timeout = timeout + 10
    end

    if not HasModelLoaded(modelHash) then
        Framework.Notify(locale('failed_load_veh'))
        return
    end

    -- Create helicopter
    local vehicle = CreateVehicle(modelHash, spawnCoords.x, spawnCoords.y, spawnCoords.z, heading, true, false)
    
    if not DoesEntityExist(vehicle) then
        Framework.Notify(locale('failed_create_veh'))
        SetModelAsNoLongerNeeded(modelHash)
        return
    end

    local vehicleTimeout = 0
    while not DoesEntityExist(vehicle) and vehicleTimeout < 2000 do
        Wait(10)
        vehicleTimeout = vehicleTimeout + 10
    end

    -- Essential Network & Entity setup
    SetEntityAsMissionEntity(vehicle, true, true)
    SetVehicleHasBeenOwnedByPlayer(vehicle, true)
    SetVehicleNeedsToBeHotwired(vehicle, false)
    SetVehRadioStation(vehicle, 'OFF')
    
    -- Handle Color
    local r, g, b = nil, nil, nil
    if vehicleData.color_r and vehicleData.color_g and vehicleData.color_b then
        r = tonumber(vehicleData.color_r)
        g = tonumber(vehicleData.color_g)
        b = tonumber(vehicleData.color_b)
    elseif args and args.colore then
        r = tonumber(args.colore.r or args.colore.x)
        g = tonumber(args.colore.g or args.colore.y)
        b = tonumber(args.colore.b or args.colore.z)
    end

    if r and g and b then
        SetVehicleColours(vehicle, 0, 0)
        SetVehicleCustomPrimaryColour(vehicle, r, g, b)
        SetVehicleCustomSecondaryColour(vehicle, r, g, b)
    end

    -- Handle Plate
    local plate = vehicleData.plate or args.targa
    if plate and plate ~= "" then
        SetVehicleNumberPlateText(vehicle, tostring(plate))
    end

    -- Handle Mods
    local fullkit = args.fullkit == true or tonumber(args.fullkit) == 1
    if fullkit then
        SetVehicleModKit(vehicle, 0)
        SetVehicleMod(vehicle, 11, 3, false)
        SetVehicleMod(vehicle, 12, 2, false)
        SetVehicleMod(vehicle, 13, 2, false)
        SetVehicleMod(vehicle, 15, 3, false)
        ToggleVehicleMod(vehicle, 18, true)
        ToggleVehicleMod(vehicle, 22, true)
    end

    SetModelAsNoLongerNeeded(modelHash)
    TaskWarpPedIntoVehicle(PlayerPedId(), vehicle, -1)
    Framework.GiveVehicleKeys(vehicle)
    Framework.Notify(locale('vehspawned'))
end

function OpenMenu(label, job, modifica)
    
    if modifica then 
        DebugLog('Loading job data from database: ' .. job)
        lib.callback('hPoslovi:server:getAllJobs', false, function(data)
            for _, v in pairs(data or {}) do
                if v.job == job then 
                    datafaz = v
                    if not datafaz.garage then
                        datafaz.garage = { veicoli = {} }
                    end
                    
                    SetNuiFocus(true, true)
                    SendNUIMessage({
                        action = 'open',
                        mode = 'creator',
                        isModifying = true,
                        data = datafaz,
                        locales = GetLocalesTable(),
                        language = Config.Locale,
                        accent = Config.AccentColor
                    })
                    break
                end
            end
        end)
    else
        datafaz = {
            job = job,
            label = label,
            bossmenu = { gradoboss = defaultBossGrade },
            garage = {},
            inv = {},
            gradi = {}
        }
        
        SetNuiFocus(true, true)
        SendNUIMessage({
            action = 'open',
            mode = 'creator',
            isModifying = false,
            data = datafaz,
            locales = GetLocalesTable(),
            language = Config.Locale,
            accent = Config.AccentColor
        })
    end
end

-- =======================================================
-- NUI CALLBACKS
-- =======================================================

RegisterNUICallback('close', function(data, cb)
    SetNuiFocus(false, false)
    cb('ok')
end)

RegisterNUICallback('getCoords', function(data, cb)
    local coords = GetEntityCoords(PlayerPedId())
    local heading = GetEntityHeading(PlayerPedId())
    cb({ x = coords.x, y = coords.y, z = coords.z, heading = heading })
end)

local function CommitNuiChange(callback, cb, ...)
    lib.callback(callback, false, function(result)
        cb(result or { ok = false })
    end, ...)
end

RegisterNUICallback('addVehicle', function(data, cb)
    if data and data.job and data.vehicle then
        CommitNuiChange('hPoslovi:server:addVehicle', cb, data.job, data.vehicle)
    else
        cb({ ok = false })
    end
end)

RegisterNUICallback('deleteVehicle', function(data, cb)
    if data and data.id and data.job then
        CommitNuiChange('hPoslovi:server:deleteVehicle', cb, data.id, data.job)
    else
        cb({ ok = false })
    end
end)

RegisterNUICallback('getJobVehicles', function(data, cb)
    if data and data.job then
        lib.callback('hPoslovi:server:getJobVehicles', false, function(vehicles)
            cb(vehicles or {})
        end, data.job, 'car')
    else
        cb({})
    end
end)

RegisterNUICallback('getJobHeliVehicles', function(data, cb)
    if data and data.job then
        lib.callback('hPoslovi:server:getJobVehicles', false, function(vehicles)
            cb(vehicles or {})
        end, data.job, 'heli')
    else
        cb({})
    end
end)

RegisterNUICallback('addHeliVehicle', function(data, cb)
    if data and data.job and data.vehicle then
        data.vehicle.vehicle_type = 'heli'
        CommitNuiChange('hPoslovi:server:addVehicle', cb, data.job, data.vehicle)
    else
        cb({ ok = false })
    end
end)

RegisterNUICallback('saveJob', function(data, cb)
    if data and data.data then
        CommitNuiChange('hPoslovi:server:saveJob', cb, data.data, data.isModifying)
    else
        cb({ ok = false })
    end
end)

RegisterNUICallback('deleteJob', function(data, cb)
    if data and data.job then
        CommitNuiChange('hPoslovi:server:deleteJob', cb, data.job)
    else
        cb({ ok = false })
    end
end)

-- EVENTS
RegisterNetEvent('hPoslovi:client:openEditMenu', function()
    lib.callback('hPoslovi:server:getAllJobs', false, function(data)
        if not data or #data == 0 then
            Framework.Notify(locale('no_jobs_found'))
            return
        end

        local jobs = {}
        for _, v in pairs(data) do
            jobs[#jobs + 1] = v
        end
        table.sort(jobs, function(a, b) return tostring(a.label):lower() < tostring(b.label):lower() end)

        local options = {}
        for _, v in ipairs(jobs) do
            options[#options + 1] = {
                title = v.label,
                description = v.job,
                icon = 'briefcase',
                arrow = true,
                onSelect = function()
                    OpenMenu('', v.job, true)
                end
            }
        end

        lib.registerContext({
            id = 'hPoslovi_select_job',
            title = locale('ui_select_job'),
            options = options
        })
        lib.showContext('hPoslovi_select_job')
    end)
end)

RegisterNetEvent('hPoslovi:client:openCreateMenu', function()
    local input = lib.inputDialog(locale('ui_create_job'), {
        { type = 'input', label = locale('ui_display_name'), required = true },
        { type = 'input', label = locale('ui_job_id'), description = locale('ui_job_id_help'), required = true }
    })
    if not input then return end

    local label = (input[1] or ''):match('^%s*(.-)%s*$')
    local name = (input[2] or ''):lower():gsub('%s+', '')
    if label == '' or name == '' then
        Framework.Notify(locale('compile'))
        return
    end

    OpenMenu(label, name, false)
end)

local function ReturnVehicle()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then return end

    Framework.DeleteVehicle(vehicle)
    if not DoesEntityExist(vehicle) then
        Framework.Notify(locale('vehdeposited'))
    end
end

local function IsDriving()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    return vehicle ~= 0 and GetPedInVehicleSeat(vehicle, -1) == ped
end

local function CreateTargets(jobs)
    AllJobsData = jobs
    local points = {}

    for _, job in pairs(jobs) do
        local name = job.job
        local function add(kind, pos, label, icon, grade, action, storageId)
            if type(pos) ~= 'table' or not pos.x or not pos.y or not pos.z then return end
            points[#points + 1] = {
                name = ('cJobCreator:%s:%s:%s'):format(name, kind, storageId or ''),
                kind = kind,
                pos = pos,
                label = label,
                icon = icon,
                job = name,
                grade = tonumber(grade) or 0,
                canInteract = kind == 'returnVehicle' and IsDriving or nil,
                action = action
            }
        end

        local boss = job.bossmenu
        if boss then
            add('boss', boss.pos, locale('textuibossmenu'), 'fa-solid fa-laptop', boss.gradoboss, function()
                Framework.OpenBossMenu(name)
            end)
        end

        for index, inventory in pairs(job.inv or {}) do
            local id = inventory.id or tostring(index)
            add('storage', inventory.pos, inventory.label or locale('textuideposito'), 'fa-solid fa-vault',
                inventory.grado, function()
                    exports.ox_inventory:openInventory('stash', name .. id)
                end, id)
        end

        add('wardrobe', job.camerino, locale('textuiwardrobe'), 'fa-solid fa-shirt', 0, function()
            OpenWardrobe(name)
        end)

        local garage = job.garage
        if garage and garage.pos1 then
            add('parking', garage.pos1, locale('texuigarage1'), 'fa-solid fa-car', 0, function()
                OpenGarage(jobs, name)
            end)
            add('returnVehicle', garage.pos2, locale('texuigarage2'), 'fa-solid fa-square-parking', 0, ReturnVehicle, 'garage')
        end

        local helipad = job.helipad
        if helipad and helipad.pos1 then
            add('parking', helipad.pos1, locale('texuihelipad1'), 'fa-solid fa-helicopter', 0, function()
                OpenHelipad(jobs, name)
            end, 'helipad')
            add('returnVehicle', helipad.pos2, locale('texuihelipad2'), 'fa-solid fa-square-parking', 0, ReturnVehicle, 'helipad')
        end
    end

    JobTargets.Replace(points)
end

local refreshId = 0
local function RefreshTargets()
    refreshId = refreshId + 1
    local request = refreshId
    lib.callback('hPoslovi:server:getAllJobs', false, function(jobs)
        if request == refreshId and jobs then
            CreateTargets(jobs)
        end
    end)
end

RegisterNetEvent('hPoslovi:client:refreshJobs', RefreshTargets)
AddEventHandler('onClientResourceStart', function(resource)
    if resource == GetCurrentResourceName() or resource == 'ox_target' then
        RefreshTargets()
    end
end)

-- Refresh vehicle list when updated
RegisterNetEvent('hPoslovi:client:refreshVehicles', function(jobName)
    if datafaz and datafaz.job == jobName then
        Wait(100)
    end
end)

-- BAZA COMMAND - set GPS waypoint to Vehicle Get (garage_retrieve) position
RegisterCommand(Config.BaseCommand, function()
    local jobName, jobGrade = Framework.GetPlayerJob()

    if not jobName or jobName == 'unemployed' then
        Framework.Notify(locale('noperms'))
        return
    end

    lib.callback('hPoslovi:server:getGarageRetrievePos', false, function(pos)
        if pos and pos.x and pos.y then
            SetNewWaypoint(pos.x, pos.y)
        else
            Framework.Notify(locale('garage_not_configured'))
        end
    end, jobName)
end, false)