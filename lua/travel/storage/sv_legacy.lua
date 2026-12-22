/***
 *   @addon         DDI-Travel
 *   @component     Legacy data importer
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
 *                  Imports compatible destination records from the previous
 *                  per-map DATA text file format without modifying the original file.
 */



local DBase = DanLib.Func
local DTable = DanLib.Table
local DFileUtil = DanLib.FileUtil
local DNetworkUtil = DanLib.NetworkUtil

local DTravel = DDI.Travel
DTravel.Legacy = DTravel.Legacy or { }
local DTLegacy = DTravel.Legacy

local _pairs = pairs
local _ostime = os.time
local _Vector = Vector
local _istable = istable
local _tonumber = tonumber
local _tostring = tostring
local _isvector = isvector
local _gameGetMap = game.GetMap
local _ErrorNoHalt = ErrorNoHalt
local _stringlower = string.lower

function DTLegacy.Import()
    local dir = DTravel.DatabaseConfig.LegacyDirectory or 'ddi/travel'
    local map = _stringlower(_gameGetMap() or 'unknown')
    local oldPath = dir .. '/' .. map .. '.txt'
    if (not DFileUtil:Exists(oldPath, 'DATA')) then
        return false
    end

    local raw = DFileUtil:Read(oldPath, 'DATA')
    local decoded = raw and DNetworkUtil:JSONToTable(raw)
    if (not _istable(decoded)) then
        _ErrorNoHalt('[DDI-Travel] Legacy file is invalid; it was left untouched: ' .. oldPath .. '\n')
        return false
    end

    local imported = { }
    for id, value in _pairs(decoded) do
        if _istable(value) and _isvector(value.boundA) and _isvector(value.boundB) then
            imported[_tostring(value.id or id)] = {
                id = _tostring(value.id or id),
                name = _tostring(value.name or id),
                model = _tostring(value.model or ''),
                description = _tostring(value.description or ''),
                boundA = value.boundA,
                boundB = value.boundB,
                enabled = true,
                createdAt = _ostime(),
                updatedAt = _ostime()
            }
        elseif _istable(value) and _istable(value.boundA) and _istable(value.boundB) then
            local a, b = value.boundA, value.boundB
            local va, vb = _Vector(_tonumber(a.x) or 0, _tonumber(a.y) or 0, _tonumber(a.z) or 0), _Vector(_tonumber(b.x) or 0, _tonumber(b.y) or 0, _tonumber(b.z) or 0)
            imported[_tostring(value.id or id)] = {
                id = _tostring(value.id or id), name = _tostring(value.name or id),
                model = _tostring(value.model or ''), description = _tostring(value.description or ''), boundA = va, boundB = vb,
                enabled = true, createdAt = _ostime(), updatedAt = _ostime()
            }
        end
    end

    if DTable:IsEmpty(imported) then
        return false
    end

    DTravel.Locations = imported
    DBase:PrintType('DDI-Travel', 'Imported ' .. DTable:Count(imported) .. ' legacy locations from ' .. oldPath)
    return true
end
