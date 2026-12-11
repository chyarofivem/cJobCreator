local FrameworkName = nil
ESX = nil
QBCore = nil

-- Detect the framework dynamically
if GetResourceState('es_extended') == 'started' then
    FrameworkName = 'esx'
    ESX = exports['es_extended']:getSharedObject()
elseif GetResourceState('qbx_core') == 'started' then
    FrameworkName = 'qbx'
elseif GetResourceState('qb-core') == 'started' then
    FrameworkName = 'qb'
    QBCore = exports['qb-core']:GetCoreObject()
end

Framework = {}
Framework.Type = FrameworkName
CurrentJob = nil
CurrentJob2 = nil

-- Debug logger
local function DebugLog(message)
    if Config.Debug then
        print('[hPoslovi DEBUG] ' .. message)
    end
end

-- Normalize GetPlayerData
function Framework.GetPlayerData()
    if Framework.Type == 'esx' then
        return ESX.GetPlayerData()
    elseif Framework.Type == 'qbx' then
        return exports.qbx_core:GetPlayerData()
    elseif Framework.Type == 'qb' then
        return QBCore.Functions.GetPlayerData()
    end
    return {}
end

-- Normalize GetPlayerJob (returns jobName, jobGrade)
function Framework.GetPlayerJob()
    local data = Framework.GetPlayerData()
    if Framework.Type == 'esx' then
        if data and data.job then
            return data.job.name, data.job.grade
        end
    elseif Framework.Type == 'qb' or Framework.Type == 'qbx' then
        if data and data.job then
            return data.job.name, data.job.grade.level
        end
    end
    return 'unemployed', 0
end

-- Notify function (framework independent)
function Framework.Notify(msg)
    if Framework.Type == 'esx' then
        ESX.ShowNotification(msg)
    elseif Framework.Type == 'qbx' then
        exports.qbx_core:Notify(msg)
    elseif Framework.Type == 'qb' then
        TriggerEvent('QBCore:Notify', msg)
    end
end

-- Resolve the grade for the group that owns the interaction.
function Framework.GetGroupGrade(name)
    local job = CurrentJob
    local second = CurrentJob2
    local grade = job and job.name == name and tonumber(job.grade) or nil
    local secondGrade = second and second.name == name and tonumber(second.grade) or nil
    if grade and secondGrade then return math.max(grade, secondGrade) end
    return grade or secondGrade
end

-- Open the management menu for the group that owns the laptop.
function Framework.OpenBossMenu(job)
    if Framework.Type == 'esx' and GetResourceState('esx_society') == 'started' then
        lib.callback('hPoslovi:server:getBossOptions', false, function(options)
            if not options then return end
            TriggerEvent('esx_society:openBossMenu', job, function(_, menu)
                if menu and menu.close then menu.close() end
            end, options)
        end, job)
        return
    end

    local player = Framework.GetPlayerData()
    local groupType
    if player.job and player.job.name == job then
        groupType = 'job'
    elseif player.gang and player.gang.name == job then
        groupType = 'gang'
    end

    if groupType and Framework.Type == 'qbx' and GetResourceState('qbx_management') == 'started' then
        exports.qbx_management:OpenBossMenu(groupType)
    elseif groupType and Framework.Type == 'qb' and
        (GetResourceState('qb-management') == 'started' or GetResourceState('qb-bossmenu') == 'started') then
        TriggerEvent(groupType == 'gang' and 'qb-gangmenu:client:OpenMenu' or 'qb-bossmenu:client:OpenMenu')
    else
        DebugLog('Boss menu unavailable for ' .. job)
    end
end

-- Framework-agnostic Spawn Point Clear check
function Framework.IsSpawnPointClear(coords, radius)
    local vehicles = GetGamePool('CVehicle')
    for i = 1, #vehicles do
        local vehCoords = GetEntityCoords(vehicles[i])
        if #(coords - vehCoords) <= radius then
            return false
        end
    end
    return true
end

-- Framework-agnostic Delete Vehicle helper
function Framework.DeleteVehicle(vehicle)
    if DoesEntityExist(vehicle) then
        SetEntityAsMissionEntity(vehicle, true, true)
        DeleteVehicle(vehicle)
        if DoesEntityExist(vehicle) then
            DeleteEntity(vehicle)
        end
    end
end

-- Framework-agnostic Give Keys helper
function Framework.GiveVehicleKeys(vehicle)
    if not DoesEntityExist(vehicle) then return end
    local plate = GetVehicleNumberPlateText(vehicle)
    
    if Framework.Type == 'qb' or Framework.Type == 'qbx' then
        -- Trigger client-side vehiclekeys owner event (supported by qb-vehiclekeys and qbx_vehiclekeys compatibility)
        TriggerEvent('vehiclekeys:client:SetOwner', plate)
    end
end

-- Startup/OnLoad initialization thread
CreateThread(function()
    if Framework.Type == 'esx' then
        while not ESX.IsPlayerLoaded() do
            Wait(10)
        end
        local pData = ESX.GetPlayerData()
        CurrentJob = pData.job
        CurrentJob2 = pData.job2 or { name = 'unemployed', grade = 0 }
    elseif Framework.Type == 'qb' or Framework.Type == 'qbx' then
        while not LocalPlayer.state.isLoggedIn do
            Wait(10)
        end
        local pData = Framework.GetPlayerData()
        if pData and pData.job then
            CurrentJob = { name = pData.job.name, grade = pData.job.grade.level }
        end
        if pData and pData.gang then
            CurrentJob2 = { name = pData.gang.name, grade = pData.gang.grade.level }
        else
            CurrentJob2 = { name = 'unemployed', grade = 0 }
        end
    end
end)

-- Event handlers for PlayerLoaded and JobUpdates
RegisterNetEvent('esx:playerLoaded', function(xPlayer)
    CurrentJob = xPlayer.job
    CurrentJob2 = xPlayer.job2 or { name = 'unemployed', grade = 0 }
    TriggerEvent('hPoslovi:client:refreshJobs')
end)

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', function()
    local pData = Framework.GetPlayerData()
    if pData and pData.job then
        CurrentJob = { name = pData.job.name, grade = pData.job.grade.level }
    end
    if pData and pData.gang then
        CurrentJob2 = { name = pData.gang.name, grade = pData.gang.grade.level }
    else
        CurrentJob2 = { name = 'unemployed', grade = 0 }
    end
    TriggerEvent('hPoslovi:client:refreshJobs')
end)

RegisterNetEvent('qbx_core:client:onPlayerLoaded', function()
    local pData = Framework.GetPlayerData()
    if pData and pData.job then
        CurrentJob = { name = pData.job.name, grade = pData.job.grade.level }
    end
    if pData and pData.gang then
        CurrentJob2 = { name = pData.gang.name, grade = pData.gang.grade.level }
    else
        CurrentJob2 = { name = 'unemployed', grade = 0 }
    end
    TriggerEvent('hPoslovi:client:refreshJobs')
end)

RegisterNetEvent('esx:setJob', function(job)
    CurrentJob = job
end)

RegisterNetEvent('esx:setJob2', function(job)
    CurrentJob2 = job
end)

RegisterNetEvent('QBCore:Client:OnJobUpdate', function(job)
    CurrentJob = { name = job.name, grade = job.grade.level }
end)

RegisterNetEvent('QBCore:Client:OnGangUpdate', function(gang)
    CurrentJob2 = { name = gang.name, grade = gang.grade.level }
end)

RegisterNetEvent('qbx_core:client:onJobUpdate', function(jobName, job)
    if job then
        CurrentJob = { name = jobName, grade = type(job.grade) == "table" and job.grade.level or job.grade }
    else
        CurrentJob = { name = 'unemployed', grade = 0 }
    end
end)

RegisterNetEvent('qbx_core:client:onGangUpdate', function(gangName, gang)
    if gang then
        CurrentJob2 = { name = gangName, grade = gang.grade }
    else
        CurrentJob2 = { name = 'unemployed', grade = 0 }
    end
end)
