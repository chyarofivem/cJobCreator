Config = {}

-- ===========================================
-- DEBUG & LOCALE SETTINGS
-- ===========================================
Config.Debug = false -- Set to true to enable debug console logs
Config.Locale = 'en' -- Available: 'en', 'hr'

-- ===========================================
-- INTERFACE
-- ===========================================
-- Accent colour of the menus. Use a preset name: blue (default), indigo, violet, purple,
-- fuchsia, pink, rose, red, orange, amber, yellow, lime, green, emerald, teal, cyan, sky.
-- Or a custom hex colour such as '#0ea5e9'; a colour too light for white text is darkened
-- until the text is readable.
Config.AccentColor = 'blue'

-- ===========================================
-- OX_TARGET SETTINGS
-- ===========================================
Config.InteractDistance = 3

-- ===========================================
-- JOB SYSTEM SETTINGS
-- ===========================================

-- Default grades if not configured
Config.IfNotGrades = {
    { grade = 0, name = 'recruit', label = 'Recruit', salary = '0' },
    { grade = 1, name = 'employee', label = 'Employee', salary = '0' },
    { grade = 2, name = 'manager', label = 'Manager', salary = '0' },
    { grade = 3, name = 'boss', label = 'Boss', salary = '0' },
}

-- Commands
Config.CreateCommand = 'makejob'
Config.EditCommand = 'editjob'
Config.BaseCommand = 'baza'       -- Command to set a waypoint to the vehicle-get (garage_retrieve) marker for your current job

-- Auto-set job to creator when making a job
Config.AutoSetJob = true

-- Admin groups that can use job creation/editing
Config.AdminGroups = {
    'admin',
    'superadmin',
    'developer'
}

