/***
 *   @addon         DDI-Travel
 *   @component     Network handlers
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
 *                  Handles client requests for destination lists, administration,
 *                  zone-tool data, and travel actions; enforces permissions
 *                  and per-player request throttling.
 *
 *   @functions
 *                  DDI.Travel.Network.OpenLocationList(player, currentID)
 *                  DDI.Travel.Network.CloseLocationList(player)
 *                  DDI.Travel.Network.OpenAdmin(player)
 *                  DDI.Travel.Network.RefreshAdmin(player) — if invoked by the registered server flow.
 */



local DBase = DanLib.Func
local DHook = DanLib.Hook
local DNet = DanLib.Net
local DTimer = DanLib.Timer
local DPermissions = DanLib.Permissions
local DNetworkUtil = DanLib.NetworkUtil

local DTravel = DDI.Travel
local DNetwork = { }
DTravel.Network = DNetwork

local _pairs = pairs
local _SysTime = SysTime
local _setmetatable = setmetatable
local _IsValid = IsValid
local _tostring = tostring
local _istable = istable
local _type = type
local _mathmin = math.min
local _mathmax = math.max
local _isvector = isvector
local _mathrandom = math.random
local _stringlower = string.lower

-- Per-player request throttling. Weak keys let disconnected players be
-- collected without a separate cleanup hook.
local requestTimes = _setmetatable({ }, {
    __mode = 'k'
})

local function _allowRequest(pPlayer, action, interval)
    if (not _IsValid(pPlayer)) then
        return false
    end

    local now = _SysTime()
    local playerTimes = requestTimes[pPlayer]
    if (not playerTimes) then
        playerTimes = { }
        requestTimes[pPlayer] = playerTimes
    end

    local previous = playerTimes[action]
    if (previous and now - previous < interval) then
        return false
    end

    playerTimes[action] = now
    return true
end

-- Tool zone data is identical for every authorized client. Keep one shared
-- snapshot and rebuild it only when the location collection changes.
local toolZonesSnapshot

local function _invalidateToolZones()
    toolZonesSnapshot = nil
end

local function _canEdit(pPlayer)
    return _IsValid(pPlayer) and DPermissions:Check(pPlayer, 'DDITravel.Edit')
end

local function _notify(pPlayer, titleKey, messageKey, kind, message)
    if (not _IsValid(pPlayer)) then
        return
    end
    kind = _tostring(kind or 'ERROR')

    -- Location creation can spawn brush entities. FPP may start its own net
    -- message from the entity-created hook, so send DanLib notifications on
    -- the next tick rather than replacing an in-progress net.Start().
    DTimer:Simple(nil, function()
        if (not _IsValid(pPlayer)) then
            return
        end
        DBase:CreatePopupNotifi(pPlayer, DBase:L(titleKey or '#travel.notify.title'), DBase:L(messageKey or '', message), kind, 5)
    end)
end

function DNetwork.OpenLocationList(pPlayer, currentID)
    DNet:Open('DDITravel.OpenLocations')
        :Tbl(DTravel.LocationService.GetPublicList(currentID))
        :Str(_tostring(currentID or ''))
        :Send(pPlayer)
end

function DNetwork.CloseLocationList(pPlayer)
    if (not _IsValid(pPlayer)) then
        return
    end

    DNet:Open('DDITravel.CloseLocations')
        :Send(pPlayer)
end

local function _sendToolZones(pPlayer)
    if (not _IsValid(pPlayer)) then
        return
    end

    if (not toolZonesSnapshot) then
        local zones = { }
        for id, location in _pairs(DTravel.Locations or { }) do
            zones[id] = {
                id = location.id or id,
                name = location.name or id,
                planet = location.planet or '',
                boundA = location.boundA,
                boundB = location.boundB,
                enabled = location.enabled ~= false,
                spawnMode = location.spawnMode or 'random',
                spawnPoints = location.spawnPoints or { },
                spawnAngles = location.spawnAngles or angle_zero,
                spawnClearance = location.spawnClearance or 24
            }
        end
        toolZonesSnapshot = zones
    end

    DNet:Open('DDITravel.ToolZones')
        :Tbl(toolZonesSnapshot)
        :Send(pPlayer)
end

-- Keep the snapshot valid across all normal location lifecycle operations,
-- including storage reloads and legacy imports.
DHook:Add('DDITravel.LocationCreated', 'DDITravel.InvalidateToolZonesCreated', _invalidateToolZones)
DHook:Add('DDITravel.LocationUpdated', 'DDITravel.InvalidateToolZonesUpdated', _invalidateToolZones)
DHook:Add('DDITravel.LocationDeleted', 'DDITravel.InvalidateToolZonesDeleted', _invalidateToolZones)
DHook:Add('DDITravel.StorageLoaded', 'DDITravel.InvalidateToolZonesStorage', _invalidateToolZones)

function DNetwork.OpenAdmin(pPlayer)
    if (not _canEdit(pPlayer)) then
        return
    end

    DNet:Open('DDITravel.AdminOpen')
        :Tbl(DTravel.Locations or { })
        :Send(pPlayer)
    _sendToolZones(pPlayer)
end

local function _refreshAdmin(pPlayer)
    if (not _IsValid(pPlayer)) then
        return
    end

    DTimer:Simple(nil, function()
        if _IsValid(pPlayer) then
            DNetwork.OpenAdmin(pPlayer)
        end
    end)
end

DNet:On('DDITravel.RequestList', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'request_list', 0.75)) then
        return
    end
    DNetwork.OpenLocationList(pPlayer, pPlayer.DDITravelCurrentZone)
end)

DNet:On('DDITravel.AdminRequest', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'admin_request', 1)) then
        return
    end
    DNetwork.OpenAdmin(pPlayer)
end)

DNet:On('DDITravel.ToolOpen', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'tool_open', 1)) then
        return
    end

    if (not _IsValid(pPlayer) or not DPermissions:Check(pPlayer, 'DDITravel.Tool')) then
        return
    end

    -- OpenAdmin also synchronizes the tool zones. Avoid sending the same
    -- snapshot twice when the player has both tool and edit permissions.
    if _canEdit(pPlayer) then
        DNetwork.OpenAdmin(pPlayer)
    else
        _sendToolZones(pPlayer)
    end

    DTimer:Simple(0.35, function()
        if (not _IsValid(pPlayer)) then
            return
        end

        local activeWeapon = pPlayer:GetActiveWeapon()
        if (_IsValid(activeWeapon) and activeWeapon:GetClass() == 'ddi_travel_tool' and DPermissions:Check(pPlayer, 'DDITravel.Tool')) then
            _sendToolZones(pPlayer)
        end
    end)
end)

DHook:Add('PlayerSwitchWeapon', 'DDITravel.ToolEquipSync', function(pPlayer, oldWeapon, newWeapon)
    if (not _IsValid(pPlayer) or not _IsValid(newWeapon) or newWeapon:GetClass() ~= 'ddi_travel_tool') then
        return
    end

    DTimer:Simple(0.1, function()
        if (not _IsValid(pPlayer)) then
            return
        end

        local activeWeapon = pPlayer:GetActiveWeapon()
        if (_IsValid(activeWeapon) and activeWeapon:GetClass() == 'ddi_travel_tool' and DPermissions:Check(pPlayer, 'DDITravel.Tool')) then
            _sendToolZones(pPlayer)
        end
    end)
end)

DNet:On('DDITravel.ToolZonesRequest', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'tool_zones', 0.75)) then
        return
    end

    if (not _IsValid(pPlayer) or not DPermissions:Check(pPlayer, 'DDITravel.Tool')) then
        return
    end

    local activeWeapon = pPlayer:GetActiveWeapon()
    if (_IsValid(activeWeapon) and activeWeapon:GetClass() == 'ddi_travel_tool') then
        _sendToolZones(pPlayer)
    end
end)

DNet:On('DDITravel.ToolCreate', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'tool_create', 1)) then
        return
    end

    if (not _IsValid(pPlayer) or not DPermissions:Check(pPlayer, 'DDITravel.Tool')) then
        return _notify(pPlayer, '#travel.notify.access_title', '#travel.notify.tool_access_denied')
    end

    local activeWeapon = pPlayer:GetActiveWeapon()
    if (not _IsValid(activeWeapon) or activeWeapon:GetClass() ~= 'ddi_travel_tool') then
        return
    end

    local pointA = DNet:Vec()
    local pointB = DNet:Vec()
    if (not _isvector(pointA) or not _isvector(pointB)) then
        return
    end

    local minX, maxX = _mathmin(pointA.x, pointB.x), _mathmax(pointA.x, pointB.x)
    local minY, maxY = _mathmin(pointA.y, pointB.y), _mathmax(pointA.y, pointB.y)
    local minZ, maxZ = _mathmin(pointA.z, pointB.z), _mathmax(pointA.z, pointB.z)
    if (maxX - minX) < 32 or (maxY - minY) < 32 or (maxZ - minZ) < 32 then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.zone_min_size')
    end

    -- Generate an ID on the server, but do not save anything yet. The user
    -- must complete the DanLib editor and explicitly confirm creation.
    local id
    repeat
        id = 'zone_' .. DNetworkUtil:CRC(game.GetMap() .. ':' .. _tostring(_SysTime()) .. ':' .. _tostring(_mathrandom(1, 2147483647)))
    until not DTravel.Locations[id]

    local draft = {
        id = id,
        name = 'New zone',
        model = '',
        description = '',
        boundA = pointA,
        boundB = pointB
    }

    DTimer:Simple(nil, function()
        if (not _IsValid(pPlayer)) then
            return
        end

        DNet:Open('DDITravel.ToolDraft')
            :Tbl(draft)
            :Send(pPlayer)
    end)
    DHook:Run('DDITravel.ZoneToolDraftCreated', pPlayer, draft)
end)

DNet:On('DDITravel.Create', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'location_create', 0.5)) then
        return
    end

    if (not _canEdit(pPlayer)) then
        return _notify(pPlayer, '#travel.notify.access_title', '#travel.notify.access_denied')
    end

    local data = DNet:Tbl()
    local ok, result = DTravel.LocationService.Create(data, function(success, value)
        if (not success) then
            return _notify(pPlayer, '#travel.notify.title', '#travel.notify.create_failed', nil, _tostring(value))
        end
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.create_success', 'CONFIRM', _tostring(value.name or value.id))
        _refreshAdmin(pPlayer)
    end)

    if (not ok) then
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.create_failed', nil, _tostring(result))
    end
end)

DNet:On('DDITravel.Update', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'location_update', 0.5)) then
        return
    end

    if (not _canEdit(pPlayer)) then
        return _notify(pPlayer, '#travel.notify.access_title', '#travel.notify.access_denied')
    end

    local data = DNet:Tbl()
    local ok, result = DTravel.LocationService.Update(data, function(success, value)
        if (not success) then
            return _notify(pPlayer, '#travel.notify.title', '#travel.notify.update_failed', nil, _tostring(value))
        end
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.update_success', 'CONFIRM', _tostring(value.name or value.id))
        _refreshAdmin(pPlayer)
    end)

    if (not ok) then
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.update_failed', nil, _tostring(result))
    end
end)

DNet:On('DDITravel.SetEnabled', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'location_toggle', 0.5)) then
        return
    end

    if (not _canEdit(pPlayer)) then
        return _notify(pPlayer, '#travel.notify.access_title', '#travel.notify.access_denied')
    end

    local data = DNet:Tbl()
    if (not _istable(data) or _type(data.enabled) ~= 'boolean') then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.toggle_failed')
    end

    local ok, result = DTravel.LocationService.SetEnabled(data.id, data.enabled, function(success, value)
        if (not success) then
            return _notify(pPlayer, '#travel.notify.title', '#travel.notify.toggle_failed', nil, _tostring(value))
        end
        _notify(pPlayer, '#travel.notify.title', value.enabled == false and '#travel.notify.disable_success' or '#travel.notify.enable_success', 'CONFIRM', _tostring(value.name or value.id))
        _refreshAdmin(pPlayer)
    end)

    if (not ok) then
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.toggle_failed', nil, _tostring(result))
    end
end)

DNet:On('DDITravel.Delete', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'location_delete', 0.5)) then
        return
    end

    if (not _canEdit(pPlayer)) then
        return _notify(pPlayer, '#travel.notify.access_title', '#travel.notify.access_denied')
    end

    local data = DNet:Tbl()
    local ok, result = DTravel.LocationService.Delete(data and data.id, function(success, value)
        if (not success) then
            return _notify(pPlayer, '#travel.notify.title', '#travel.notify.delete_failed', nil, _tostring(value))
        end
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.delete_success', 'CONFIRM')
        _refreshAdmin(pPlayer)
    end)

    if (not ok) then
        _notify(pPlayer, '#travel.notify.title', '#travel.notify.delete_failed', nil, _tostring(result))
    end
end)

DNet:On('DDITravel.Transport', function(_, pPlayer)
    if (not _allowRequest(pPlayer, 'transport', 3)) then
        return
    end
    
    local targetID = DNet:Str()
    local currentID = _tostring(pPlayer.DDITravelCurrentZone or '')
    if (currentID == '' or targetID == currentID) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.same_zone')
    end

    local target = DTravel.LocationService.Get(targetID)
    if (not target or target.enabled == false) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.destination_missing')
    end

    local targetPlanet = _tostring(target.planet or ''):Trim()
    if (targetPlanet == '') then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.planet_missing')
    end

    if (_stringlower(targetPlanet) == _stringlower(currentID)) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.same_planet')
    end

    local vehicle = DTravel.Vehicles.GetPlayerVehicle(pPlayer)
    if (not _IsValid(vehicle)) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.vehicle_missing')
    end

    local driver = DTravel.Vehicles.GetDriver(vehicle)
    if (driver ~= pPlayer) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.driver_only')
    end

    -- Allow external addons to veto travel after the request has passed
    -- the built-in validation, but before spawn-position work begins.
    if (DHook:Run('DDITravel.PreTransport', pPlayer, vehicle, target) == false) then
        return
    end

    local destination, spawnError = DTravel.Vehicles.FindSpawnPosition(target, vehicle)
    if (not destination) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.spawn_unavailable')
    end

    local spawnAngles = DTravel.Vehicles.GetSpawnAngles(target, vehicle)
    if (not DTravel.Vehicles.Teleport(vehicle, destination, spawnAngles)) then
        return _notify(pPlayer, '#travel.notify.title', '#travel.notify.teleport_failed')
    end

    pPlayer.DDITravelCurrentZone = targetPlanet
    _notify(pPlayer, '#travel.notify.title', '#travel.notify.teleport_success', 'CONFIRM')

    -- Public success event. Keep the legacy event below for compatibility.
    DHook:Run('DDITravel.VehicleTransported', pPlayer, vehicle, target)
end)

DHook:Add('PlayerSay', 'DDITravel.ChatCommand', function(pPlayer, message)
    local command = _tostring(DTravel.GetConfig('ChatCommand', 'travel') or 'travel'):lower()
    local normalized = _tostring(message or ''):lower()
    if (normalized ~= '!' .. command and normalized ~= '/' .. command) then
        return
    end

    if _canEdit(pPlayer) then
        DNetwork.OpenAdmin(pPlayer)
    else
        DNetwork.OpenLocationList(pPlayer, pPlayer.DDITravelCurrentZone)
    end
    return ''
end)
