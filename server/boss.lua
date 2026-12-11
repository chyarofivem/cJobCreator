if Framework.Type ~= 'esx' then return end

local pageSize = 25
local hiringDistance = 5.0
local identityColumns

local function getJob(player)
    return player and (player.getJob and player.getJob() or player.job)
end

local function getIdentifier(player)
    return player.getIdentifier and player.getIdentifier() or player.identifier
end

local function getName(player)
    return (player.getName and player.getName()) or GetPlayerName(player.source) or locale('boss_employee_reference', getIdentifier(player):sub(-6))
end

local function getGrades(jobName)
    local jobs = type(ESX.GetJobs) == 'function' and ESX.GetJobs() or ESX.Jobs
    local job = jobs and jobs[jobName]
    return job and job.grades
end

local function getGrade(grades, grade)
    return grades and (grades[tostring(grade)] or grades[grade])
end

local function access(source, jobName)
    if type(jobName) ~= 'string' then return end
    local player = Framework.GetPlayer(source)
    local job = getJob(player)
    if not job or job.name ~= jobName then return end
    local identifier = getIdentifier(player)

    local minGrade = Framework.GetBossGrade(jobName)
    local current = Framework.GetPlayer(source)
    job = getJob(current)
    local grade = job and tonumber(job.grade)
    if not current or getIdentifier(current) ~= identifier or not minGrade or not job or job.name ~= jobName or not grade or grade < minGrade then return end

    return current, grade, getGrades(jobName)
end

local function onlinePlayers()
    local players = {}
    for _, source in ipairs(GetPlayers()) do
        local player = Framework.GetPlayer(source)
        if player then players[getIdentifier(player)] = player end
    end
    return players
end

local function getSharedAccount(jobName)
    if GetResourceState('esx_addonaccount') ~= 'started' then return end
    local account
    TriggerEvent('esx_addonaccount:getSharedAccount', 'society_' .. jobName, function(value)
        account = value
    end)
    return account
end

local function getNearbyDistance(source, target)
    local ped, candidate = GetPlayerPed(source), GetPlayerPed(target)
    if ped == 0 or candidate == 0 or GetPlayerRoutingBucket(source) ~= GetPlayerRoutingBucket(target) then return end
    local distance = #(GetEntityCoords(ped) - GetEntityCoords(candidate))
    if distance <= hiringDistance then return distance end
end

local function getEmployeeRows(jobName)
    if identityColumns == nil then
        local columns = MySQL.scalar.await([[
            SELECT COUNT(*) FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users'
                AND COLUMN_NAME IN ('firstname', 'lastname')
        ]])
        identityColumns = tonumber(columns) == 2
    end
    local fields = identityColumns and 'identifier, job_grade, firstname, lastname' or 'identifier, job_grade'
    return MySQL.query.await('SELECT ' .. fields .. ' FROM users WHERE job = ?', { jobName }) or {}
end

local function allowedGrades(grades, maxGrade)
    local options = {}
    for index, grade in pairs(grades or {}) do
        local number = tonumber(index)
        if number and number <= maxGrade then
            options[#options + 1] = { value = number, label = grade.label }
        end
    end
    table.sort(options, function(a, b) return a.value < b.value end)
    return options
end

lib.callback.register('hPoslovi:boss:overview', function(source, jobName)
    local player = access(source, jobName)
    if not player then return end
    local account = getSharedAccount(jobName)
    return { balance = account and tonumber(account.money), label = getJob(player).label or jobName }
end)

lib.callback.register('hPoslovi:boss:employees', function(source, jobName, page)
    local player = access(source, jobName)
    if not player then return end

    local rows = getEmployeeRows(jobName)
    local actor, actorGrade, grades = access(source, jobName)
    if not actor or getIdentifier(actor) ~= getIdentifier(player) then return end

    local members = {}
    local online = onlinePlayers()
    local actorIdentifier = getIdentifier(actor)
    local function add(identifier, grade, name, isOnline)
        local rank = getGrade(grades, grade)
        members[#members + 1] = {
            identifier = identifier,
            grade = grade,
            rank = rank and rank.label or tostring(grade),
            name = name,
            online = isOnline,
            manageable = identifier ~= actorIdentifier and grade < actorGrade
        }
    end

    for identifier, member in pairs(online) do
        local job = getJob(member)
        if job and job.name == jobName then
            add(identifier, tonumber(job.grade) or 0, getName(member), true)
        end
    end
    for _, member in ipairs(rows) do
        if not online[member.identifier] then
            local name = ((member.firstname or '') .. ' ' .. (member.lastname or '')):match('^%s*(.-)%s*$')
            if name == '' then name = locale('boss_employee_reference', member.identifier:sub(-6)) end
            add(member.identifier, tonumber(member.job_grade) or 0, name, false)
        end
    end

    table.sort(members, function(a, b)
        if a.grade ~= b.grade then return a.grade > b.grade end
        if a.name ~= b.name then return a.name < b.name end
        return a.identifier < b.identifier
    end)

    local pages = math.max(1, math.ceil(#members / pageSize))
    page = math.max(1, math.min(pages, tonumber(page) and math.floor(tonumber(page)) or 1))
    local first = (page - 1) * pageSize + 1
    local items = {}
    for i = first, math.min(#members, first + pageSize - 1) do items[#items + 1] = members[i] end
    return { members = items, grades = allowedGrades(grades, actorGrade), page = page, pages = pages }
end)

lib.callback.register('hPoslovi:boss:nearby', function(source, jobName)
    local actor, actorGrade, grades = access(source, jobName)
    if not actor then return end

    local candidates = {}
    for _, player in pairs(onlinePlayers()) do
        local id = tonumber(player.source)
        local job = getJob(player)
        if id and id ~= tonumber(source) and job and job.name ~= jobName then
            local distance = getNearbyDistance(source, id)
            if distance then
                candidates[#candidates + 1] = { id = id, name = getName(player), distance = distance }
            end
        end
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)
    return { candidates = candidates, grades = allowedGrades(grades, actorGrade) }
end)

lib.callback.register('hPoslovi:boss:hire', function(source, jobName, targetId, grade)
    local actor, actorGrade, grades = access(source, jobName)
    local target = tonumber(targetId) and Framework.GetPlayer(targetId)
    local job = getJob(target)
    grade = tonumber(grade)
    if not actor then return { message = locale('noperms') } end
    if not job or job.name == jobName or not getNearbyDistance(source, tonumber(targetId)) then
        return { message = locale('boss_hire_unavailable') }
    end
    if not grade or grade > actorGrade or not getGrade(grades, grade) then return { message = locale('noperms') } end

    target.setJob(jobName, grade)
    return { ok = getJob(target).name == jobName and tonumber(getJob(target).grade) == grade }
end)

lib.callback.register('hPoslovi:boss:updateEmployee', function(source, jobName, identifier, newGrade, dismiss)
    local actor = access(source, jobName)
    if not actor or type(identifier) ~= 'string' or #identifier > 60 or identifier == getIdentifier(actor) then
        return { message = locale('noperms') }
    end

    local row = MySQL.single.await('SELECT job, job_grade FROM users WHERE identifier = ?', { identifier })
    local current, actorGrade, grades = access(source, jobName)
    if not current or getIdentifier(current) ~= getIdentifier(actor) then return { message = locale('noperms') } end

    local target = ESX.GetPlayerFromIdentifier(identifier)
    local targetJob = getJob(target)
    local oldJob = targetJob and targetJob.name or row and row.job
    local oldGrade = tonumber(targetJob and targetJob.grade or row and row.job_grade)
    if oldJob ~= jobName or not oldGrade or oldGrade >= actorGrade then return { message = locale('noperms') } end

    local destination = dismiss == true and 'unemployed' or jobName
    local grade = dismiss == true and 0 or tonumber(newGrade)
    if not grade or grade > actorGrade
        or not getGrade(destination == jobName and grades or getGrades(destination), grade) then
        return { message = locale('noperms') }
    end

    if target then
        target.setJob(destination, grade, destination == jobName and targetJob.onDuty)
        local updated = getJob(target)
        return { ok = updated.name == destination and tonumber(updated.grade) == grade }
    end

    local changed = MySQL.update.await([[
        UPDATE users SET job = ?, job_grade = ? WHERE identifier = ? AND job = ? AND job_grade = ?
    ]], { destination, grade, identifier, jobName, oldGrade })
    if changed ~= 1 then return { ok = false } end

    -- If they connected during the write, synchronize the assignment they loaded.
    target = ESX.GetPlayerFromIdentifier(identifier)
    targetJob = getJob(target)
    if targetJob and targetJob.name == jobName and tonumber(targetJob.grade) == oldGrade then
        target.setJob(destination, grade, destination == jobName and targetJob.onDuty)
    end
    return { ok = true }
end)

lib.callback.register('hPoslovi:boss:transfer', function(source, jobName, direction, amount)
    local player = access(source, jobName)
    if not player then return { message = locale('noperms') } end

    amount = tonumber(amount)
    if not amount or amount ~= math.floor(amount) or amount < 1 or amount > 2147483647 then
        return { message = locale('boss_invalid_amount') }
    end

    local account = getSharedAccount(jobName)
    if not account then return { message = locale('boss_account_unavailable') } end
    local balance = tonumber(account.money) or 0
    local reason = ('mJobs: %s (%s)'):format(jobName, direction == 'deposit' and 'deposit' or 'withdrawal')
    if direction == 'deposit' then
        if player.getMoney() < amount then return { message = locale('boss_insufficient_cash') } end
        if balance + amount > 2147483647 then return { message = locale('boss_invalid_amount') } end
        player.removeMoney(amount, reason)
        if account.addMoney(amount) == false then
            player.addMoney(amount, reason)
            return { ok = false }
        end
    elseif direction == 'withdraw' then
        if balance < amount then return { message = locale('boss_insufficient_funds') } end
        if account.removeMoney(amount) == false then return { ok = false } end
        player.addMoney(amount, reason)
    else
        return { ok = false }
    end

    return { ok = true }
end)
