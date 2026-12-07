fx_version 'cerulean'
game 'gta5'
author 'BP Development'
version '0.16.1'
bp_script 'bp_lib'

lua54 'yes'
use_experimental_fxv2_oal 'yes'

name 'bp_lib'
url 'https://tebex.bhavikp.in/'
repository 'https://github.com/xDope7137/bp_lib'

client_scripts { 
  -- '@ox_core/imports/client.lua', --Remove the two -- if you're using ox_core in your server
  'utils/**/*.lua', 
  'client/groups/**', 
  "client/inventory/carryItems.lua", 
  'client/entitySync/**',
  'client/helpers.lua',
  'client/main.lua',
  'client/prompt/anchor.lua',
  'client/prompt/draw.lua',
  'client/prompt/main.lua',
  'client/anim/main.lua',
  'client/progress/main.lua',
  'client/minigame/main.lua',
  "client/menu/skillMenu.lua",
}

shared_scripts { 
  -- '@PolyZone/client.lua', --Remove the two -- if you're using polyzone in your server
  -- '@PolyZone/BoxZone.lua', --Remove the two -- if you're using polyzone in your server
  -- '@PolyZone/EntityZone.lua', --Remove the two -- if you're using polyzone in your server
  -- '@PolyZone/CircleZone.lua', --Remove the two -- if you're using polyzone in your server
  -- '@PolyZone/ComboZone.lua', --Remove the two -- if you're using polyzone in your server

  '@ox_lib/init.lua', --Remove the two -- if you're using ox_lib in your server
  '@qbx_core/modules/lib.lua', --Remove the two -- if you're using qbx_core in your server

  'shared/config.lua',
  'shared/itemLabels.lua',
  'shared/helpers.lua',
}

server_scripts { 
  'bp_versioncheck.lua',
  -- '@ox_core/imports/server.lua', --Remove the two -- if you're using ox_core in your server
  'shared/discordLogs.lua',
  'utils/**/*.lua',
  'server/groups/**',
  'server/entitySync/class.lua',
  'server/vehicleIndex/main.lua',
  'server/helpers.lua',
  'server/extras.lua',
  'server/jobextras.lua',
  'server/society.lua',
  'server/bill.lua',
  'server/stashes.lua',
  'server/main.lua',
  'server/announce.lua',
}

files { 'locales/*.json', 'client/**/*.lua' }

escrow_ignore {
  '**'
}
