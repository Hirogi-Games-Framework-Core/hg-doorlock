-- hg-doorlock server: owns door state, persists it via hgpostgresql, and
-- authorizes toggles. Doors live in the "doors" table and are cached in
-- memory; clients receive the full list on request and deltas on change.

local Doors = {} -- [id] = { id, name, model, coords = {x,y,z}, locked, jobs = {...} }
local loaded = false

local function notify(playerId, message)
    TriggerClientEvent('hg-doorlock:client:notify', playerId, message)
end

local function rowToDoor(row)
    return {
        id = row.id,
        name = row.name,
        -- pg returns BIGINT as a string; the model hash must be numeric.
        model = tonumber(row.model),
        coords = row.coords,
        locked = row.locked,
        jobs = row.jobs or {},
    }
end

CreateThread(function()
    while GetResourceState('hgpostgresql') ~= 'started' do
        Wait(100)
    end

    PostgreSQL.update.await([[
        CREATE TABLE IF NOT EXISTS doors (
            id SERIAL PRIMARY KEY,
            name VARCHAR(64) UNIQUE NOT NULL,
            model BIGINT NOT NULL,
            coords JSONB NOT NULL,
            locked BOOLEAN NOT NULL DEFAULT true,
            jobs JSONB NOT NULL DEFAULT '[]'
        )
    ]], {})

    local rows = PostgreSQL.query.await('SELECT * FROM doors', {}) or {}
    for _, row in ipairs(rows) do
        local door = rowToDoor(row)
        Doors[door.id] = door
    end

    loaded = true
    print(('^2[hg-doorlock]^7 loaded %d door(s)'):format(#rows))
end)

lib.callback.register('hg-doorlock:getDoors', function()
    while not loaded do
        Wait(100)
    end
    return Doors
end)

-- Job checks prefer hg-framework-core (job is a table there), falling back to
-- hg-core (job is a string). With neither running, only unrestricted doors
-- can be toggled.
local function getPlayerJob(playerId)
    if GetResourceState('hg-framework-core') == 'started' then
        local data = exports['hg-framework-core']:GetPlayerData(playerId)
        local job = data and data.job
        if type(job) == 'table' then
            return job.name
        end
        return job
    end
    if GetResourceState('hg-core') == 'started' then
        local data = exports['hg-core']:GetPlayerData(playerId)
        return data and data.job or nil
    end
    return nil
end

local function isAuthorized(playerId, door)
    if #door.jobs == 0 then
        return true
    end
    local job = getPlayerJob(playerId)
    return job ~= nil and lib.table.contains(door.jobs, job)
end

RegisterNetEvent('hg-doorlock:server:toggle', function(id)
    local src = source
    local door = Doors[id]
    if not door then
        return
    end

    -- Server-side distance sanity check so clients can't toggle remotely.
    local pedCoords = GetEntityCoords(GetPlayerPed(src))
    local doorCoords = vector3(door.coords.x, door.coords.y, door.coords.z)
    if #(pedCoords - doorCoords) > Config.interactDistance + 2.0 then
        return
    end

    if not isAuthorized(src, door) then
        notify(src, 'You do not have access to this door')
        return
    end

    door.locked = not door.locked
    PostgreSQL.update('UPDATE doors SET locked = $2 WHERE id = $1', { id, door.locked })
    TriggerClientEvent('hg-doorlock:client:setState', -1, id, door.locked)
end)

-- /adddoor <name> [job1,job2,...]  (requires ace permission command.adddoor)
-- Registers the door object the player is looking at.
RegisterCommand('adddoor', function(source, args)
    if source == 0 then
        print('[hg-doorlock] adddoor must be run in-game')
        return
    end

    local name = args[1]
    if not name then
        notify(source, 'Usage: /adddoor <name> [job1,job2,...]')
        return
    end

    local jobs = {}
    if args[2] then
        for job in string.gmatch(args[2], '([^,]+)') do
            jobs[#jobs + 1] = job
        end
    end

    local model, coords = lib.callback.await('hg-doorlock:getTargetDoor', source)
    if not model then
        notify(source, 'No door found - look directly at the door and try again')
        return
    end

    local id = PostgreSQL.insert.await(
        'INSERT INTO doors (name, model, coords, locked, jobs) VALUES ($1, $2, $3, true, $4) RETURNING id',
        { name, model, json.encode(coords), json.encode(jobs) }
    )
    if not id then
        notify(source, ('Failed to add door "%s" (name already in use?)'):format(name))
        return
    end

    local door = { id = id, name = name, model = model, coords = coords, locked = true, jobs = jobs }
    Doors[id] = door
    TriggerClientEvent('hg-doorlock:client:addDoor', -1, door)
    notify(source, ('Door "%s" added and locked'):format(name))
end, true)

-- /removedoor <name>  (requires ace permission command.removedoor)
RegisterCommand('removedoor', function(source, args)
    local name = args[1]
    if not name then
        if source > 0 then notify(source, 'Usage: /removedoor <name>') end
        return
    end

    local target
    for _, door in pairs(Doors) do
        if door.name == name then
            target = door
            break
        end
    end
    if not target then
        if source > 0 then notify(source, ('No door named "%s"'):format(name)) end
        return
    end

    PostgreSQL.update('DELETE FROM doors WHERE id = $1', { target.id })
    Doors[target.id] = nil
    TriggerClientEvent('hg-doorlock:client:removeDoor', -1, target.id)
    if source > 0 then notify(source, ('Door "%s" removed'):format(name)) end
end, true)
