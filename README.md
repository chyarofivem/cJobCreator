# cJobCreator 3.1.0 - Job & Faction Manager

`cJobCreator` is a premium, state-of-the-art job and faction creation system for FiveM (ESX). It replaces standard console/chat menus and basic UI elements with a calm, dark NUI job editor for admins and ox_lib menus for everything players use.

---

## 🎯 Key Features

### 1. Flat, dark NUI
- **Sidebar layout**: Sections (General, Storage, Garage, Helipad, Ranks) in a sidebar with live counts; below 1024px it becomes a drawer. Saving is always one click away in the page header.
- **Visual design**: Near-black surfaces, one accent colour, Space Grotesk for text and JetBrains Mono for IDs, models, plates and coordinates.
- **Configurable accent**: Set `Config.AccentColor` to a preset (`blue`, `indigo`, `violet`, `purple`, `fuchsia`, `pink`, `rose`, `red`, `orange`, `amber`, `yellow`, `lime`, `green`, `emerald`, `teal`, `cyan`, `sky`) or a hex colour. Custom colours are darkened until white text on them is readable.
- **Inline feedback**: Field-level validation, undo for removals before saving, and confirmations only for actions that change the database right away.
- **ox_lib menus**: The wardrobe, garage, helipad, the `/editjob` job picker and the `/makejob` prompt use ox_lib context menus and input dialogs; only the full job editor is NUI.

### 2. Drag & Drop Grade Reordering
- **Discord-like Priority Sorting**: Allows administrators to drag and drop grades to rearrange their hierarchical order.
- **Auto-Recalculation**: Grade indices (0 to N) are dynamically calculated and updated client-to-server instantly upon saving.
- **CEF-Safe Interaction**: Built using custom mouse-coordinate tracking algorithms to bypass FiveM CEF sandbox restrictions on native HTML5 drag-and-drop API.

### 3. Click-to-Edit Grade Customization
- **Quick Modals**: Click on any grade within the editor list to open a custom overlay modal.
- **Full Customizability**: Modify the grade name (system ID), label (display name), and salary directly through the UI.

### 4. Dynamic Multi-Language Translation
- **On-Demand Loading**: Client fetches translation strings from `/locales/*.json` dynamically using native `LoadResourceFile()` and sends them to the UI.
- **Automatic DOM Compile**: A lightweight jQuery loop parses elements marked with `data-translate` attributes, ensuring 100% translation coverage of NUI screens without client-side lag.

### 5. Alt interactions with ox_target
- **Storage** uses the safe (`prop_ld_int_safe_01` on stock GTA V).
- **Wardrobe** uses the locker (`p_cs_locker_01_s`).
- **Garage and helipad pickup** use the parking meter (`prop_parkingpay`). Return zones appear around the configured spawn point for drivers.
- **Boss menu** uses the laptop (`as_prop_as_laptop_01a`). On ESX, the built-in menu uses the numeric rank threshold from the job editor. It lists online and offline employees, changes ranks, dismisses employees, and hires nearby players. If `esx_addonaccount` is installed, it also shows the shared balance and supports cash deposits and withdrawals.
- Set positions in the job editor. The resource creates the props near players and updates them when jobs change.
- **Illenium Appearance Wardrobe**: Open wardrobes, preview, save, or delete uniforms directly from a shared faction vault (grade-restricted for administrative options).
- **Database-Stored Faction Garages**: Register vehicles with custom model spawn codes, labels, plate prefixes, colors (RGB), and full engine/suspension modification packages.

---

## 🔧 Installation & Database Setup

1. Place `cJobCreator` in your server's resources directory.
2. Configure oxmysql with your existing MySQL or MariaDB database. Its account must be able to create and alter tables. On startup, `cJobCreator` creates and upgrades its five `hposlovi_*` tables automatically.
3. Start your framework, the dependencies below, and any framework-specific boss menu before `cJobCreator`. Add `ensure cJobCreator` to `server.cfg`.

The editor ships with its fonts and JavaScript. Change its accent in `config/config.lua`.

---

## 📦 Dependencies

- **Framework**: `es_extended` (ESX)
- **Database**: `oxmysql`
- **Inventory**: `ox_inventory`
- **World interactions**: `ox_target`
- **Appearance**: `illenium-appearance`
- **Shared job funds on ESX**: `esx_addonaccount` (optional)
- **Utilities**: `ox_lib`

---

## 📋 Configuration (`config/config.lua`)

```lua
Config = {}

-- ===========================================
-- DEBUG & LOCALE SETTINGS
-- ===========================================
Config.Debug = false -- Enable detailed console logs
Config.Locale = 'en' -- Options: 'en', 'hr'

-- ===========================================
-- OX_TARGET SETTINGS
-- ===========================================
Config.InteractDistance = 3

-- Default fallback grades if none are defined during job creation
Config.IfNotGrades = {
    { grade = 0, name = 'recruit', label = 'Recruit', salary = '0' },
    { grade = 1, name = 'employee', label = 'Employee', salary = '0' },
    { grade = 2, name = 'manager', label = 'Manager', salary = '0' },
    { grade = 3, name = 'boss', label = 'Boss', salary = '0' },
}

-- Commands
Config.CreateCommand = 'makejob'
Config.EditCommand = 'editjob'
Config.AutoSetJob = true -- Auto-set job of the creator to the new faction

-- Permitted admins (checks player group against this list)
Config.AdminGroups = {
    'superadmin',
    'developer'
}
```

---

## 📝 Administrative Commands

* **`/makejob`**: Asks for a display name and job ID (ox_lib dialog), then opens the NUI editor to register the new job.
* **`/editjob`**: Lists registered jobs in an ox_lib menu; picking one opens the NUI editor to modify or permanently delete it.

---

## 🎨 Translation / Localization System

Locales are loaded directly from the `locales/` directory:
- `en.json` (English)
- `hr.json` (Croatian)

### Adding a New Language
1. Create a new `.json` file in `/locales/` (e.g. `de.json`).
2. Translate all key-value mappings matching the structure in `en.json`.
3. Set `Config.Locale = 'de'` in `config/config.lua`.

---

## 🛠️ Developer Technical Notes

- **ESX boss menu**: mJobs provides the menu and checks the player’s primary job and stored boss rank on the server. It reuses existing shared funds named `society_<job>` through `esx_addonaccount` when available.
- **Illenium wardrobe handler**: Dynamic grade evaluation reads positions from the database first, confirms permissions, and opens wardrobes using `illenium-appearance` API hooks.
- **Refresh Flow**: Creating or modifying a job auto-executes `ESX.RefreshJobs()` and triggers `hPoslovi:client:refreshJobs` globally to synchronize ox_target interactions on all clients.
