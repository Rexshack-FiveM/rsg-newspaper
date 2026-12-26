-- The newspaper round: the office, the route and the papers. The client sees where a paper lands; the server decides if it counts.
local player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil
local state          -- the shift as the server sees it, or nil
local clockEnd = 0   -- game timer at which the time of the round is up
local run = 0        -- goes up whenever the stage or the round changes; old threads see it and stop
local blips, zones = {}, {}
local panelOn, sending = false, false
local held = false   -- the newspapers are in the rider's hand
local papers = {}    -- papers lying on doorsteps
local flying = {}    -- papers thrown as an object, when the game's own newspaper cannot be used

local WEAPON, UNARMED = GetHashKey(Config.Weapon), `WEAPON_UNARMED`
local PAPER = `xm3_prop_xm3_papers_01a`
local SOUNDS = 'HUD_MINI_GAME_SOUNDSET'

AddEventHandler('rsg-core:client:dataChanged', function(data) player = data end)

local function notify(key, kind) exports['rsg-core']:Notify({ description = L(key), type = kind, icon = 'car' }) end

local function help(key)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandDisplayHelp(0, false, true, -1)
end

local function hired() return player ~= nil and type(player.jobs) == 'table' and player.jobs[Config.Job] ~= nil end
local function working() return player ~= nil and player.job ~= nil and player.job.name == Config.Job end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function call(name)
    local res = Callback.await(name)
    if not res or not res.ok then notify(res and res.err or 'err_generic', 'error') return false end
    return true
end

---------------------------------------------------------------- panel
local function panel()
    if not state or IsPauseMenuActive() then
        if panelOn then SendNUIMessage({ action = 'hide' }) panelOn = false end
        return
    end
    panelOn = true
    local left = state.stage == 'deliver' and math.max(0, math.ceil((clockEnd - GetGameTimer()) / 1000)) or state.clock
    SendNUIMessage({ action = 'panel', position = Config.PanelPosition, stage = state.stage, left = left, clockTotal = state.clockTotal,
        delivered = state.count - state.left, count = state.count, round = state.round, done = state.done, total = state.total,
        text = { title = L('panel_title'), status = L('stage_' .. state.stage), area = L('area_' .. state.area), time = L('panel_time'), up = L('panel_up'),
            delivered = L('panel_delivered'), round = L('panel_round'), done = L('panel_done'), total = L('panel_total') } })
end

---------------------------------------------------------------- helpers
local function bike()
    if state and NetworkDoesNetworkIdExist(state.bike) then
        local veh = NetworkGetEntityFromNetworkId(state.bike)
        if veh ~= 0 and DoesEntityExist(veh) then return veh end
    end
end

local function onBike(veh) return veh ~= nil and GetPedInVehicleSeat(veh, -1) == PlayerPedId() end

local function loadModel(model)
    if not IsModelInCdimage(model) then return false end
    RequestModel(model)
    local limit = GetGameTimer() + 5000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
    return HasModelLoaded(model)
end

local function clearBlips()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
end

local function addBlip(pos, key, routed)
    local b = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(b, 1)
    SetBlipColour(b, 5)
    SetBlipScale(b, 0.9)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandSetBlipName(b)
    if routed then
        SetBlipRoute(b, true)
        SetBlipRouteColour(b, 5)
    end
    blips[#blips + 1] = b
end

-- Number and distance of the nearest doorstep that still waits for its paper.
local function nearestStop(pos)
    local best, gap
    for n, stop in ipairs(state.stops) do
        local d = not stop.done and flat(pos, stop.at)
        if d and (not gap or d < gap) then best, gap = n, d end
    end
    return best, gap
end

-- Every open doorstep gets a blip, the nearest one the route. After the round: the office.
local function drawRoute()
    clearBlips()
    if not state then return end
    if state.stage == 'return' then return addBlip(Config.Bays[1], 'blip_reload', true) end
    local near = nearestStop(GetEntityCoords(PlayerPedId()))
    for n, stop in ipairs(state.stops) do
        if not stop.done then addBlip(stop.at, 'blip_step', n == near) end
    end
end

---------------------------------------------------------------- the newspapers in the rider's hand
-- rsg-inventory takes away every weapon it did not give itself, so the papers are lent through it. An older version cannot do that.
local function lend(on)
    if GetResourceState('rsg-inventory') ~= 'started' then return true end
    return (pcall(function() exports['rsg-inventory']:LendWeapon(on and Config.Weapon or nil) end))
end

local function ownWeapon()
    if GetResourceState('rsg-inventory') ~= 'started' then return false end
    local ok, w = pcall(function() return exports['rsg-inventory']:GetCurrentWeapon() end)
    return ok and w ~= nil
end

local function putAway()
    if not held then return end
    held = false
    local ped = PlayerPedId()
    if HasPedGotWeapon(ped, WEAPON, false) then
        local inHand = GetSelectedPedWeapon(ped) == WEAPON
        RemoveWeaponFromPed(ped, WEAPON)
        if inHand then SetCurrentPedWeapon(ped, UNARMED, true) end
    end
    lend(false)
end

-- Keeps the papers in the hand. Returns false when the game's newspaper cannot be used; then papers are thrown as an object.
local function takePapers()
    if not IsWeaponValid(WEAPON) then return false end
    if ownWeapon() then putAway() return true end -- the rider took a weapon of their own; that one goes first
    if not held and not lend(true) then return false end
    held = true
    local ped = PlayerPedId()
    if not HasPedGotWeapon(ped, WEAPON, false) then GiveWeaponToPed(ped, WEAPON, 10, false, true) end
    if GetAmmoInPedWeapon(ped, WEAPON) < 5 then SetPedAmmo(ped, WEAPON, 10) end
    if GetSelectedPedWeapon(ped) ~= WEAPON then SetCurrentPedWeapon(ped, WEAPON, true) end
    return true
end

local function throwObject(ped)
    if not loadModel(PAPER) or not state then return end
    local rot, from = GetGameplayCamRot(2), GetEntityCoords(ped) + vector3(0.0, 0.0, 0.6)
    local x, z = math.rad(rot.x + 12.0), math.rad(rot.z) -- a little upwards, or it lands at the wheels
    local dir = vector3(-math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x))
    from = from + dir
    local obj = CreateObject(PAPER, from.x, from.y, from.z, false, false, false)
    SetModelAsNoLongerNeeded(PAPER)
    if not obj or obj == 0 then return end
    SetEntityNoCollisionEntity(obj, ped, false)
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then SetEntityNoCollisionEntity(obj, veh, false) end
    ActivatePhysics(obj)
    local v = GetEntityVelocity(ped) + dir * 20.0
    SetEntityVelocity(obj, v.x, v.y, v.z)
    flying[#flying + 1] = { obj = obj, till = GetGameTimer() + 6000 }
end

local function clearObjects(list)
    for i = #list, 1, -1 do
        if DoesEntityExist(list[i].obj) then DeleteEntity(list[i].obj) end
        list[i] = nil
    end
end

---------------------------------------------------------------- where a paper lands
-- Position of a paper of this player that is at the doorstep, or nil. `obj` is set for a paper thrown as an object.
local function paperAt(at)
    local r, up = Config.HitRadius, Config.HitHeight
    if held then
        local found, pos = GetCoordsOfProjectileTypeInArea(at.x - r, at.y - r, at.z - up, at.x + r, at.y + r, at.z + up, WEAPON, true)
        if found and found ~= 0 and pos and flat(pos, at) <= r then return pos end
    end
    for _, f in ipairs(flying) do
        if DoesEntityExist(f.obj) then
            local pos = GetEntityCoords(f.obj)
            if flat(pos, at) <= r and math.abs(pos.z - at.z) <= up then return pos, f.obj end
        end
    end
end

-- A paper counts when it lies on the ground or has stopped moving, on a porch the game does not count as ground.
local lastSeen
local function landed(pos, now)
    local ok, ground = GetGroundZFor_3dCoord(pos.x, pos.y, pos.z + 0.3, false)
    if ok and math.abs(pos.z - ground) <= 0.12 then return true end
    if not lastSeen or #(lastSeen.pos - pos) > 0.05 then lastSeen = { pos = pos, at = now } return false end
    return now - lastSeen.at > 250
end

local function layPaper(pos)
    if not loadModel(PAPER) then return end
    local obj = CreateObject(PAPER, pos.x, pos.y, pos.z + 0.05, false, false, false)
    SetModelAsNoLongerNeeded(PAPER)
    if not obj or obj == 0 then return end
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    SetEntityCollision(obj, false, false)
    papers[#papers + 1] = { obj = obj }
end

local function delivered(id, n, pos, obj)
    sending = true
    local stop = state.stops[n]
    ClearAreaOfProjectiles(pos.x, pos.y, pos.z, 1.0, 0)
    if obj and DoesEntityExist(obj) then DeleteEntity(obj) end
    CreateThread(function()
        local load, res = state.load, nil
        for _ = 1, 3 do -- the server may still see the rider a moment behind
            res = Callback.await('deliver', load, n)
            if (res and res.ok) or run ~= id then break end
            Wait(400)
        end
        if res and res.ok then
            stop.done = true
            PlaySoundFrontend(-1, 'CHECKPOINT_PERFECT', SOUNDS, true)
            if res.added then exports['rsg-core']:Notify({ description = L('hit', res.added), type = 'success', icon = 'clock', duration = 2500 }) end
            layPaper(pos)
        elseif run == id then
            notify(res and res.err or 'err_generic', 'error')
        end
        sending = false
    end)
end

---------------------------------------------------------------- on the road
local function deliverLoop(id)
    local nextCheck, usable, near = 0, true, nil
    while run == id and state do
        local wait, ped, now = 250, PlayerPedId(), GetGameTimer()
        local n, gap = nearestStop(GetEntityCoords(ped))
        if not n then break end
        if near and n ~= near then drawRoute() end -- the route follows the nearest doorstep
        near = n
        local riding = onBike(bike())
        local ready = not IsEntityDead(ped) and (riding or (gap < Config.ThrowDistance and not IsPedInAnyVehicle(ped, true)))
        if now >= nextCheck then
            nextCheck = now + 300
            if ready then usable = takePapers() else putAway() end
        end
        if gap < Config.ThrowDistance + 60.0 then
            wait = 0
            local at, r = state.stops[n].at, Config.HitRadius
            DrawMarker(1, at.x, at.y, at.z - 0.9, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, r * 2, r * 2, 1.6, 56, 189, 248, 90, false, false, 2, false, nil, nil, false)
            DrawMarker(2, at.x, at.y, at.z + 2.6, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.7, 0.7, 0.7, 56, 189, 248, 200, true, true, 2, false, nil, nil, false)
            if ready and gap < Config.ThrowDistance then
                if usable then help('help_throw')
                else
                    help('help_throw_object')
                    if IsControlJustPressed(0, 38) and #flying < 5 then throwObject(ped) end
                end
                if not sending then
                    local pos, obj = paperAt(at)
                    if pos and landed(pos, now) then lastSeen = nil delivered(id, n, pos, obj) end
                end
            end
        end
        for i = #flying, 1, -1 do
            if now > flying[i].till or not DoesEntityExist(flying[i].obj) then
                if DoesEntityExist(flying[i].obj) then DeleteEntity(flying[i].obj) end
                table.remove(flying, i)
            end
        end
        Wait(wait)
    end
    if run == id then putAway() end
    clearObjects(flying)
end

local function returnLoop(id)
    while run == id and state do
        local wait, veh = 500, bike()
        if onBike(veh) then
            local gap = #(GetEntityCoords(veh) - Config.Office)
            if gap < 80.0 then
                wait = 0
                local b = Config.Bays[1]
                DrawMarker(1, b.x, b.y, b.z - 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 4.0, 4.0, 1.2, 56, 189, 248, 120, false, false, 2, false, nil, nil, false)
                if gap < Config.ReturnRadius and GetEntitySpeed(veh) >= 1.0 then help('help_reload') end
            end
        end
        Wait(wait)
    end
end

---------------------------------------------------------------- server messages
RegisterNetEvent('rsg-newspaper:client:shift', function(new)
    local old = state
    state = new
    clockEnd = GetGameTimer() + new.clock * 1000
    panel()
    if old and old.stage == new.stage and old.load == new.load then
        if old.left ~= new.left then drawRoute() end
        return
    end
    run = run + 1
    local id = run
    if not old or old.load ~= new.load then clearObjects(papers) end
    drawRoute()
    if new.stage == 'deliver' then
        notify('go_deliver', 'info')
        CreateThread(function() deliverLoop(id) end)
    else
        putAway()
        if new.stage == 'return' then CreateThread(function() returnLoop(id) end) end
    end
end)

RegisterNetEvent('rsg-newspaper:client:shiftEnded', function()
    local veh, ped = bike(), PlayerPedId()
    run, state = run + 1, nil
    clearBlips()
    putAway()
    clearObjects(papers)
    panel()
    if veh and IsPedInVehicle(ped, veh, false) then TaskLeaveVehicle(ped, veh, 0) end
end)

CreateThread(function() -- the countdown, and hiding the panel behind the pause menu
    while true do
        Wait(500)
        if state then panel() end
    end
end)

---------------------------------------------------------------- engine
-- The bike is made by the server and the game does not always start its engine by itself, so it is started here: when the
-- rider sits down, and when they accelerate with the engine off. An empty or wrecked bike stays off.
local function startEngine(veh)
    local fuel = tonumber(Entity(veh).state.fuel)
    if (fuel and fuel <= 0) or GetVehicleEngineHealth(veh) <= 0 then return end
    SetVehicleNeedsToBeHotwired(veh, false)
    SetVehicleUndriveable(veh, false)
    SetVehicleEngineOn(veh, true, false, false)
end

CreateThread(function()
    local tries = 0
    while true do
        local wait, veh = 500, bike()
        if onBike(veh) then
            wait = 200
            if GetIsVehicleEngineRunning(veh) then
                tries = 15 -- started; from now on the rider may switch it off
            elseif tries < 15 or IsControlPressed(0, 71) then -- 71: accelerate
                tries = tries + 1
                startEngine(veh)
            end
        else
            tries = 0
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- the office
local function hire() call('hire') end
local function startShift() call('start') end
local function endShift() call('stop') end

local function action() -- what the E key does at the door
    if state then endShift() elseif hired() then startShift() else hire() end
end

local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end

local function removeZones()
    if GetResourceState('rsg-target') == 'started' then
        for _, z in ipairs(zones) do exports['rsg-target']:removeZone(z) end
    end
    zones = {}
end

local function registerTarget()
    if not useTarget() then return end
    removeZones()
    local dist = Config.CounterDistance
    zones[1] = exports['rsg-target']:addSphereZone({ coords = Config.Office, radius = 1.5, name = 'rsg-newspaper:office', options = {
        { name = 'newspaper_hire', label = L('target_hire'), icon = 'fa-solid fa-briefcase', distance = dist, canInteract = function() return Config.OpenHiring and not hired() end, onSelect = hire },
        { name = 'newspaper_start', label = L('target_start'), icon = 'fa-solid fa-newspaper', distance = dist, canInteract = function() return hired() and not state end, onSelect = startShift },
        { name = 'newspaper_stop', label = L('target_stop'), icon = 'fa-solid fa-flag-checkered', distance = dist, canInteract = function() return state ~= nil end, onSelect = endShift },
    } })
end
AddEventHandler('onClientResourceStart', function(res) if res == 'rsg-target' then zones = {} registerTarget() end end)

CreateThread(function()
    if Config.Blip then
        local b = AddBlipForCoord(Config.Office.x, Config.Office.y, Config.Office.z)
        SetBlipSprite(b, Config.Blip.sprite)
        SetBlipColour(b, Config.Blip.colour)
        SetBlipScale(b, Config.Blip.scale)
        SetBlipAsShortRange(b, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(L('blip_office'))
        EndTextCommandSetBlipName(b)
    end
    local tries = 0
    while Config.UseTarget and GetResourceState('rsg-target') ~= 'started' and tries < 100 do Wait(100) tries = tries + 1 end
    if #zones == 0 then registerTarget() end
    while true do
        local wait, ped = 1000, PlayerPedId()
        if not useTarget() then
            local d = Config.Office
            local gap = #(GetEntityCoords(ped) - d)
            if gap < 20.0 then
                wait = 0
                DrawMarker(1, d.x, d.y, d.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 0.6, 56, 189, 248, 140, false, false, 2, false, nil, nil, false)
                if gap < Config.CounterDistance and not IsPedInAnyVehicle(ped, false) then
                    help(state and 'prompt_stop' or working() and 'prompt_start' or hired() and 'err_switch' or 'prompt_hire')
                    if IsControlJustPressed(0, 38) then action() end
                end
            end
        end
        Wait(wait)
    end
end)

if Config.Command then
    RegisterCommand(Config.Command, function() if state then endShift() else startShift() end end, false)
end

exports('IsOnShift', function() return state ~= nil end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    putAway()
    clearObjects(papers)
    clearObjects(flying)
    clearBlips()
    removeZones()
end)
