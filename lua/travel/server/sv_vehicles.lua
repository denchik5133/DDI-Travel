/***
 *   @addon         DDI-Travel
 *   @component     Vehicle adapters and transport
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
 *                  Detects supported LFS/LVS vehicles, resolves drivers,
 *                  calculates vehicle bounds, searches for safe spawn positions,
 *                  and performs vehicle teleportation.
 *
 *   @functions
 *                  DDI.Travel.Vehicles.GetAdapter(ent)
 *                  DDI.Travel.Vehicles.IsVehicle(ent)
 *                  DDI.Travel.Vehicles.GetPlayerVehicle(player)
 *                  DDI.Travel.Vehicles.GetDriver(ent)
 *                  DDI.Travel.Vehicles.FindBlocked(position, ignore, halfExtents, clearance)
 *                  DDI.Travel.Vehicles.FindSpawnPosition(location, vehicle)
 *                  DDI.Travel.Vehicles.GetSpawnAngles(location, vehicle)
 *                  DDI.Travel.Vehicles.Teleport(ent, position, angles)
 */



local DNetworkUtil = DanLib.NetworkUtil
local DHook = DanLib.Hook
local DTimer = DanLib.Timer

local DTravel = DDI.Travel
local DVehicles = { }
DTravel.Vehicles = DVehicles

local _IsValid = IsValid
local _pairs = pairs
local _ipairs = ipairs
local _istable = istable
local _isangle = isangle
local _isvector = isvector
local _tonumber = tonumber
local _pcall = pcall
local _Angle = Angle
local _Vector = Vector
local _isfunction = isfunction
local _type = type
local _mathmin = math.min
local _mathmax = math.max
local _mathabs = math.abs
local _mathRand = math.Rand
local _mathrandom = math.random
local _entsGetAll = ents.GetAll

local function _valid(ent)
    return _IsValid(ent) and ent:IsVehicle() == false
end

DTravel.RegisterAdapter('lfs', {
        IsVehicle = function(ent)
            return _IsValid(ent) and ent.LFS == true
        end,
        GetDriver = function(ent)
            if (not _IsValid(ent)) then
                return NULL
            end

            if ent.GetDriver then
                return ent:GetDriver()
            end
            return NULL
        end,
        GetPlayerVehicle = function(pPlayer)
            if (not _IsValid(pPlayer) or not pPlayer:IsPlayer() or not _isfunction(pPlayer.lfsGetPlane)) then
                return nil
            end

            local ent = pPlayer:lfsGetPlane()
            return _IsValid(ent) and ent or nil
        end
    })

DTravel.RegisterAdapter('lvs', {
        IsVehicle = function(ent)
            return _IsValid(ent) and ent.LVS == true
        end,
        GetDriver = function(ent)
            if (not _IsValid(ent) or not ent.GetDriver) then
                return NULL
            end
            return ent:GetDriver()
        end,
        GetPlayerVehicle = function(pPlayer)
            if (not _IsValid(pPlayer) or not pPlayer:IsPlayer() or not _isfunction(pPlayer.lvsGetVehicle)) then
                return nil
            end

            local ent = pPlayer:lvsGetVehicle()
            return _IsValid(ent) and ent or nil
        end
    })

local function _isAdapterEnabled(id)
    if (id == 'lfs') then
        return DTravel.GetConfig('EnableLFS', true) ~= false
    end

    if (id == 'lvs') then
        return DTravel.GetConfig('EnableLVS', true) ~= false
    end

    -- Third-party adapters are enabled by default.
    return true
end

function DVehicles.GetAdapter(ent)
    if (not _IsValid(ent)) then
        return nil
    end

    for id, adapter in _pairs(DTravel.Adapters) do
        if (_isAdapterEnabled(id) and _type(adapter) == 'table' and _isfunction(adapter.IsVehicle)) then
            local ok, result = _pcall(adapter.IsVehicle, ent)
            if (ok and result == true) then
                return id, adapter
            end
        end
    end
end

function DVehicles.IsVehicle(ent)
    return DVehicles.GetAdapter(ent) ~= nil
end

-- Keep a lightweight registry of recognized aircraft. The previous fallback
-- scanned every entity on the map whenever a player vehicle lookup failed.
-- Entity creation is checked after initialization so LFS/LVS flags are ready.
local vehicleCandidates = setmetatable({ }, {
    __mode = 'k'
})

local function _trackVehicle(ent)
    if (not _IsValid(ent)) then
        return
    end

    if DVehicles.GetAdapter(ent) then
        vehicleCandidates[ent] = true
    end
end

DHook:Add('OnEntityCreated', 'DDI.Travel.TrackVehicleCreated', function(ent)
    DTimer:Simple(0.1, function()
        _trackVehicle(ent)
    end)
end)

DHook:Add('EntityRemoved', 'DDI.Travel.TrackVehicleRemoved', function(ent)
    vehicleCandidates[ent] = nil
end)

-- One initial scan covers aircraft that existed before DDI-Travel loaded.
for _, ent in _ipairs(_entsGetAll()) do
    _trackVehicle(ent)
end

-- Resolve the vehicle controlled by a player.
-- Adapter.GetPlayerVehicle is optional: framework-native lookup is preferred
-- when available, while seat-parent and tracked-driver fallbacks cover bases
-- that do not expose a direct player-to-vehicle API.
function DVehicles.GetPlayerVehicle(pPlayer)
    if (not _IsValid(pPlayer) or not pPlayer:IsPlayer()) then
        return nil
    end

    -- First use native lookup callbacks, but only for currently enabled adapters.
    for id, adapter in _pairs(DTravel.Adapters) do
        if (_isAdapterEnabled(id) and _type(adapter) == 'table' and _isfunction(adapter.GetPlayerVehicle)) then
            local ok, ent = _pcall(adapter.GetPlayerVehicle, pPlayer)
            if (ok and _IsValid(ent) and DVehicles.IsVehicle(ent)) then
                vehicleCandidates[ent] = true
                return ent
            end
        end
    end

    -- Some vehicle bases expose their parent through the player's occupied seat.
    local seatOK, seat = _pcall(pPlayer.GetVehicle, pPlayer)
    if (seatOK and _IsValid(seat)) then
        local parentOK, parent = _pcall(seat.GetParent, seat)
        if (parentOK and _IsValid(parent) and DVehicles.IsVehicle(parent)) then
            vehicleCandidates[parent] = true
            return parent
        end
    end

    -- Last fallback checks only tracked supported vehicles, not every map entity.
    for ent in _pairs(vehicleCandidates) do
        if (not _IsValid(ent)) then
            vehicleCandidates[ent] = nil
        else
            local _, adapter = DVehicles.GetAdapter(ent)
            if (adapter and _isfunction(adapter.GetDriver)) then
                local ok, driver = _pcall(adapter.GetDriver, ent)
                if (ok and driver == pPlayer) then
                    return ent
                end
            else
                vehicleCandidates[ent] = nil
            end
        end
    end

    return nil
end

function DVehicles.GetDriver(ent)
    local _, adapter = DVehicles.GetAdapter(ent)
    if (not adapter) then
        return NULL
    end

    local ok, driver = _pcall(adapter.GetDriver, ent)
    if ok and _IsValid(driver) and driver:IsPlayer() then
        return driver
    end
    return NULL
end

local function _bounds(location)
    local a, b = location.boundA, location.boundB
    return _Vector(_mathmin(a.x, b.x), _mathmin(a.y, b.y), _mathmin(a.z, b.z)), _Vector(_mathmax(a.x, b.x), _mathmax(a.y, b.y), _mathmax(a.z, b.z))
end

local function _vehicleWorldBounds(ent, spawnAngles)
    -- Project the model's real local OBB into world-axis extents for TraceHull.
    -- Unlike the previous max(X,Y) square approximation, this preserves the
    -- aircraft's actual footprint and accounts for its configured spawn yaw/pitch/roll.
    local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    local size = maxs - mins
    local localCenter = (mins + maxs) * 0.5
    local half = size * 0.5
    local ang = spawnAngles or angle_zero
    local forward, right, up = ang:Forward(), ang:Right(), ang:Up()
    local extents = _Vector(_mathabs(forward.x) * half.x + _mathabs(right.x) * half.y + _mathabs(up.x) * half.z, _mathabs(forward.y) * half.x + _mathabs(right.y) * half.y + _mathabs(up.y) * half.z, _mathabs(forward.z) * half.x + _mathabs(right.z) * half.y + _mathabs(up.z) * half.z)
    local centerOffset = forward * localCenter.x + right * localCenter.y + up * localCenter.z
    return extents, centerOffset
end

function DVehicles.FindBlocked(position, ignore, halfExtents, requestedClearance)
    halfExtents = halfExtents or _Vector(48, 48, 32)
    local clearance = _tonumber(requestedClearance) or _tonumber(DTravel.GetConfig('SpawnClearance', 24)) or 24
    local mins = _Vector(-halfExtents.x - clearance, -halfExtents.y - clearance, -halfExtents.z - clearance)
    local maxs = _Vector(halfExtents.x + clearance, halfExtents.y + clearance, halfExtents.z + clearance)
    local trace = DNetworkUtil:TraceHull({
        start = position,
        endpos = position,
        mins = mins,
        maxs = maxs,
        mask = MASK_SOLID,
        filter = function(ent)
            if (ent == ignore) then
                return false
            end

            if ent:IsPlayer() then
                return false
            end

            return true
        end
    })

    if (trace.Hit or trace.StartSolid or trace.AllSolid) then
        return trace.Entity or game.GetWorld()
    end
    return nil
end

function DVehicles.FindSpawnPosition(location, vehicle)
    if (not location or not _IsValid(vehicle)) then
        return nil, 'invalid'
    end

    local mins, maxs = _bounds(location)
    local spawnAngles = location.spawnAngles or angle_zero
    local half, centerOffset = _vehicleWorldBounds(vehicle, spawnAngles)
    local clearance = _tonumber(location.spawnClearance) or _tonumber(DTravel.GetConfig('SpawnClearance', 24)) or 24
    clearance = _mathmax(0, _mathmin(clearance, 128))

    -- Test candidates as they are generated. Avoid allocating and filling a
    -- temporary array for random positions or copying/shuffling spawn points.
    local safeOffset = DTravel.Config.Vehicles.SafeSpawnOffset or vector_origin
    local function _tryPosition(position)
        if (not _isvector(position)) then
            return nil
        end

        local finalPosition = position + safeOffset
        -- Keep the legacy zone-boundary rule: the entity origin must be
        -- inside the destination zone. Requiring the entire model OBB to fit
        -- inside the zone rejects many valid LFS/LVS aircraft because their
        -- OBBs can be much larger than the usable collision footprint.
        local insideZone = finalPosition.x >= mins.x and finalPosition.x <= maxs.x
            and finalPosition.y >= mins.y and finalPosition.y <= maxs.y
            and finalPosition.z >= mins.z and finalPosition.z <= maxs.z
        if (not insideZone) then
            return nil
        end

        local hullCenter = finalPosition + centerOffset
        -- Keep rotated vehicle bounds for obstacle detection.
        if (not DVehicles.FindBlocked(hullCenter, vehicle, half, clearance)) then
            return finalPosition
        end
    end

    local mode = location.spawnMode or 'random'
    if (mode == 'center') then
        local center = _tryPosition((mins + maxs) * 0.5)
        if center then
            return center
        end
        return nil, 'occupied'
    end

    if (mode == 'points' and _istable(location.spawnPoints) and #location.spawnPoints > 0) then
        local points = location.spawnPoints
        local count = #points
        local first = _mathrandom(1, count)
        -- Randomized starting index avoids mutating the saved spawnPoints
        -- table while checking every configured point at most once.
        for offset = 0, count - 1 do
            local index = ((first + offset - 1) % count) + 1
            local position = _tryPosition(points[index])
            if position then
                return position
            end
        end

        return nil, 'occupied'
    end

    local attempts = _mathmax(1, _mathmin(_tonumber(DTravel.GetConfig('SpawnAttempts', 25)) or 25, 100))
    for _ = 1, attempts do
        local position = _tryPosition(_Vector(_mathRand(mins.x, maxs.x), _mathRand(mins.y, maxs.y), _mathRand(mins.z, maxs.z)))
        if position then
            return position
        end
    end

    -- Preserve the previous final center fallback after random attempts.
    local center = _tryPosition((mins + maxs) * 0.5)
    if center then
        return center
    end

    return nil, 'occupied'
end

function DVehicles.GetSpawnAngles(location, vehicle)
    local configured = location.spawnAngles or angle_zero
    local base = _Angle(configured.p or 0, configured.y or 0, configured.r or 0)
    return base
end

function DVehicles.Teleport(ent, position, angles)
    if (not _IsValid(ent) or not _isvector(position)) then
        return false
    end

    local preserveVelocity = DTravel.GetConfig('PreserveVelocity', false) == true
    local phys = ent:GetPhysicsObject()
    local hasPhysics = _IsValid(phys)
    local linearVelocity
    local angularVelocity

    -- Capture motion before changing the transform. PhysObj velocity is the
    -- authoritative source for physics-driven aircraft; scripted entities
    -- without a valid physics object use Entity:GetVelocity instead.
    if preserveVelocity then
        if hasPhysics then
            linearVelocity = phys:GetVelocity()
            if _isfunction(phys.GetAngleVelocity) then
                angularVelocity = phys:GetAngleVelocity()
            end
        else
            linearVelocity = ent:GetVelocity()
        end
    end

    ent:SetPos(position)
    if _isangle(angles) then
        ent:SetAngles(angles)
    end

    if hasPhysics then
        if preserveVelocity then
            if _isvector(linearVelocity) then
                phys:SetVelocity(linearVelocity)
            end
            if (_isvector(angularVelocity) and _isfunction(phys.SetAngleVelocity)) then
                phys:SetAngleVelocity(angularVelocity)
            end
        else
            phys:SetVelocity(vector_origin)
            if _isfunction(phys.SetAngleVelocity) then
                phys:SetAngleVelocity(vector_origin)
            end
        end
        phys:Wake()
    elseif preserveVelocity and _isvector(linearVelocity) then
        -- Entity:SetVelocity adds a delta rather than assigning an absolute
        -- velocity, so compensate for the current velocity after teleport.
        ent:SetVelocity(linearVelocity - ent:GetVelocity())
    elseif not preserveVelocity then
        ent:SetVelocity(-ent:GetVelocity())
    end

    return true
end
