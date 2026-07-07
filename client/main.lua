-- hg-doorlock client: registers doors with the game's door system, applies
-- lock state, and handles the nearby-door interaction prompt.

local DOOR_STATE_UNLOCKED = 0
local DOOR_STATE_LOCKED = 4

local doors = {} -- [id] = door (+ .vec vector3, .hash door-system hash)

local function applyState(door)
    DoorSystemSetDoorState(door.hash, door.locked and DOOR_STATE_LOCKED or DOOR_STATE_UNLOCKED, false, false)
end

local function registerDoor(door)
    door.vec = vector3(door.coords.x, door.coords.y, door.coords.z)
    door.hash = ('hg_doorlock_%d'):format(door.id)

    if not IsDoorRegisteredWithSystem(door.hash) then
        AddDoorToSystem(door.hash, door.model, door.vec.x, door.vec.y, door.vec.z, false, false, false)
    end
    applyState(door)

    doors[door.id] = door
end

CreateThread(function()
    local list = lib.callback.await('hg-doorlock:getDoors')
    for _, door in pairs(list) do
        registerDoor(door)
    end
end)

RegisterNetEvent('hg-doorlock:client:addDoor', function(door)
    registerDoor(door)
end)

RegisterNetEvent('hg-doorlock:client:removeDoor', function(id)
    local door = doors[id]
    if not door then
        return
    end
    DoorSystemSetDoorState(door.hash, DOOR_STATE_UNLOCKED, false, false)
    RemoveDoorFromSystem(door.hash)
    doors[id] = nil
end)

RegisterNetEvent('hg-doorlock:client:setState', function(id, locked)
    local door = doors[id]
    if not door then
        return
    end
    door.locked = locked
    applyState(door)
end)

RegisterNetEvent('hg-doorlock:client:notify', function(message)
    lib.notify(message)
end)

-- Returns the model and coords of the door object the player is looking at,
-- for the server's /adddoor command.
lib.callback.register('hg-doorlock:getTargetDoor', function()
    local ped = PlayerPedId()
    local start = GetEntityCoords(ped) + vector3(0.0, 0.0, 0.5)
    local forward = GetEntityForwardVector(ped)
    local target = start + forward * 8.0

    -- 16 = intersect with objects only
    local ray = StartShapeTestRay(start.x, start.y, start.z, target.x, target.y, target.z, 16, ped, 0)
    local _, hit, _, _, entity = GetShapeTestResult(ray)

    if hit ~= 1 or entity == 0 then
        return nil
    end

    local coords = GetEntityCoords(entity)
    return GetEntityModel(entity), { x = coords.x, y = coords.y, z = coords.z }
end)

-- Interaction: show a prompt near the closest door; toggle on keypress.
CreateThread(function()
    while true do
        local sleep = 500
        local pedCoords = GetEntityCoords(PlayerPedId())

        local closest, closestDist
        for _, door in pairs(doors) do
            local dist = #(pedCoords - door.vec)
            if dist <= Config.interactDistance and (not closestDist or dist < closestDist) then
                closest, closestDist = door, dist
            end
        end

        if closest then
            sleep = 0
            BeginTextCommandDisplayHelp('STRING')
            AddTextComponentSubstringPlayerName(
                ('Press ~INPUT_PICKUP~ to %s'):format(closest.locked and 'unlock' or 'lock')
            )
            EndTextCommandDisplayHelp(0, false, true, -1)

            if IsControlJustReleased(0, Config.toggleControl) then
                TriggerServerEvent('hg-doorlock:server:toggle', closest.id)
            end
        end

        Wait(sleep)
    end
end)
