lib.locale(Config.Locale)
local defaultBossGrade = (Config.IfNotGrades[#Config.IfNotGrades] or {}).grade or 3
lib.versionCheck('chyarofivem/cJobCreator')

local jobOutfits = {}
local registeredStashes = {}
local dbInitialized = false

-- Helper function for debug logging
local function DebugLog(message)
    if Config.Debug then
        print('[hPoslovi DEBUG] ' .. message)
    end
end

local function RegisterStash(jobName, stash, legacyPos, disabled)
    local pos = stash.x and stash.y and stash.z and vector3(stash.x, stash.y, stash.z) or legacyPos
    exports.ox_inventory:RegisterStash(jobName .. stash.inventory_id, stash.label, tonumber(stash.slots),
        tonumber(stash.max_weight), false, disabled and {} or { [jobName] = tonumber(stash.min_grade) or 0 }, pos)
end

local function RegisterJobStashes(jobName)
    local stashes = MySQL.query.await([[
        SELECT i.*, p.x AS legacy_x, p.y AS legacy_y, p.z AS legacy_z
        FROM hposlovi_inventories i
        LEFT JOIN hposlovi_positions p ON p.job_name = i.job_name
            AND p.position_type = 'inventory' AND p.position_id = i.inventory_id
        WHERE i.job_name = ?
    ]], { jobName })
    local current = {}
    for _, stash in ipairs(stashes) do
        current[stash.inventory_id] = stash
        local legacyPos = stash.legacy_x and vector3(stash.legacy_x, stash.legacy_y, stash.legacy_z) or nil
        RegisterStash(jobName, stash, legacyPos)
    end

    for id, stash in pairs(registeredStashes[jobName] or {}) do
        if not current[id] then RegisterStash(jobName, stash, nil, true) end
    end
    registeredStashes[jobName] = next(current) and current or nil
end

local function ProvisionBossSocieties(jobs)
    if Framework.Type ~= 'esx' or GetResourceState('esx_society') ~= 'started' then return end
    local canCreateAccounts = GetResourceState('esx_addonaccount') == 'started' and MySQL.scalar.await([[
        SELECT 1 FROM information_schema.TABLES
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'addon_account'
    ]])
    local refreshAccounts = false
    for _, job in ipairs(jobs) do
        local society = Framework.RegisterSociety(job.job_name, job.job_label)
        local account = 'society_' .. job.job_name
        if canCreateAccounts and society and society.account == account
            and not MySQL.scalar.await('SELECT 1 FROM addon_account WHERE name = ?', { account }) then
            local inserted = MySQL.update.await(
                'INSERT IGNORE INTO addon_account (name, label, shared) VALUES (?, ?, 1)',
                { account, job.job_label }
            )
            refreshAccounts = refreshAccounts or (inserted and inserted > 0)
        end
    end
    if refreshAccounts then TriggerEvent('esx_addonaccount:refreshAccounts') end
end

local function ProvisionSavedBossSocieties()
    if Framework.Type ~= 'esx' or GetResourceState('esx_society') ~= 'started' then return end
    local jobs = MySQL.query.await([[
        SELECT DISTINCT j.job_name, j.job_label
        FROM hposlovi_jobs j
        JOIN hposlovi_positions p ON p.job_name = j.job_name AND p.position_type = 'bossmenu'
    ]])
    ProvisionBossSocieties(jobs)
end

AddEventHandler('onResourceStart', function(resource)
    if dbInitialized and (resource == 'esx_society' or resource == 'esx_addonaccount') then
        ProvisionSavedBossSocieties()
    end
end)

AddEventHandler('esx:sqlCatalogReady', function(tables)
    if dbInitialized and tables and tables.addon_account then ProvisionSavedBossSocieties() end
end)

local function EnsureColumn(tableName, column, definition)
    local exists = MySQL.scalar.await([[
        SELECT COUNT(*) FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?
    ]], { tableName, column })
    if tonumber(exists) == 0 then
        MySQL.query.await(('ALTER TABLE `%s` ADD COLUMN `%s` %s'):format(tableName, column, definition))
    end
end

-- ========================================
-- INITIALIZATION & BOOTSTRAP (MySQL.ready)
-- ========================================

MySQL.ready(function()
    DebugLog("oxmysql is ready, starting schema bootstrap...")

    -- Schema Bootstrap: Create tables if they don't exist yet
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `hposlovi_jobs` (
            `id`          int(11)      NOT NULL AUTO_INCREMENT,
            `job_name`    varchar(50)  NOT NULL UNIQUE,
            `job_label`   varchar(100) NOT NULL,
            `created_at`  timestamp    DEFAULT CURRENT_TIMESTAMP,
            `job_grades`  longtext     DEFAULT NULL,
            PRIMARY KEY (`id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]], {})

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `hposlovi_positions` (
            `id`            int(11)      NOT NULL AUTO_INCREMENT,
            `job_name`      varchar(50)  NOT NULL,
            `position_type` varchar(50)  NOT NULL,
            `position_id`   varchar(50)  DEFAULT NULL,
            `x`             float        NOT NULL,
            `y`             float        NOT NULL,
            `z`             float        NOT NULL,
            `heading`       float        DEFAULT NULL,
            `extra_data`    text         DEFAULT NULL,
            PRIMARY KEY (`id`),
            KEY `job_name` (`job_name`),
            CONSTRAINT `fk_positions_job` FOREIGN KEY (`job_name`)
                REFERENCES `hposlovi_jobs` (`job_name`) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]], {})

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `hposlovi_inventories` (
            `id`           int(11)      NOT NULL AUTO_INCREMENT,
            `job_name`     varchar(50)  NOT NULL,
            `inventory_id` varchar(50)  NOT NULL,
            `label`        varchar(100) NOT NULL,
            `slots`        int(11)      NOT NULL DEFAULT 50,
            `max_weight`   int(11)      NOT NULL DEFAULT 100000,
            `min_grade`    int(11)      DEFAULT 0,
            `x`            float        DEFAULT NULL,
            `y`            float        DEFAULT NULL,
            `z`            float        DEFAULT NULL,
            `heading`      float        DEFAULT NULL,
            PRIMARY KEY (`id`),
            KEY `job_name` (`job_name`),
            CONSTRAINT `fk_inventories_job` FOREIGN KEY (`job_name`)
                REFERENCES `hposlovi_jobs` (`job_name`) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]], {})

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `hposlovi_vehicles` (
            `id`           int(11)      NOT NULL AUTO_INCREMENT,
            `job_name`     varchar(50)  NOT NULL,
            `label`        varchar(100) NOT NULL,
            `model`        varchar(50)  NOT NULL,
            `color_r`      int(11)      DEFAULT 255,
            `color_g`      int(11)      DEFAULT 255,
            `color_b`      int(11)      DEFAULT 255,
            `plate`        varchar(20)  DEFAULT NULL,
            `fullkit`      tinyint(1)   DEFAULT 0,
            `min_grade`    int(11)      DEFAULT 0,
            `vehicle_type` varchar(10)  NOT NULL DEFAULT 'car',
            PRIMARY KEY (`id`),
            KEY `job_name` (`job_name`),
            CONSTRAINT `fk_vehicles_job` FOREIGN KEY (`job_name`)
                REFERENCES `hposlovi_jobs` (`job_name`) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]], {})

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `hposlovi_outfits` (
            `id`          int(11)      NOT NULL AUTO_INCREMENT,
            `job_name`    varchar(50)  NOT NULL,
            `outfit_name` varchar(100) NOT NULL,
            `outfit_data` longtext     NOT NULL,
            `created_at`  timestamp    DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            UNIQUE KEY `unique_outfit` (`job_name`, `outfit_name`),
            KEY `job_name` (`job_name`),
            CONSTRAINT `fk_outfits_job` FOREIGN KEY (`job_name`)
                REFERENCES `hposlovi_jobs` (`job_name`) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]], {})

    local positionType = MySQL.scalar.await([[
        SELECT COLUMN_TYPE FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'hposlovi_positions' AND COLUMN_NAME = 'position_type'
    ]])
    if positionType ~= 'varchar(50)' then
        MySQL.query.await('ALTER TABLE hposlovi_positions MODIFY COLUMN position_type varchar(50) NOT NULL')
    end

    EnsureColumn('hposlovi_positions', 'heading', 'float DEFAULT NULL')
    EnsureColumn('hposlovi_inventories', 'x', 'float DEFAULT NULL')
    EnsureColumn('hposlovi_inventories', 'y', 'float DEFAULT NULL')
    EnsureColumn('hposlovi_inventories', 'z', 'float DEFAULT NULL')
    EnsureColumn('hposlovi_inventories', 'heading', 'float DEFAULT NULL')
    EnsureColumn('hposlovi_jobs', 'job_grades', 'longtext DEFAULT NULL')
    EnsureColumn('hposlovi_vehicles', 'vehicle_type', "varchar(10) NOT NULL DEFAULT 'car'")

    print('[hPoslovi] Schema bootstrap complete.')

    -- Runtime Load
    DebugLog('Loading jobs from database...')
    local jobs = MySQL.query.await('SELECT * FROM hposlovi_jobs', {})
    
    if jobs then
        for _, job in ipairs(jobs) do
            DebugLog('Loading inventories for: ' .. job.job_name)
            
            RegisterJobStashes(job.job_name)

            -- Load outfits into memory
            jobOutfits[job.job_name] = {}
            local outfits = MySQL.query.await('SELECT * FROM hposlovi_outfits WHERE job_name = ?', {job.job_name})
            if outfits then
                for _, outfit in ipairs(outfits) do
                    jobOutfits[job.job_name][outfit.outfit_name] = json.decode(outfit.outfit_data)
                end
                DebugLog('Loaded ' .. #outfits .. ' outfits for ' .. job.job_name)
            end
        end
    end
    
    -- Register jobs dynamically in framework memory
    Framework.InitStartupJobs()
    ProvisionSavedBossSocieties()
    
    dbInitialized = true
    print('[hPoslovi] Database initialization complete!')
end)

-- ========================================
-- OUTFIT SYSTEM
-- ========================================

-- Get boss grade for a job
lib.callback.register('hPoslovi:server:getBossGrade', function(source, jobName)
    while not dbInitialized do Wait(50) end
    local bossMenu = MySQL.single.await('SELECT extra_data FROM hposlovi_positions WHERE job_name = ? AND position_type = "bossmenu" LIMIT 1', {jobName})
    if bossMenu and bossMenu.extra_data then
        local extra = json.decode(bossMenu.extra_data)
        return extra.boss_grade or 0
    end
    return nil
end)

-- Only show native ESX account actions for existing shared accounts.
lib.callback.register('hPoslovi:server:getBossOptions', function(source, jobName)
    if Framework.Type ~= 'esx' or GetResourceState('esx_society') ~= 'started' then return nil end
    local player = Framework.GetPlayer(source)
    if not player or not Framework.GetGroupGrade(player, jobName) then return nil end

    local society = Framework.GetSociety(jobName)

    local hasAccount = false
    if society and society.account and GetResourceState('esx_addonaccount') == 'started' then
        TriggerEvent('esx_addonaccount:getSharedAccount', society.account, function(account)
            hasAccount = account ~= nil and account ~= false
        end)
    end
    return { wash = false, checkBal = hasAccount, withdraw = hasAccount, deposit = hasAccount }
end)

-- Get garage_retrieve position for a job
lib.callback.register('hPoslovi:server:getGarageRetrievePos', function(source, jobName)
    while not dbInitialized do Wait(50) end
    local pos = MySQL.single.await(
        'SELECT x, y, z FROM hposlovi_positions WHERE job_name = ? AND position_type = "garage_retrieve" LIMIT 1',
        { jobName }
    )
    if pos and pos.x and pos.y then
        return pos
    end
    return nil
end)

-- Get helipad_retrieve position for a job
lib.callback.register('hPoslovi:server:getHelipadRetrievePos', function(source, jobName)
    while not dbInitialized do Wait(50) end
    local pos = MySQL.single.await(
        'SELECT x, y, z FROM hposlovi_positions WHERE job_name = ? AND position_type = "helipad_retrieve" LIMIT 1',
        { jobName }
    )
    if pos and pos.x and pos.y then
        return pos
    end
    return nil
end)

-- Save outfit for job
RegisterNetEvent('hPoslovi:server:saveJobOutfit', function(jobName, outfitName, outfitData)
    while not dbInitialized do Wait(50) end
    local source = source
    local xPlayer = Framework.GetPlayer(source)
    if not xPlayer then return end
    
    local pJobGrade = Framework.GetGroupGrade(xPlayer, jobName)
    if not pJobGrade then
        Framework.Notify(source, locale('not_part_of_job'))
        return
    end
    
    -- Get boss grade from positions
    local bossMenu = MySQL.single.await('SELECT extra_data FROM hposlovi_positions WHERE job_name = ? AND position_type = "bossmenu" LIMIT 1', {jobName})
    local bossGrade = bossMenu and json.decode(bossMenu.extra_data).boss_grade or 0
    
    -- Check if player has sufficient grade (>= boss grade)
    if pJobGrade < bossGrade then
        Framework.Notify(source, locale('need_grade_save_outfit', bossGrade))
        return
    end
    
    -- Save to database
    local encoded = json.encode(outfitData)
    MySQL.query.await('INSERT INTO hposlovi_outfits (job_name, outfit_name, outfit_data) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE outfit_data = ?', {
        jobName, outfitName, encoded, encoded
    })
    
    -- Update memory
    if not jobOutfits[jobName] then
        jobOutfits[jobName] = {}
    end
    jobOutfits[jobName][outfitName] = outfitData
    
    Framework.Notify(source, locale('outfit_saved_success', outfitName))
    DebugLog('Outfit saved: ' .. outfitName .. ' for ' .. jobName)
end)

-- Get available outfits for job
lib.callback.register('hPoslovi:server:getJobOutfits', function(source, jobName)
    while not dbInitialized do Wait(50) end
    local xPlayer = Framework.GetPlayer(source)
    if not xPlayer then return {} end
    
    if not Framework.GetGroupGrade(xPlayer, jobName) then
        return {}
    end
    
    return jobOutfits[jobName] or {}
end)

-- Delete outfit for job
RegisterNetEvent('hPoslovi:server:deleteJobOutfit', function(jobName, outfitName)
    while not dbInitialized do Wait(50) end
    local source = source
    local xPlayer = Framework.GetPlayer(source)
    if not xPlayer then return end
    
    local pJobGrade = Framework.GetGroupGrade(xPlayer, jobName)
    if not pJobGrade then
        Framework.Notify(source, locale('not_part_of_job'))
        return
    end
    
    -- Get boss grade
    local bossMenu = MySQL.single.await('SELECT extra_data FROM hposlovi_positions WHERE job_name = ? AND position_type = "bossmenu" LIMIT 1', {jobName})
    local bossGrade = bossMenu and json.decode(bossMenu.extra_data).boss_grade or 0
    
    -- Check if player has sufficient grade (>= boss grade)
    if pJobGrade < bossGrade then
        Framework.Notify(source, locale('need_grade_delete_outfit', bossGrade))
        return
    end
    
    -- Delete from database
    MySQL.query.await('DELETE FROM hposlovi_outfits WHERE job_name = ? AND outfit_name = ?', {jobName, outfitName})
    
    -- Update memory
    if jobOutfits[jobName] and jobOutfits[jobName][outfitName] then
        jobOutfits[jobName][outfitName] = nil
        Framework.Notify(source, locale('outfit_deleted_success', outfitName))
        DebugLog('Outfit deleted: ' .. outfitName .. ' from ' .. jobName)
    end
end)

-- ========================================
-- JOB CREATION & MODIFICATION
-- ========================================

local function VehicleQuery(jobName, vehicle, vehicleType)
    return {
        query = [[
            INSERT INTO hposlovi_vehicles
                (job_name, label, model, color_r, color_g, color_b, plate, fullkit, min_grade, vehicle_type)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ]],
        values = { jobName, vehicle.label, vehicle.model, vehicle.color_r or 255, vehicle.color_g or 255,
            vehicle.color_b or 255, vehicle.plate or '', (vehicle.fullkit == true or tonumber(vehicle.fullkit) == 1) and 1 or 0,
            vehicle.min_grade or 0, vehicleType }
    }
end

local function SaveJob(source, job, editing)
    if not Framework.CheckPerms(source) then return { ok = false } end
    while not dbInitialized do Wait(50) end

    if type(job) ~= 'table' or type(job.job) ~= 'string' or type(job.label) ~= 'string'
        or job.job == '' or #job.job > 50 or job.label == '' or #job.label > 100 then
        return { ok = false }
    end

    local name = job.job
    local exists = MySQL.scalar.await('SELECT 1 FROM hposlovi_jobs WHERE job_name = ?', { name })
    if editing and not exists then
        return { ok = false, message = locale('job_data_not_found') }
    elseif not editing and exists then
        return { ok = false, message = locale('ui_job_exists') }
    end

    local queries = {}
    local function add(query, values)
        queries[#queries + 1] = { query = query, values = values }
    end
    local function position(kind, coords, heading, extra)
        if type(coords) ~= 'table' or not coords.x or not coords.y or not coords.z then return end
        add([[
            INSERT INTO hposlovi_positions (job_name, position_type, x, y, z, heading, extra_data)
            VALUES (?, ?, ?, ?, ?, ?, NULLIF(?, ''))
        ]], { name, kind, coords.x, coords.y, coords.z, tonumber(heading or coords.heading) or 0.0, extra or '' })
    end

    if editing then
        add('UPDATE hposlovi_jobs SET job_label = ? WHERE job_name = ?', { job.label, name })
    else
        add('INSERT INTO hposlovi_jobs (job_name, job_label) VALUES (?, ?)', { name, job.label })
    end
    local boss = job.bossmenu or {}
    local bossGrade = tonumber(boss.gradoboss) or defaultBossGrade
    local grades = type(job.gradi) == 'table' and #job.gradi > 0 and job.gradi or Config.IfNotGrades
    local garage, helipad = job.garage or {}, job.helipad or {}

    Framework.AddJobQueries(queries, name, job.label, grades)
    add('DELETE FROM hposlovi_positions WHERE job_name = ?', { name })
    position('bossmenu', boss.pos, nil, json.encode({ boss_grade = bossGrade }))
    position('wardrobe', job.camerino)
    position('garage_retrieve', garage.pos1)
    position('garage_spawn', garage.pos2, garage.heading)
    position('helipad_retrieve', helipad.pos1)
    position('helipad_spawn', helipad.pos2, helipad.heading)

    add('DELETE FROM hposlovi_inventories WHERE job_name = ?', { name })
    for _, stash in ipairs(job.inv or {}) do
        local label = stash.label or stash.nomedeposito
        local pos = type(stash.pos) == 'table' and stash.pos or {}
        if label and stash.slots and stash.peso then
            add([[
                INSERT INTO hposlovi_inventories
                    (job_name, inventory_id, label, slots, max_weight, min_grade, x, y, z, heading)
                VALUES (?, COALESCE(NULLIF(?, ''), UUID()), ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''))
            ]], { name, tostring(stash.id or ''), label, tonumber(stash.slots), tonumber(stash.peso), tonumber(stash.grado) or 0,
                tostring(pos.x or ''), tostring(pos.y or ''), tostring(pos.z or ''), tostring(tonumber(pos.heading) or '') })
        end
    end

    if not editing then
        for _, vehicle in ipairs(garage.veicoli or {}) do
            queries[#queries + 1] = VehicleQuery(name, vehicle, 'car')
        end
        for _, vehicle in ipairs(helipad.veicoli or {}) do
            queries[#queries + 1] = VehicleQuery(name, vehicle, 'heli')
        end
    end

    if not MySQL.transaction.await(queries) then return { ok = false } end

    Framework.ApplyJob(name, job.label, grades, bossGrade)
    if type(boss.pos) == 'table' and boss.pos.x then
        ProvisionBossSocieties({ { job_name = name, job_label = job.label } })
    end
    RegisterJobStashes(name)
    if not editing and Config.AutoSetJob then
        Framework.SetPlayerJob(source, name, 0)
    end
    Framework.Notify(source, editing and locale('job_updated_success') or locale('job_created_success'))
    TriggerClientEvent('hPoslovi:client:refreshJobs', -1)
    return { ok = true }
end

local function Mutation(label, handler)
    return function(source, ...)
        local ok, result = pcall(handler, source, ...)
        if ok then return result end
        print(('[cJobCreator] %s failed: %s'):format(label, result))
        return { ok = false }
    end
end

local saveJob = Mutation('Job save', SaveJob)
lib.callback.register('hPoslovi:server:saveJob', saveJob)
RegisterNetEvent('hPoslovi:server:createOrUpdateJob', function(job, editing)
    saveJob(source, job, editing)
end)

local deleteJob = Mutation('Job deletion', function(source, jobName)
    if not Framework.CheckPerms(source) then return { ok = false } end
    while not dbInitialized do Wait(50) end

    if type(jobName) ~= 'string' or not MySQL.scalar.await('SELECT 1 FROM hposlovi_jobs WHERE job_name = ?', { jobName }) then
        return { ok = false, message = locale('job_data_not_found') }
    end

    local queries = {}
    for _, name in ipairs({ 'positions', 'inventories', 'vehicles', 'outfits', 'jobs' }) do
        queries[#queries + 1] = { query = 'DELETE FROM hposlovi_' .. name .. ' WHERE job_name = ?', values = { jobName } }
    end
    Framework.AddDeleteJobQueries(queries, jobName)
    if not MySQL.transaction.await(queries) then return { ok = false } end

    Framework.RemoveJob(jobName)
    RegisterJobStashes(jobName)
    jobOutfits[jobName] = nil
    Framework.Notify(source, locale('job_deleted_success'))
    TriggerClientEvent('hPoslovi:client:refreshJobs', -1)
    return { ok = true }
end)
lib.callback.register('hPoslovi:server:deleteJob', deleteJob)
RegisterNetEvent('hPoslovi:server:deleteJob', function(jobName)
    deleteJob(source, jobName)
end)

-- ========================================
-- GET JOB DATA
-- ========================================

lib.callback.register('hPoslovi:server:getAllJobs', function(source)
    while not dbInitialized do Wait(50) end
    local jobs = MySQL.query.await('SELECT * FROM hposlovi_jobs', {})
    local jobsData = {}
    
    if jobs then
        for _, job in ipairs(jobs) do
            local jobData = {
                job = job.job_name,
                label = job.job_label,
                bossmenu = { pos = false, gradoboss = defaultBossGrade },
                garage   = { pos1 = false, pos2 = false, heading = 0.0 },
                helipad  = { pos1 = false, pos2 = false, heading = 0.0 },
                inv = {},
                gradi = {}
            }
            
            local legacyStashes = {}
            local positions = MySQL.query.await('SELECT * FROM hposlovi_positions WHERE job_name = ?', {job.job_name})
            for _, pos in ipairs(positions) do
                local coords = { x = pos.x, y = pos.y, z = pos.z, heading = pos.heading }
                if pos.position_type == 'bossmenu' then
                    jobData.bossmenu.pos = coords
                    if pos.extra_data then
                        local extra = json.decode(pos.extra_data)
                        jobData.bossmenu.gradoboss = extra.boss_grade or 4
                    end
                elseif pos.position_type == 'wardrobe' then
                    jobData.camerino = coords
                elseif pos.position_type == 'garage_retrieve' then
                    jobData.garage.pos1 = coords
                elseif pos.position_type == 'garage_spawn' then
                    jobData.garage.pos2 = coords
                    jobData.garage.heading = pos.heading or 0.0
                elseif pos.position_type == 'helipad_retrieve' then
                    jobData.helipad.pos1 = coords
                elseif pos.position_type == 'helipad_spawn' then
                    jobData.helipad.pos2 = coords
                    jobData.helipad.heading = pos.heading or 0.0
                elseif pos.position_type == 'inventory' and pos.position_id then
                    legacyStashes[pos.position_id] = coords
                end
            end

            local inventories = MySQL.query.await('SELECT * FROM hposlovi_inventories WHERE job_name = ? ORDER BY id', {job.job_name})
            for _, inv in ipairs(inventories) do
                local coords = legacyStashes[inv.inventory_id]
                if inv.x and inv.y and inv.z then
                    coords = { x = inv.x, y = inv.y, z = inv.z, heading = inv.heading }
                end
                jobData.inv[#jobData.inv + 1] = {
                    id = inv.inventory_id,
                    label = inv.label,
                    nomedeposito = inv.label,
                    slots = inv.slots,
                    peso = inv.max_weight,
                    grado = inv.min_grade,
                    pos = coords
                }
            end

            -- Get grades configurations dynamically based on framework type
            if Framework.Type == 'esx' then
                local grades = MySQL.query.await('SELECT * FROM job_grades WHERE job_name = ? ORDER BY grade ASC', {job.job_name})
                if grades then
                    for _, grade in ipairs(grades) do
                        table.insert(jobData.gradi, {
                            grade = grade.grade,
                            name = grade.name,
                            label = grade.label,
                            salary = grade.salary
                        })
                    end
                end
            else -- QB/QBox grades read from JSON column
                if job.job_grades and job.job_grades ~= "" then
                    local grades = json.decode(job.job_grades)
                    if grades then
                        for _, grade in ipairs(grades) do
                            table.insert(jobData.gradi, {
                                grade = grade.grade,
                                name = grade.name,
                                label = grade.label,
                                salary = grade.salary
                            })
                        end
                    end
                end
            end
            
            -- Fallback if grades list is empty
            if #jobData.gradi == 0 then
                jobData.gradi = Config.IfNotGrades
            end

            table.insert(jobsData, jobData)
        end
    end
    
    return jobsData
end)

-- ========================================
-- VEHICLE SYSTEM
-- ========================================

lib.callback.register('hPoslovi:server:getJobVehicles', function(source, jobName, vehicleType)
    while not dbInitialized do Wait(50) end
    vehicleType = vehicleType or 'car'
    local vehicles = MySQL.query.await('SELECT * FROM hposlovi_vehicles WHERE job_name = ? AND vehicle_type = ?', {jobName, vehicleType})
    return vehicles or {}
end)

local addVehicle = Mutation('Vehicle addition', function(source, jobName, vehicle)
    if not Framework.CheckPerms(source) or type(vehicle) ~= 'table' or type(jobName) ~= 'string' then
        return { ok = false }
    end
    while not dbInitialized do Wait(50) end

    local vehicleType = vehicle.vehicle_type == 'heli' and 'heli' or 'car'
    local insert = VehicleQuery(jobName, vehicle, vehicleType)
    local result = MySQL.insert.await(insert.query, insert.values)
    if not result then return { ok = false } end

    Framework.Notify(source, locale('vehaddedsuccessfully'))
    TriggerClientEvent('hPoslovi:client:refreshVehicles', -1, jobName)
    return { ok = true }
end)
lib.callback.register('hPoslovi:server:addVehicle', addVehicle)
RegisterNetEvent('hPoslovi:server:addVehicle', function(jobName, vehicle)
    addVehicle(source, jobName, vehicle)
end)

local deleteVehicle = Mutation('Vehicle deletion', function(source, vehicleId, jobName)
    if not Framework.CheckPerms(source) or not tonumber(vehicleId) or type(jobName) ~= 'string' then
        return { ok = false }
    end
    while not dbInitialized do Wait(50) end

    local affected = MySQL.update.await('DELETE FROM hposlovi_vehicles WHERE id = ? AND job_name = ?', { vehicleId, jobName })
    if not affected or affected == 0 then return { ok = false } end

    Framework.Notify(source, locale('veh_deleted_success'))
    TriggerClientEvent('hPoslovi:client:refreshVehicles', -1, jobName)
    return { ok = true }
end)
lib.callback.register('hPoslovi:server:deleteVehicle', deleteVehicle)
RegisterNetEvent('hPoslovi:server:deleteVehicle', function(vehicleId, jobName)
    deleteVehicle(source, vehicleId, jobName)
end)

-- ========================================
-- COMMANDS
-- ========================================

RegisterCommand(Config.EditCommand, function(source)
    if Framework.CheckPerms(source) then
        TriggerClientEvent("hPoslovi:client:openEditMenu", source)
    end
end)

RegisterCommand(Config.CreateCommand, function(source)
    if Framework.CheckPerms(source) then
        TriggerClientEvent("hPoslovi:client:openCreateMenu", source)
    end
end)
