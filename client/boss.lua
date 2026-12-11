if Framework.Type ~= 'esx' then return end

local overviewId = 'cJobCreator_boss'
local employeesId = 'cJobCreator_boss_employees'
local employeeId = 'cJobCreator_boss_employee'
local hiringId = 'cJobCreator_boss_hiring'
JobBossMenu = {}

local showEmployees

local function commit(endpoint, message, ...)
    local result = lib.callback.await('hPoslovi:boss:' .. endpoint, false, ...)
    local success = result and result.ok
    Framework.Notify(success and message or result and result.message or locale('boss_action_failed'))
    return success
end

local function selectRank(title, grades, current)
    if not grades or #grades == 0 then
        Framework.Notify(locale('boss_no_assignable_rank'))
        return
    end

    local options = {}
    for _, grade in ipairs(grades) do
        options[#options + 1] = {
            label = ('%s · %s'):format(grade.value, grade.label),
            value = tostring(grade.value)
        }
    end
    local result = lib.inputDialog(title, {
        { type = 'select', label = locale('boss_rank'), options = options, required = true, default = tostring(current) }
    })
    return result and tonumber(result[1])
end

local function showEmployee(job, member, grades, page)
    lib.registerContext({
        id = employeeId,
        title = member.name,
        menu = employeesId,
        options = {
            {
                title = locale('boss_change_rank'),
                icon = 'user-gear',
                onSelect = function()
                    local grade = selectRank(locale('boss_change_rank'), grades, member.grade)
                    if grade == nil then return end
                    if commit('updateEmployee', locale('boss_rank_updated'), job, member.identifier, grade, false) then
                        showEmployees(job, page)
                    end
                end
            },
            {
                title = locale('boss_dismiss'),
                icon = 'user-minus',
                onSelect = function()
                    local answer = lib.alertDialog({
                        header = locale('boss_dismiss_title', member.name),
                        content = locale('boss_dismiss_description'),
                        size = 'xs',
                        cancel = true,
                        labels = { confirm = locale('boss_dismiss'), cancel = locale('ui_cancel') }
                    })
                    if answer ~= 'confirm' then return end
                    if commit('updateEmployee', locale('boss_dismissed'), job, member.identifier, 0, true) then
                        showEmployees(job, page)
                    end
                end
            }
        }
    })
    lib.showContext(employeeId)
end

showEmployees = function(job, page)
    local result = lib.callback.await('hPoslovi:boss:employees', false, job, page)
    if not result then
        Framework.Notify(locale('noperms'))
        return
    end

    local options = {}
    for _, member in ipairs(result.members) do
        options[#options + 1] = {
            title = member.name,
            description = ('%s · %s'):format(member.rank, locale(member.online and 'boss_online' or 'boss_offline')),
            icon = 'user',
            disabled = not member.manageable,
            onSelect = function() showEmployee(job, member, result.grades, result.page) end
        }
    end
    if #options == 0 then options[1] = { title = locale('boss_no_employees'), disabled = true } end
    if result.page > 1 then
        options[#options + 1] = {
            title = locale('boss_previous_page'), icon = 'chevron-left',
            onSelect = function() showEmployees(job, result.page - 1) end
        }
    end
    if result.page < result.pages then
        options[#options + 1] = {
            title = locale('boss_next_page'), icon = 'chevron-right',
            onSelect = function() showEmployees(job, result.page + 1) end
        }
    end
    lib.registerContext({ id = employeesId, title = locale('boss_employees'), menu = overviewId, options = options })
    lib.showContext(employeesId)
end

local function showHiring(job)
    local result = lib.callback.await('hPoslovi:boss:nearby', false, job)
    if not result then
        Framework.Notify(locale('noperms'))
        return
    end

    local options = {}
    for _, candidate in ipairs(result.candidates) do
        options[#options + 1] = {
            title = candidate.name,
            icon = 'user-plus',
            onSelect = function()
                local grade = selectRank(locale('boss_hire_title', candidate.name), result.grades, result.grades[1] and result.grades[1].value)
                if grade ~= nil and commit('hire', locale('boss_hired'), job, candidate.id, grade) then
                    showEmployees(job, 1)
                end
            end
        }
    end
    if #options == 0 then options[1] = { title = locale('boss_no_nearby'), disabled = true } end
    lib.registerContext({ id = hiringId, title = locale('boss_hire'), menu = overviewId, options = options })
    lib.showContext(hiringId)
end

local function transfer(job, direction, title)
    local result = lib.inputDialog(title, {
        { type = 'number', label = locale('boss_amount'), required = true, min = 1, precision = 0 }
    })
    if result and commit('transfer', locale('boss_transfer_complete'), job, direction, result[1]) then
        JobBossMenu.Open(job)
    end
end

function JobBossMenu.Open(job)
    local result = lib.callback.await('hPoslovi:boss:overview', false, job)
    if not result then
        Framework.Notify(locale('noperms'))
        return
    end

    local options = {
        { title = locale('boss_employees'), icon = 'users', onSelect = function() showEmployees(job, 1) end },
        { title = locale('boss_hire'), icon = 'user-plus', onSelect = function() showHiring(job) end }
    }
    if result.balance ~= nil then
        options[#options + 1] = { title = locale('boss_balance', ESX.Math.GroupDigits(result.balance)), icon = 'wallet', readOnly = true }
        options[#options + 1] = {
            title = locale('boss_deposit'), icon = 'arrow-down',
            onSelect = function() transfer(job, 'deposit', locale('boss_deposit')) end
        }
        options[#options + 1] = {
            title = locale('boss_withdraw'), icon = 'arrow-up',
            onSelect = function() transfer(job, 'withdraw', locale('boss_withdraw')) end
        }
    end

    lib.registerContext({
        id = overviewId,
        title = result.label,
        options = options
    })
    lib.showContext(overviewId)
end
