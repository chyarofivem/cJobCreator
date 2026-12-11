fx_version 'cerulean'
game 'gta5'
description 'Job & Faction Manager'
author 'chyaro group'
version '3.1.0'

client_scripts {
    'client/framework.lua',
    'client/target.lua',
    'client/boss.lua',
    'client/main.lua'
}

shared_scripts {
    'config/config.lua',
    '@ox_lib/init.lua'
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/framework.lua',
    'server/main.lua',
    'server/boss.lua'
}

dependencies { 'ox_lib', 'oxmysql', 'ox_inventory', 'ox_target' }

ui_page 'html/index.html'

files {
    'locales/*.json',
    'html/index.html',
    'html/css/style.css',
    'html/js/script.js',
    'html/vendor/*.js',
    'html/vendor/*.txt',
    'html/fonts/*.woff2',
    'html/fonts/*.txt'
}
