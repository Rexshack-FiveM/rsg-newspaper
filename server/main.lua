-- The newspaper round. The server owns all of it: it picks the doorsteps, runs the clock, checks where the rider is and pays.
-- The client sees where a paper lands and says which doorstep it was.
local core = exports['rsg-core']
local shifts = {}              -- [src] = the shift
local busy, startedAt = {}, {} -- cleared on logout: Enhanced reuses server IDs

local function fail(err) return { ok = false, err = err } end
local function notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind, icon = icon or 'car' }) end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function pedOf(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return ped end
end

local function atOffice(src)
    local ped = pedOf(src)
    return ped ~= nil and #(GetEntityCoords(ped) - Config.Office) <= Config.CounterDistance + 3.0
end

local function working(src)
    local job = core:GetJob(src)
    return type(job) == 'table' and job.name == Config.Job
end

-- True when the player sits at the handlebars of their company bike.
local function riding(src, s)
    local ped = pedOf(src)
    return ped ~= nil and DoesEntityExist(s.bike) and GetPedInVehicleSeat(s.bike, -1) == ped
end

local function send(src, s)
    TriggerClientEvent('rsg-newspaper:client:shift', src, {
        stage = s.stage, load = s.load, bike = s.net, area = Config.Areas[s.area].id, stops = s.stops, left = s.left, count = #s.stops,
        clock = s.ends and math.max(0, s.ends - os.time()) or s.clock, clockTotal = s.clockTotal,
        round = s.round, done = s.done, total = s.total,
    })
end

-- Honest work: reputation through rsg-reputation when it runs. In its own thread, so the job never waits for it.
local function addReputation(src, points)
    Employment.Work(src, Config.Job, points) -- counts for the weekly job report of rsg-jobcentre
    local track = Config.Reputation and Config.Reputation.track
    if not track or (points or 0) <= 0 or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        local ok, err = pcall(function() exports['rsg-reputation']:Add(src, track, points, 'job_newspaper') end)
        if not ok then print(('^1[rsg-newspaper] reputation failed: %s^0'):format(err)) end
    end)
end

---------------------------------------------------------------- a round
-- Length of the round when the rider always goes to the nearest doorstep that is left, and of the first part of it.
local function measure(stops)
    local pos, open, total, first = Config.Office, {}, 0.0, nil
    for i, stop in ipairs(stops) do open[i] = stop.at end
    while #open > 0 do
        local best, gap
        for i, at in ipairs(open) do
            local d = flat(pos, at)
            if not gap or d < gap then best, gap = i, d end
        end
        pos, total, first = open[best], total + gap, first or gap
        table.remove(open, best)
    end
    return total, first or 0.0
end

local function pickArea(s)
    if s.load == 0 then return 1 end -- the nearest area is the first round of a shift
    if #Config.Areas == 1 then return 1 end
    local n = math.random(#Config.Areas - 1)
    return n >= s.area and n + 1 or n -- never the same area twice in a row
end

local function pickStops(area)
    local list = {}
    for i, at in ipairs(Config.Areas[area].steps) do list[i] = at end
    local stops = {}
    for i = 1, math.min(Config.Stops, #list) do stops[i] = { at = table.remove(list, math.random(#list)), done = false } end
    return stops
end

local function setFuel(bike)
    if GetResourceState('rsg-fuel') == 'started' then exports['rsg-fuel']:SetFuel(bike, Config.Bike.fuel)
    else Entity(bike).state:set('fuel', Config.Bike.fuel, true) end
end

local function newRound(src, s, area)
    s.area = area or pickArea(s)
    s.stops = pickStops(s.area)
    local C, length, first = Config.Clock, measure(s.stops)
    local total = C.extra + length / C.speed
    s.clock = math.floor(math.min(total, first / C.speed + total * C.start))
    s.perPaper = math.max(0, total - s.clock) / #s.stops
    s.clockTotal = s.clock
    s.load, s.left, s.round, s.hits = s.load + 1, #s.stops, 0, 0
    s.ends, s.stage, s.loadedAt = nil, 'mount', os.time()
    setFuel(s.bike)
    send(src, s)
end

-- Pays what the round earned so far. Whole rounds are paid at once, so small amounts do not get lost in rounding.
local function settle(src, s)
    local hits, base = s.hits, s.round
    if hits <= 0 then return end
    s.hits, s.round = 0, 0 -- before paying, so nothing can be paid twice
    local all = hits == #s.stops
    local left = s.ends and math.max(0, s.ends - os.time()) or 0
    local tip = all and math.floor(Config.Pay.tip * math.min(1.0, left / Config.TipSeconds)) or 0
    local sum = math.floor(Economy.Price('fare', base + tip + (all and Config.Pay.bonus or 0)))
    if sum <= 0 then return end
    if not core:AddMoney(src, Config.PayTo, sum, 'job:newspaper') then return notify(src, 'err_generic', 'error') end
    s.total = s.total + sum
    notify(src, all and 'paid_all' or 'paid', 'success', 'money', hits, sum)
    local rep = Config.Reputation
    local points = all and (rep and rep.full or 4) or hits * 2 >= #s.stops and (rep and rep.half or 2) or 0
    if points > 0 then addReputation(src, points) end
    if Config.LogRuns then
        core:Log('newspaper', 'round', { src = src, title = 'Newspaper round finished', level = 'success', fields = {
            { name = 'Area', value = Config.Areas[s.area].id }, { name = 'Papers', value = ('%d/%d'):format(hits, #s.stops) }, { name = 'Earned', value = '$' .. sum } } })
    end
end

local function finish(src, s, key, kind)
    settle(src, s)
    s.stage, s.loadedAt = 'return', os.time()
    notify(src, key, kind)
    send(src, s)
end

---------------------------------------------------------------- shifts
local function removeBike(bike) if bike and DoesEntityExist(bike) then DeleteEntity(bike) end end

-- now: the player is gone or the script stops, so nobody has to get off the bike first.
local function endShift(src, reason, now)
    local s = shifts[src]
    if not s then return false end
    shifts[src] = nil
    if not now then settle(src, s) end
    TriggerClientEvent('rsg-newspaper:client:shiftEnded', src) -- also at the character screen, where the player stays connected
    if now then
        removeBike(s.bike)
    else
        notify(src, reason, reason == 'shift_ended' and 'success' or 'warn')
        if s.done > 0 then notify(src, 'shift_summary', 'info', 'money', s.done, s.total) end
        SetTimeout(6000, function() removeBike(s.bike) end)
    end
    if Config.LogShift then
        core:Log('newspaper', 'shift', { src = src, title = 'Newspaper shift ended', level = 'info', fields = {
            { name = 'Papers', value = tostring(s.done) }, { name = 'Earned', value = '$' .. s.total },
            { name = 'Minutes', value = tostring((os.time() - s.started) // 60) }, { name = 'End', value = reason } } })
    end
    return true
end

local function freeBay()
    local vehicles = GetAllVehicles()
    for _, bay in ipairs(Config.Bays) do
        local clear = true
        for _, v in ipairs(vehicles) do
            if GetEntityRoutingBucket(v) == 0 and #(GetEntityCoords(v) - bay.xyz) < 2.5 then clear = false break end
        end
        if clear then return bay end
    end
end

Callback.register('hire', function(src)
    if not core:GetPlayerData(src) then return fail('err_generic') end
    if not Config.OpenHiring then return fail('err_closed') end
    if core:IsDead(src) or not atOffice(src) then return fail('err_counter') end
    if core:HasJob(src, Config.Job) then return fail('err_switch') end
    if Employment.Apply(src, Config.Job) then return { ok = true } end -- rsg-jobcentre decides who gets the job
    if core:JobLimitReached(src, Config.Job) then return fail('err_limit') end
    if not core:SetJob(src, Config.Job, Config.Grade) then return fail('err_generic') end
    if Config.LogHire then core:Log('newspaper', 'hire', { src = src, title = 'Hired as a newspaper rider', level = 'info' }) end
    notify(src, 'hired', 'success', 'briefcase')
    return { ok = true }
end)

local function start(src)
    if shifts[src] then return fail('err_on_shift') end
    if not core:GetPlayerData(src) or core:IsDead(src) then return fail('err_generic') end
    if not working(src) then return fail(core:HasJob(src, Config.Job) and 'err_switch' or 'err_job') end
    if GetPlayerRoutingBucket(src) ~= 0 or not atOffice(src) then return fail('err_counter') end
    if startedAt[src] and os.time() - startedAt[src] < Config.StartCooldown then return fail('err_shift_cooldown') end
    local bay = freeBay()
    if not bay then return fail('err_bays') end
    local bike = CreateVehicleServerSetter(joaat(Config.Bike.model), 'bike', bay.x, bay.y, bay.z + 0.3, bay.w)
    local tries = 0
    while (not bike or bike == 0 or not DoesEntityExist(bike)) and tries < 40 do Wait(50) tries = tries + 1 end
    if not bike or bike == 0 or not DoesEntityExist(bike) then return fail('err_generic') end
    -- The player may have left or changed job while the bike was being made.
    if not working(src) or not atOffice(src) then removeBike(bike) return fail('err_generic') end
    SetVehicleNumberPlateText(bike, ('%s%04d'):format(Config.Bike.plate:sub(1, 4), math.random(0, 9999)))
    SetVehicleDoorsLocked(bike, 1)
    local now = os.time()
    startedAt[src] = now
    local s = { bike = bike, net = NetworkGetNetworkIdFromEntity(bike), started = now, seen = now, load = 0, done = 0, total = 0 }
    shifts[src] = s
    newRound(src, s)
    notify(src, 'shift_started', 'success')
    return { ok = true }
end

Callback.register('start', function(src)
    if busy[src] then return fail('err_generic') end
    busy[src] = true
    local ok, res = pcall(start, src)
    busy[src] = nil
    if not ok then print(('^1[rsg-newspaper] start failed: %s^0'):format(res)) return fail('err_generic') end
    return res
end)

Callback.register('stop', function(src)
    if not endShift(src, 'shift_ended') then return fail('err_no_shift') end
    return { ok = true }
end)

---------------------------------------------------------------- a paper
-- n: the doorstep of this round the paper landed on.
Callback.register('deliver', function(src, load, n)
    local s = shifts[src]
    if not s or s.stage ~= 'deliver' or load ~= s.load or math.type(n) ~= 'integer' then return fail('err_generic') end
    local stop, ped, now = s.stops[n], pedOf(src), os.time()
    if not stop or stop.done or now > s.ends + 3 or not ped or core:IsDead(src) or not working(src) or GetPlayerRoutingBucket(src) ~= 0 then return fail('err_generic') end
    if flat(GetEntityCoords(ped), stop.at) > Config.ThrowDistance + 5.0 then return fail('err_far') end
    -- The rider can throw from ThrowDistance on this side of the last doorstep to ThrowDistance on the near side of this one.
    local dist, took = flat(s.lastPos, stop.at) - 2 * Config.ThrowDistance, now - s.lastAt
    if took + 1 < dist / Config.MaxSpeed then
        if GetResourceState('rsg-anticheat') == 'started' then
            exports['rsg-anticheat']:Flag(src, 'newspaper_round', ('%dm in %ds'):format(math.floor(dist), took), 4)
        end
        return fail('err_generic')
    end
    stop.done = true
    s.left, s.lastPos, s.lastAt = s.left - 1, stop.at, now
    s.hits, s.done, s.round = s.hits + 1, s.done + 1, s.round + Config.Areas[s.area].pay
    if s.left == 0 then
        finish(src, s, 'all_done', 'success')
    else
        s.extra = (s.extra or 0) + s.perPaper
        local add = math.floor(s.extra)
        s.extra, s.ends = s.extra - add, s.ends + add
        s.clockTotal = math.max(s.clockTotal, s.ends - now)
        send(src, s)
        return { ok = true, added = add }
    end
    return { ok = true }
end)

---------------------------------------------------------------- once a second
local function tick(src, s, now)
    if not working(src) then return endShift(src, 'end_job') end
    if core:IsDead(src) then return endShift(src, 'end_dead') end
    if not DoesEntityExist(s.bike) then return endShift(src, 'end_bike') end
    local onBike = riding(src, s)
    if onBike then s.seen, s.driven = now, true end
    -- Engine health is only trusted once somebody's game has reported it, so not before the first ride.
    if s.driven and GetVehicleEngineHealth(s.bike) <= 0 then return endShift(src, 'end_bike') end
    if now - s.seen > Config.IdleSeconds then return endShift(src, 'end_idle') end
    if now - s.loadedAt > Config.RunTimeout then return endShift(src, 'end_timeout') end

    if s.stage == 'mount' then
        if onBike then
            s.stage, s.ends, s.extra, s.lastPos, s.lastAt = 'deliver', now + s.clock, 0, GetEntityCoords(s.bike), now
            send(src, s)
        end
    elseif s.stage == 'deliver' then
        if now > s.ends + 3 then finish(src, s, 'time_up', 'warn') end -- a paper may still be in the air
    elseif s.stage == 'return' and onBike and GetEntitySpeed(s.bike) < 1.0 then
        if #(GetEntityCoords(s.bike) - Config.Office) <= Config.ReturnRadius then
            newRound(src, s)
            notify(src, 'loaded', 'success')
        end
    end
end

if Config.TestCommand then
    RegisterCommand(Config.TestCommand, function(src, args)
        if src == 0 or not IsPlayerAceAllowed(src, Config.Ace) then return end
        local s = shifts[src]
        if not s then return notify(src, 'err_no_shift', 'error') end
        for i, a in ipairs(Config.Areas) do
            if a.id == args[1] then
                s.hits, s.round = 0, 0 -- a round that is broken off pays nothing
                newRound(src, s, i)
                core:Log('newspaper', 'test', { src = src, title = 'Newspaper round given by staff', level = 'admin', fields = { { name = 'Area', value = a.id } } })
                return
            end
        end
    end, false)
end

CreateThread(function()
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for src in pairs(shifts) do list[#list + 1] = src end -- a shift can end inside tick
        for _, src in ipairs(list) do
            if shifts[src] then
                local ok, err = pcall(tick, src, shifts[src], now)
                if not ok then print(('^1[rsg-newspaper] %s^0'):format(err)) end
            end
        end
    end
end)

AddEventHandler('rsg-core:server:jobChanged', function(src, job)
    if shifts[src] and (not job or job.name ~= Config.Job) then endShift(src, 'end_job') end
end)

local function gone(src)
    endShift(src, 'logout', true)
    busy[src], startedAt[src] = nil, nil
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, s in pairs(shifts) do removeBike(s.bike) end
end)

exports('IsOnShift', function(src) return shifts[tonumber(src)] ~= nil end)
exports('GetRiders', function()
    local out = {}
    for src in pairs(shifts) do out[#out + 1] = src end
    return out
end)
