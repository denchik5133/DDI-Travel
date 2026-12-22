/***
 *   @addon         DDI-Travel
 *   @component     Travel trigger zones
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
 *                  Creates and removes destination trigger entities,
 *                  restores zones after map cleanup, and coordinates
 *                  enter/leave travel behavior.
 */



local DHook = DanLib.Hook
local DTimer = DanLib.Timer

local DTravel = DDI.Travel
local DZones = { }
DTravel.Zones = DZones

DZones.Entities = DZones.Entities or { }
local DEntities = DZones.Entities

local _IsValid = IsValid
local _Vector = Vector
local _pairs = pairs
local _mathmin = math.min
local _mathmax = math.max
local _tostring = tostring

local function _centerAndBounds(a, b)
    local mins = _Vector(_mathmin(a.x, b.x), _mathmin(a.y, b.y), _mathmin(a.z, b.z))
    local maxs = _Vector(_mathmax(a.x, b.x), _mathmax(a.y, b.y), _mathmax(a.z, b.z))
    local center = (mins + maxs) * 0.5
    return center, mins - center, maxs - center
end

function DZones.RemoveOne(id)
    local ent = DEntities[_tostring(id)]
    if _IsValid(ent) then
        ent:Remove()
    end
    DEntities[_tostring(id)] = nil
end

function DZones.SpawnOne(id)
    id = _tostring(id)
    DZones.RemoveOne(id)

    local data = DTravel.Locations[id]
    if (not data or data.enabled == false) then
        return
    end

    local center, mins, maxs = _centerAndBounds(data.boundA, data.boundB)
    local ent = ents.Create('travel_brush')
    if (not _IsValid(ent)) then
        return
    end

    ent:SetPos(center)
    ent:SetTravelLocationID(id)
    ent:SetCollisionBounds(mins, maxs)
    ent:Spawn()
    ent:Activate()
    DEntities[id] = ent
end

function DZones.SpawnAll()
    for id in _pairs(DTravel.Locations or { }) do
        DZones.SpawnOne(id)
    end
end

function DZones.OnEnter(ent, vehicle)
    local driver = DTravel.Vehicles.GetDriver(vehicle)
    if (not _IsValid(driver)) then
        return
    end

    -- Destination brushes are spawn volumes, not planet-identification
    -- triggers. The planet context is supplied by trigger_hyperspace.
end

function DZones.OnLeave(ent, vehicle)
    local driver = DTravel.Vehicles.GetDriver(vehicle)
    if (not _IsValid(driver)) then
        return
    end

    -- Leaving a destination spawn volume must not erase the pilot's
    -- current-planet context; only trigger_hyperspace owns that state.
end

DHook:Add('PostCleanupMap', 'DDI.Travel.RestoreZones', function()
    DTimer:Simple(nil, function()
        if DTravel.Zones then
            DZones.SpawnAll()
        end
    end)
end)
