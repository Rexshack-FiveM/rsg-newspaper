fx_version 'cerulean'
game 'gta5'
name 'rsg-newspaper'
author 'RexShack'
version '1.0.0'
repository 'https://github.com/Rexshack-FiveM/rsg-newspaper'
description 'RSG newspaper round for FiveM for GTA V Enhanced: throw the Los Santos Meteor onto ten doorsteps from a motorbike, against the clock'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua', 'shared/locations.lua' }
client_scripts { 'client/main.lua' }
server_scripts { '@rsg-core/shared/economy.lua', '@rsg-core/shared/employment.lua', 'server/main.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core' }
