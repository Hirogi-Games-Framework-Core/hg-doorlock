fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'hg-doorlock'
author 'Hirogi Games'
description 'Persistent, job-restricted door locks'
version '0.1.0'

dependencies {
    'hg-lib',
    'hgpostgresql',
}

shared_scripts {
    '@hg-lib/init.lua',
    'config.lua',
}

server_scripts {
    '@hgpostgresql/lib/PostgreSQL.lua',
    'server/main.lua',
}

client_script 'client/main.lua'
