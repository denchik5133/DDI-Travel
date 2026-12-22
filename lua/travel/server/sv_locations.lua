/***
 *   @addon         DDI-Travel
 *   @component     Destination service
 *   @version       2.0.0
 *   @license       MIT License
 *   @author        DDI Scripts
 *
 *   @contact
 *                  Discord: discord.gg/CND6B5sH3j
 *                  GitHub: https://github.com/denchik5133/DDI-Travel
 *                  Documentation: https://ddi-docs.site/travel
 *
 *   @description
 *                  Validates, creates, updates, deletes, and queries
 *                  destination records while coordinating asynchronous
 *                  persistence callbacks.
 *
 *   @functions
 *                  DDI.Travel.LocationService.Validate(data)
 *                  DDI.Travel.LocationService.Create(data, callback)
 *                  DDI.Travel.LocationService.Update(data, callback)
 *                  DDI.Travel.LocationService.SetEnabled(id, enabled, callback)
 *                  DDI.Travel.LocationService.Delete(id, callback)
 *                  DDI.Travel.LocationService.Get(id)
 *                  DDI.Travel.LocationService.GetPublicList(currentPlanet)
 */



local Travel = DDI.Travel
local DHook = DanLib.Hook
local DNetworkUtil = DanLib.NetworkUtil

local Locations = { }
Travel.LocationService = Locations

Travel.Locations = Travel.Locations or { }
local DTLocations = Travel.Locations

local _isvector = isvector
local _type = type
local _tostring = tostring
local _tonumber = tonumber
local _isangle = isangle
local _istable = istable
local _ostime = os.time
local _SysTime = SysTime
local _pairs = pairs
local _mathmax = math.max
local _mathmin = math.min
local _mathabs = math.abs
local _mathrandom = math.random
local _mathhuge = math.huge
local _stringlower = string.lower

local mutationBusy = false

local function _notifyMutation(callback, success, value)
    if (not isfunction(callback)) then
        return
    end

    local ok, err = pcall(callback, success, value)
    if (not ok) then
        ErrorNoHalt('[DDI-Travel] LocationService callback failed: ' .. _tostring(err) .. '\n')
    end
end

local function _isFiniteNumber(value)
    return _type(value) == 'number' and value == value and value > -_mathhuge and value < _mathhuge
end

local function _isFiniteVector(value)
    return _isvector(value) and _isFiniteNumber(value.x) and _isFiniteNumber(value.y) and _isFiniteNumber(value.z) and _mathabs(value.x) <= 32768 and _mathabs(value.y) <= 32768 and _mathabs(value.z) <= 32768
end

local function _validBounds(a, b)
    if (not _isFiniteVector(a) or not _isFiniteVector(b)) then
        return false
    end

    local dx, dy, dz = _mathabs(a.x - b.x), _mathabs(a.y - b.y), _mathabs(a.z - b.z)
    return (dx + dy + dz) >= 1 and dx <= 32768 and dy <= 32768 and dz <= 32768
end

local function _pointInsideBounds(point, a, b)
    local minX, maxX = _mathmin(a.x, b.x), _mathmax(a.x, b.x)
    local minY, maxY = _mathmin(a.y, b.y), _mathmax(a.y, b.y)
    local minZ, maxZ = _mathmin(a.z, b.z), _mathmax(a.z, b.z)
    return point.x >= minX and point.x <= maxX and point.y >= minY and point.y <= maxY and point.z >= minZ and point.z <= maxZ
end

function Locations.Validate(data)
    if (not _istable(data)) then
        return false, 'invalid_payload'
    end

    local id = _tostring(data.id or ''):Trim()
    local name = _tostring(data.name or ''):Trim()
    local model = _tostring(data.model or ''):Trim()
    local planet = _tostring(data.planet or ''):Trim()

    if (id == '' or #id > 48) then
        return false, 'invalid_id'
    end

    if (name == '' or #name > 96) then
        return false, 'invalid_name'
    end

    if (planet == '' or #planet > 48) then
        return false, 'invalid_planet'
    end

    if (#model > 256) then
        return false, 'invalid_model'
    end

    local description = _tostring(data.description or ''):Trim()
    if (#description > 512) then
        return false, 'invalid_description'
    end

    local spawnMode = _tostring(data.spawnMode or 'random')
    if (spawnMode ~= 'center' and spawnMode ~= 'random' and spawnMode ~= 'points') then
        return false, 'invalid_spawn_mode'
    end

    if (data.spawnPoints ~= nil and not _istable(data.spawnPoints)) then
        return false, 'invalid_spawn_points'
    end

    if (data.spawnAngles ~= nil) then
        if (not _isangle(data.spawnAngles) or not _isFiniteNumber(data.spawnAngles.p) or not _isFiniteNumber(data.spawnAngles.y) or not _isFiniteNumber(data.spawnAngles.r)) then
            return false, 'invalid_spawn_angles'
        end
    end

    if (data.spawnClearance ~= nil) then
        local clearance = _tonumber(data.spawnClearance)
        if (not _isFiniteNumber(clearance) or clearance < 0 or clearance > 256) then
            return false, 'invalid_spawn_clearance'
        end
    end

    if (not _validBounds(data.boundA, data.boundB)) then
        return false, 'invalid_bounds'
    end

    if (data.spawnPoints ~= nil) then
        local count, highestIndex = 0, 0
        for index, point in _pairs(data.spawnPoints) do
            if (_type(index) ~= 'number' or index < 1 or index > 128 or index % 1 ~= 0) then
                return false, 'invalid_spawn_points'
            end
            if (not _isFiniteVector(point) or not _pointInsideBounds(point, data.boundA, data.boundB)) then
                return false, 'invalid_spawn_points'
            end
            count = count + 1
            highestIndex = _mathmax(highestIndex, index)
        end

        -- Require a compact array so #spawnPoints is deterministic in Lua.
        if (count > 128 or count ~= highestIndex) then
            return false, 'invalid_spawn_points'
        end
    end

    -- if (model ~= '' and not DNetworkUtil:IsValidModel(model)) then
    --     return false, 'invalid_model_path'
    -- end

    return true
end

-- Mutations accept an optional callback. JSON completes synchronously; SQL
-- returns true, 'pending' and reports the durable result through callback.
function Locations.Create(data, callback)
    if mutationBusy then
        return false, 'storage_busy'
    end
    if (not _istable(data)) then
        return false, 'invalid_payload'
    end

    data.id = _tostring(data.id or ''):Trim()
    if (data.id == '') then
        local random = _mathrandom(1, 2147483647)
        repeat
            data.id = 'travel_' .. DanLib.NetworkUtil:CRC(game.GetMap() .. ':' .. _tostring(_ostime()) .. ':' .. _tostring(_SysTime()) .. ':' .. _tostring(random))
            random = _mathrandom(1, 2147483647)
        until not DTLocations[data.id]
    end

    local ok, reason = Locations.Validate(data)
    if (not ok) then
        return false, reason
    end

    local id = _tostring(data.id)
    if DTLocations[id] then
        return false, 'already_exists'
    end

    local now = _ostime()
    local location = {
        id = id, name = _tostring(data.name),
        planet = _tostring(data.planet):Trim(),
        model = _tostring(data.model or ''),
        description = _tostring(data.description or ''),
        spawnMode = _tostring(data.spawnMode or 'random'),
        spawnAngles = data.spawnAngles or angle_zero,
        spawnPoints = data.spawnPoints or { },
        spawnClearance = _mathmax(0, _mathmin(_tonumber(data.spawnClearance) or 24, 256)),
        boundA = data.boundA, boundB = data.boundB, enabled = true,
        createdAt = now, updatedAt = now
    }

    mutationBusy = true
    DTLocations[id] = location
    local completed, resultOK, resultValue = false, false, nil
    local function _finish(success, err)
        if completed then
            return
        end
        completed = true
        mutationBusy = false
        if (not success) then
            DTLocations[id] = nil
            resultOK, resultValue = false, 'storage_save_failed'
            _notifyMutation(callback, false, resultValue)
            return
        end

        if Travel.Zones then
            Travel.Zones.SpawnOne(id)
        end

        DHook:Run('DDITravel.LocationCreated', location)
        resultOK, resultValue = true, location
        _notifyMutation(callback, true, location)
    end

    local saved = Travel.Storage and Travel.Storage.Save and Travel.Storage.Save(_finish)
    if (saved ~= true and not completed) then
        _finish(false, 'storage_unavailable')
    end

    if completed then
        return resultOK, resultValue
    end
    return true, 'pending'
end

function Locations.Update(data, callback)
    if mutationBusy then
        return false, 'storage_busy'
    end

    local ok, reason = Locations.Validate(data)
    if (not ok) then
        return false, reason
    end

    local id = _tostring(data.id)
    local old = DTLocations[id]
    if (not old) then
        return false, 'not_found'
    end

    local previous = {
        name = old.name, planet = old.planet, model = old.model,
        description = old.description, spawnMode = old.spawnMode,
        spawnAngles = old.spawnAngles, spawnPoints = old.spawnPoints,
        spawnClearance = old.spawnClearance, boundA = old.boundA,
        boundB = old.boundB, updatedAt = old.updatedAt
    }

    old.name = _tostring(data.name)
    old.planet = _tostring(data.planet):Trim()
    old.model = _tostring(data.model or '')
    old.description = _tostring(data.description or '')
    old.spawnMode = _tostring(data.spawnMode or 'random')
    old.spawnAngles = data.spawnAngles or angle_zero
    old.spawnPoints = data.spawnPoints or { }
    old.spawnClearance = _mathmax(0, _mathmin(_tonumber(data.spawnClearance) or 24, 256))
    old.boundA, old.boundB = data.boundA, data.boundB
    old.updatedAt = _ostime()

    mutationBusy = true
    local completed, resultOK, resultValue = false, false, nil
    local function _finish(success, err)
        if completed then
            return
        end
        completed = true
        mutationBusy = false
        if (not success) then
            old.name, old.planet, old.model = previous.name, previous.planet, previous.model
            old.description, old.spawnMode = previous.description, previous.spawnMode
            old.spawnAngles, old.spawnPoints = previous.spawnAngles, previous.spawnPoints
            old.spawnClearance = previous.spawnClearance
            old.boundA, old.boundB = previous.boundA, previous.boundB
            old.updatedAt = previous.updatedAt
            resultOK, resultValue = false, 'storage_save_failed'
            _notifyMutation(callback, false, resultValue)
            return
        end

        if Travel.Zones then
            Travel.Zones.SpawnOne(id)
        end

        DHook:Run('DDITravel.LocationUpdated', old)
        resultOK, resultValue = true, old
        _notifyMutation(callback, true, old)
    end

    local saved = Travel.Storage and Travel.Storage.Save and Travel.Storage.Save(_finish)
    if (saved ~= true and not completed) then
        _finish(false, 'storage_unavailable')
    end

    if completed then
        return resultOK, resultValue
    end
    return true, 'pending'
end

-- Enable or disable a destination without rebuilding its configuration.
-- The change is persisted before the trigger entity and public hooks are updated.
function Locations.SetEnabled(id, enabled, callback)
    if mutationBusy then
        return false, 'storage_busy'
    end

    id = _tostring(id or '')
    if (id == '' or _type(enabled) ~= 'boolean') then
        return false, 'invalid_payload'
    end

    local location = DTLocations[id]
    if (not location) then
        return false, 'not_found'
    end

    local previous = location.enabled ~= false
    if (previous == enabled) then
        _notifyMutation(callback, true, location)
        return true, location
    end

    mutationBusy = true
    location.enabled = enabled

    local completed, resultOK, resultValue = false, false, nil
    local function _finish(success, err)
        if completed then
            return
        end
        completed = true
        mutationBusy = false

        if (not success) then
            location.enabled = previous
            resultOK, resultValue = false, 'storage_save_failed'
            _notifyMutation(callback, false, resultValue)
            return
        end

        if Travel.Zones then
            Travel.Zones.SpawnOne(id)
        end

        DHook:Run('DDITravel.LocationUpdated', location)
        resultOK, resultValue = true, location
        _notifyMutation(callback, true, location)
    end

    local saved = Travel.Storage and Travel.Storage.Save and Travel.Storage.Save(_finish)
    if (saved ~= true and not completed) then
        _finish(false, 'storage_unavailable')
    end

    if completed then
        return resultOK, resultValue
    end
    return true, 'pending'
end

function Locations.Delete(id, callback)
    if mutationBusy then
        return false, 'storage_busy'
    end

    id = _tostring(id or '')
    local old = DTLocations[id]
    if (not old) then
        return false, 'not_found'
    end

    mutationBusy = true
    DTLocations[id] = nil
    local completed, resultOK, resultValue = false, false, nil
    local function _finish(success, err)
        if completed then
            return
        end
        completed = true
        mutationBusy = false
        if (not success) then
            DTLocations[id] = old
            resultOK, resultValue = false, 'storage_save_failed'
            _notifyMutation(callback, false, resultValue)
            return
        end

        if Travel.Zones then
            Travel.Zones.RemoveOne(id)
        end

        DHook:Run('DDITravel.LocationDeleted', id, old)
        resultOK, resultValue = true, nil
        _notifyMutation(callback, true, id)
    end

    local saved
    if (Travel.Storage and Travel.Storage.Delete) then
        saved = Travel.Storage.Delete(id, _finish)
    elseif (Travel.Storage and Travel.Storage.Save) then
        saved = Travel.Storage.Save(_finish)
    end

    if (saved ~= true and not completed) then
        _finish(false, 'storage_unavailable')
    end

    if completed then
        return resultOK, resultValue
    end
    return true, 'pending'
end

function Locations.Get(id)
    return DTLocations[_tostring(id or '')]
end

function Locations.GetPublicList(currentPlanet)
    local result = { }
    currentPlanet = _stringlower(_tostring(currentPlanet or ''):Trim())
    for id, location in _pairs(DTLocations) do
        local planet = _tostring(location.planet or ''):Trim()
        local normalizedPlanet = _stringlower(planet)
        -- Include legacy locations even if their older JSON record had no Planet field.
        -- Exclude only the current planet when that context is known.
        if (location.enabled ~= false and planet ~= '' and (currentPlanet == '' or normalizedPlanet ~= currentPlanet)) then
            result[id] = {
                id = location.id or id,
                name = location.name or id,
                planet = planet,
                model = location.model or '',
                description = location.description or '',
                enabled = true
            }
        end
    end
    return result
end
