/***
 *   @addon         DDI-Travel
 *   @component     Hyperspace and destination entities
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
 *                  Implements map-independent trigger-volume behavior for
 *                  hyperspace entry and exit, vehicle/driver resolution, and
 *                  planet-state synchronization.
 */



local DBase = DanLib.Func
local DHook = DanLib.Hook
local DTravel = DDI.Travel

local _IsValid = IsValid
local _tostring = tostring
local _stringlower = string.lower
local _stringformat = string.format
local _pairs = pairs
local _ipairs = ipairs
local _tonumber = tonumber

local function _clean(value)
    return _tostring(value or ''):Trim()
end

local function _vehicleFromEntity(ent)
    if (not _IsValid(ent) or not DTravel or not DTravel.Vehicles) then
        return nil
    end

    if DTravel.Vehicles.IsVehicle(ent) then
        return ent
    end

    -- Some vehicle bases route touch events through a parent entity.
    local parent = ent:GetParent()
    if (_IsValid(parent) and DTravel.Vehicles.IsVehicle(parent)) then
        return parent
    end

    return nil
end

local function _getDriver(vehicle)
    if (not _IsValid(vehicle) or not DTravel or not DTravel.Vehicles) then
        return nil
    end
    local driver = DTravel.Vehicles.GetDriver(vehicle)
    return _IsValid(driver) and driver:IsPlayer() and driver or nil
end

-- Entity:IsTouching is not available on all LVS/LFS bases. Use world-space
-- AABB intersection instead; this works for ordinary scripted brush entities.
local function _entitiesOverlap(first, second)
    if (not _IsValid(first) or not _IsValid(second)) then
        return false
    end

    local firstMin, firstMax = first:WorldSpaceAABB()
    local secondMin, secondMax = second:WorldSpaceAABB()
    return firstMin.x <= secondMax.x and firstMax.x >= secondMin.x and firstMin.y <= secondMax.y and firstMax.y >= secondMin.y and firstMin.z <= secondMax.z and firstMax.z >= secondMin.z
end

local function _refreshDriverPlanet(driver)
    if (not _IsValid(driver)) then
        return
    end

    local active = driver.DDITravelHyperspaceBrushes
    local nextPlanet
    local selectedEntityIndex = math.huge

    if active then
        for brush, planet in _pairs(active) do
            if (_IsValid(brush) and planet ~= '') then
                -- pairs() has no stable iteration order. If multiple
                -- hyperspace volumes overlap, choose the lowest EntIndex so
                -- the active destination is deterministic for this overlap.
                local entityIndex = brush:EntIndex()
                if (entityIndex < selectedEntityIndex) then
                    selectedEntityIndex = entityIndex
                    nextPlanet = planet
                end
            else
                active[brush] = nil
            end
        end
    end

    local previous = _tostring(driver.DDITravelCurrentZone or '')
    local nextValue = _tostring(nextPlanet or '')
    if (previous == nextValue and ((nextValue == '' and not driver.DDITravelHyperspaceMenuOpen) or (nextValue ~= '' and driver.DDITravelHyperspaceMenuOpen))) then
        return
    end

    driver.DDITravelCurrentZone = nextPlanet

    if (nextValue ~= '') then
        driver.DDITravelHyperspaceMenuOpen = true
        DTravel.Network.OpenLocationList(driver, nextValue)
    elseif driver.DDITravelHyperspaceMenuOpen and DTravel.GetConfig('HyperspaceCloseOnLeave', true) ~= false then
        driver.DDITravelHyperspaceMenuOpen = nil
        DTravel.Network.CloseLocationList(driver)
    end
end

local function _resolvePlanet(self)
    local planet = _clean(self:GetPlanet())
    if (planet ~= '') then
        return planet
    end

    -- Accept common Hammer key names. This lets existing maps use their own
    -- naming convention without requiring a custom compiled entity key.
    local name = _clean(self.DDITravelTargetName)
    if (name ~= '') then
        return name
    end

    local mapID = _clean(self.DDITravelHammerID)
    if (mapID == '' and self.MapCreationID) then
        mapID = _tostring(self:MapCreationID() or '')
    end

    if (mapID == '' or mapID == '0') then
        mapID = _tostring(self:EntIndex())
    end

    -- Stable fallback for BSP entities that contain no Planet key.
    -- Admins can use this exact value in the destination's Planet ID field.
    return _stringlower(game.GetMap() or 'map') .. '_' .. mapID
end

-- Dynamic destination volume used by the location editor.
local TRAVEL_BRUSH = DBase.CreateEntity('travel_brush')
TRAVEL_BRUSH:SetType('brush')
TRAVEL_BRUSH:SetBase('base_brush')
TRAVEL_BRUSH:SetPrintName(DBase:L('#travel.entity.zone'))
TRAVEL_BRUSH:SetCategory('[DDI] Travel')
TRAVEL_BRUSH:AddNetworkVar('String', 0, 'TravelLocationID')

TRAVEL_BRUSH:OnServerInitialize(function(self)
    self:SetSolid(SOLID_BBOX)
    self:SetTrigger(true)
    self:SetCollisionGroup(COLLISION_GROUP_NONE)
end)

TRAVEL_BRUSH:AddMethod('StartTouch', function(self, other)
    local vehicle = _vehicleFromEntity(other)
    if (not _IsValid(vehicle) or not DTravel.Zones) then
        return
    end
    DTravel.Zones.OnEnter(self, vehicle)
end)

TRAVEL_BRUSH:AddMethod('EndTouch', function(self, other)
    local vehicle = _vehicleFromEntity(other)
    if (not _IsValid(vehicle) or not DTravel.Zones) then
        return
    end
    DTravel.Zones.OnLeave(self, vehicle)
end)
TRAVEL_BRUSH:Register()


-- Map-authored hyperspace boundary. It is intentionally independent from the
-- sky texture and from world height: entering this volume opens the destination
-- list; leaving the last active volume closes it.
local HYPERSPACE = DBase.CreateEntity('trigger_hyperspace')
HYPERSPACE:SetType('brush')
HYPERSPACE:SetBase('base_brush')
HYPERSPACE:SetPrintName(DBase:L('#travel.entity.hyperspace'))
HYPERSPACE:SetCategory('[DDI] Travel')
HYPERSPACE:AddNetworkVar('String', 0, 'Planet')

DTravel.HyperspaceTriggers = DTravel.HyperspaceTriggers or { }

HYPERSPACE:OnServerInitialize(function(self)
    self:SetSolid(SOLID_BBOX)
    self:SetTrigger(true)
    self:SetCollisionGroup(COLLISION_GROUP_NONE)

    local planet = _resolvePlanet(self)
    self:SetPlanet(planet)
    DTravel.HyperspaceTriggers[self] = true

end)

HYPERSPACE:AddMethod('KeyValue', function(self, key, value)
    key = _stringlower(_tostring(key or ''))
    value = _clean(value)

    if (key == 'planet' or key == 'planetid' or key == 'planet_id') then
        self:SetPlanet(value)
    elseif (key == 'targetname' or key == 'name') then
        self.DDITravelTargetName = value
    elseif (key == 'hammerid') then
        self.DDITravelHammerID = value
    end
end)

HYPERSPACE:AddMethod('OnRemove', function(self)
    if DTravel.HyperspaceTriggers then
        DTravel.HyperspaceTriggers[self] = nil
    end

    -- Remove stale references from pilots if a map cleanup removes the brush.
    for _, pPlayer in _ipairs(player.GetAll()) do
        local active = pPlayer.DDITravelHyperspaceBrushes
        if (active and active[self]) then
            active[self] = nil
            _refreshDriverPlanet(pPlayer)
        end
    end
end)

-- Keep the original admin-facing diagnostic and its DanLib message format.
-- It reports the exact Planet/targetname/class values read from the map entity.
local function _debugHyperspaceBrush(pPlayer, brush)
    if (not _IsValid(pPlayer) or not pPlayer:IsPlayer() or not DTravel.GetConfig('HyperspaceDebug', false) or not pPlayer:IsAdmin()) then
        return
    end

    local locationName = _tostring(brush:GetPlanet() or '')
    local targetName = brush.GetName and _tostring(brush:GetName() or '') or ''
    local message = '[DDI-Travel] Hyperspace brush detected: Planet="' .. locationName .. '", targetname="' .. targetName .. '", class="' .. _tostring(brush:GetClass()) .. '".'
    DBase:SendDebugMessage(pPlayer, message)
end

local function _enterHyperspace(self, vehicle)
    if (DTravel.GetConfig('HyperspaceEnabled', true) == false) then
        return
    end

    local driver = _getDriver(vehicle)
    if (not _IsValid(driver)) then
        return
    end

    local planet = _resolvePlanet(self)
    if (planet == '') then
        return
    end

    driver.DDITravelHyperspaceBrushes = driver.DDITravelHyperspaceBrushes or { }
    driver.DDITravelHyperspaceBrushes[self] = planet
    _refreshDriverPlanet(driver)
    _debugHyperspaceBrush(driver, self)
end

local function _leaveHyperspace(self, vehicle)
    local driver = _getDriver(vehicle)
    if (not _IsValid(driver)) then
        return
    end

    local active = driver.DDITravelHyperspaceBrushes
    if active then
        active[self] = nil
    end

    _refreshDriverPlanet(driver)
end

HYPERSPACE:AddMethod('StartTouch', function(self, other)
    local vehicle = _vehicleFromEntity(other)
    if (not _IsValid(vehicle)) then
        -- Keep the old admin diagnostic when a player physically touches the
        -- trigger, but do not treat a player as a hyperspace-capable vehicle.
        if (_IsValid(other) and other:IsPlayer()) then
            _debugHyperspaceBrush(other, self)
        end
        return
    end

    _enterHyperspace(self, vehicle)
end)

HYPERSPACE:AddMethod('EndTouch', function(self, other)
    local vehicle = _vehicleFromEntity(other)
    if _IsValid(vehicle) then
        _leaveHyperspace(self, vehicle)
    end
end)

HYPERSPACE:Register()

if SERVER then
    -- If a pilot enters a vehicle while it is already inside a trigger, the
    -- vehicle will not emit another StartTouch. Reconcile active overlaps.
    DHook:Add('PlayerEnteredVehicle', 'DDI.Travel.HyperspaceVehicleEntered', function(pPlayer, vehicle)
        if (not _IsValid(pPlayer)) then
            return
        end

        local craft = DTravel.Vehicles.GetPlayerVehicle(pPlayer)
        if (not _IsValid(craft)) then
            craft = _vehicleFromEntity(vehicle)
        end

        if (not _IsValid(craft)) then
            return
        end

        for brush in _pairs(DTravel.HyperspaceTriggers or { }) do
            if (_IsValid(brush) and _entitiesOverlap(craft, brush)) then
                _enterHyperspace(brush, craft)
            end
        end
    end)

    DHook:Add('PlayerLeaveVehicle', 'DDI.Travel.HyperspaceVehicleLeft', function(pPlayer, vehicle)
        if (not _IsValid(pPlayer)) then
            return
        end

        -- The vehicle may still overlap the trigger, but this player is no
        -- longer its pilot. Clear only this player's menu/context.
        pPlayer.DDITravelHyperspaceBrushes = nil
        pPlayer.DDITravelCurrentZone = nil
        if (pPlayer.DDITravelHyperspaceMenuOpen and DTravel.GetConfig('HyperspaceCloseOnLeave', true) ~= false) then
            pPlayer.DDITravelHyperspaceMenuOpen = nil
            DTravel.Network.CloseLocationList(pPlayer)
        end
    end)

    DHook:Add('DDITravel.StorageLoaded', 'DDI.Travel.RefreshHyperspaceLists', function()
        timer.Simple(0, function()
            for _, pPlayer in _ipairs(player.GetAll()) do
                if pPlayer.DDITravelHyperspaceMenuOpen then
                    local currentPlanet = _tostring(pPlayer.DDITravelCurrentZone or '')
                    if (currentPlanet ~= '') then
                        DTravel.Network.OpenLocationList(pPlayer, currentPlanet)
                    end
                end
            end
        end)
    end)
end
