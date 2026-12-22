/***
 *   @addon         DDI-Travel
 *   @component     Persistent storage service
 *   @version       2.0.0
 *   @license       MIT License
 *   @author        DDI Scripts
 *
 *   @contact
 *                  Discord: discord.gg/CND6B5sH3j
 *                  GitHub: https://github.com/denchik5133/DDI-Travel
 *                  Documentation: https://ddi-docs.site/travel
 *
 *   @description   Serializes destination records and loads or saves them through
 *                  JSON, SQLite, or MySQL;manages database initialization, retries,
 *                  and save status.
 *
 *   @functions
 *                  DDI.Travel.Storage.Initialize()
 *                  DDI.Travel.Storage.Load()
 *                  DDI.Travel.Storage.Save(callback)
 *                  DDI.Travel.Storage.Delete(id, callback)
 *                  DDI.Travel.Storage.GetStatus()
 *                  DDI.Travel.Storage.SerializeLocation(location)
 *                  DDI.Travel.Storage.DeserializeLocation(record)
 */



local DTravel = DDI.Travel
local DHook = DanLib.Hook
local DFileUtil = DanLib.FileUtil
local DNetworkUtil = DanLib.NetworkUtil


local Storage = { }
DTravel.Storage = Storage

local _istable = istable
local _Vector = Vector
local _isstring = isstring
local _tostring = tostring
local _isvector = isvector
local _tonumber = tonumber
local _gameGetMap = game.GetMap
local _stringlower = string.lower
local _ErrorNoHalt = ErrorNoHalt
local _ostime = os.time
local _ipairs = ipairs
local _Angle = Angle
local _pairs = pairs
local _next = next
local _type = type

local DatabaseConfig = DTravel.DatabaseConfig or {
    Type = 'json'
}
local Mode = _stringlower(DatabaseConfig.Type or 'json')
local Directory = DatabaseConfig.Directory or 'ddi_travel/maps'
local ConnectionName = DatabaseConfig.ConnectionName or 'DDI-Travel'
local MapsTable = 'DT_Maps'
local LocationsTable = 'DT_Locations'

local connection
local mapID
local backendReady = false
local initialized = false
local loading = false
local loaded = false
local dirty = false
local databaseSyncing = false
local persistedRows = { }
local saveCallbacks = { }
local retryTimer = 'DDI.Travel.StorageRetry.' .. ConnectionName:gsub('[^%w_%-]', '_')
local retryDelay = 5
local retryScheduled = false
local retryAction

-- DDIDB can reconnect a lost MySQL connection, but the storage bootstrap and
-- pending snapshot must be resumed by the addon after that connection returns.
local function _scheduleDatabaseRetry(action)
    if (_type(action) == 'function') then
        retryAction = action
    end

    if (retryScheduled or not retryAction or not connection) then
        return
    end

    retryScheduled = true
    local delay = retryDelay
    retryDelay = math.min(retryDelay * 2, 60)
    timer.Create(retryTimer, delay, 1, function()
        connection:WaitForConnection(function(connected)
            retryScheduled = false
            local nextAction = retryAction
            if (connected) then
                retryAction = nil
                retryDelay = 5
                if (nextAction) then
                    nextAction()
                end
                return
            end

            _scheduleDatabaseRetry(nextAction)
        end, 60)
    end)
end

local function _mapName()
    return _stringlower(_gameGetMap() or 'unknown'):gsub('[^%w_%-]', '_')
end

local function _jsonPath()
    return Directory .. '/' .. _mapName() .. '.json'
end

local function _logError(message)
    _ErrorNoHalt('[DDI-Travel] Storage: ' .. _tostring(message) .. '\n')
end

local function _serializeLocation(location)
    if (not _istable(location) or not _isvector(location.boundA) or not _isvector(location.boundB)) then
        return nil
    end

    local sourcePoints = location.spawnPoints
    local points = { }
    if (_istable(sourcePoints)) then
        for i = 1, #sourcePoints do
            local point = sourcePoints[i]
            if (_isvector(point)) then
                points[#points + 1] = {
                    x = point.x,
                    y = point.y,
                    z = point.z
                }
            end
        end
    end

    local spawnAngles = location.spawnAngles
    local createdAt = _tonumber(location.createdAt)
    local updatedAt = _tonumber(location.updatedAt)
    local now
    if (not createdAt or not updatedAt) then
        now = _ostime()
    end

    return {
        id = _tostring(location.id or ''),
        name = _tostring(location.name or location.id or ''),
        model = _tostring(location.model or ''),
        description = _tostring(location.description or ''),
        planet = _tostring(location.planet or ''),
        spawnMode = _tostring(location.spawnMode or 'random'),
        spawnClearance = _tonumber(location.spawnClearance),
        spawnAngles = {
            p = spawnAngles and spawnAngles.p or 0,
            y = spawnAngles and spawnAngles.y or 0,
            r = spawnAngles and spawnAngles.r or 0
        },
        spawnPoints = points,
        boundA = {
            x = location.boundA.x,
            y = location.boundA.y,
            z = location.boundA.z
        },
        boundB = {
            x = location.boundB.x,
            y = location.boundB.y,
            z = location.boundB.z
        },
        enabled = location.enabled ~= false,
        createdAt = createdAt or now,
        updatedAt = updatedAt or now
    }
end

local function _deserializeLocation(record)
    if (not _istable(record) or not _istable(record.boundA) or not _istable(record.boundB)) then
        return nil
    end

    local a, b = record.boundA, record.boundB
    local ax, ay, az = _tonumber(a.x), _tonumber(a.y), _tonumber(a.z)
    local bx, by, bz = _tonumber(b.x), _tonumber(b.y), _tonumber(b.z)
    if (not ax or not ay or not az or not bx or not by or not bz) then
        return nil
    end

    local id = _tostring(record.id or '')
    if (id == '') then
        return nil
    end

    local spawnClearance = _tonumber(record.spawnClearance)
    if (spawnClearance and (spawnClearance ~= spawnClearance or spawnClearance == math.huge or spawnClearance == -math.huge or spawnClearance < 0 or spawnClearance > 256)) then
        spawnClearance = nil
    end

    return {
        id = id,
        name = _tostring(record.name or id),
        -- Planet ID is deliberately independent from the display name.
        -- Legacy records without it remain empty and must be edited by an administrator.
        planet = _tostring(record.planet or ''),
        model = _tostring(record.model or ''),
        description = _tostring(record.description or ''),
        spawnMode = _tostring(record.spawnMode or 'random'),
        spawnClearance = spawnClearance,
        spawnAngles = _Angle(_tonumber(record.spawnAngles and record.spawnAngles.p) or 0, _tonumber(record.spawnAngles and record.spawnAngles.y) or 0, _tonumber(record.spawnAngles and record.spawnAngles.r) or 0),
        spawnPoints = (function()
            local points = { }
            for _, point in _ipairs(_istable(record.spawnPoints) and record.spawnPoints or { }) do
                if (_istable(point) and _tonumber(point.x) and _tonumber(point.y) and _tonumber(point.z)) then
                    points[#points + 1] = _Vector(_tonumber(point.x), _tonumber(point.y), _tonumber(point.z))
                end
            end
            return points
        end)(),
        boundA = _Vector(ax, ay, az),
        boundB = _Vector(bx, by, bz),
        enabled = record.enabled ~= false,
        createdAt = _tonumber(record.createdAt) or 0,
        updatedAt = _tonumber(record.updatedAt) or 0
    }
end

function Storage.SerializeLocation(location)
    return _serializeLocation(location)
end

function Storage.DeserializeLocation(record)
    return _deserializeLocation(record)
end

local function _snapshot()
    local result = {
        schemaVersion = 2,
        map = _mapName(),
        updatedAt = _ostime(),
        locations = { }
    }

    for id, location in _pairs(DTravel.Locations or { }) do
        local record = _serializeLocation(location)
        if record then
            result.locations[_tostring(id)] = record
        end
    end
    return result
end

local function _saveJSON()
    local encoded = DNetworkUtil:TableToJSON(_snapshot(), true)
    if (not encoded) then
        _logError('JSON encode failed; existing data was preserved.')
        return false
    end

    -- Validate the payload before touching disk. This also distinguishes a
    -- serialization problem from a failed DATA write/readback.
    local preflight = DNetworkUtil:JSONToTable(encoded)
    if (not _istable(preflight) or not _istable(preflight.locations)) then
        _logError('JSON preflight verification failed; existing data was preserved.')
        return false
    end

    local target = _jsonPath()
    local temporary = target .. '.tmp.json'
    DFileUtil:CreateDir(Directory)
    DFileUtil:Write(temporary, encoded)

    local written = DFileUtil:Read(temporary, 'DATA')
    if (not _isstring(written) or written == '' or written ~= encoded) then
        _logError('temporary JSON file does not match the requested payload (' .. temporary .. '); existing data was preserved.')
        DFileUtil:Delete(temporary)
        return false
    end

    local decoded = DNetworkUtil:JSONToTable(written)
    if (not _istable(decoded) or not _istable(decoded.locations)) then
        _logError('temporary JSON readback is not a valid location document (' .. temporary .. '); existing data was preserved.')
        DFileUtil:Delete(temporary)
        return false
    end

    DFileUtil:Write(target, written)
    local finalRead = DFileUtil:Read(target, 'DATA')
    local finalDecoded = finalRead and DNetworkUtil:JSONToTable(finalRead)
    if (not _isstring(finalRead) or finalRead ~= written or not _istable(finalDecoded) or not _istable(finalDecoded.locations)) then
        _logError('final JSON readback does not match the requested payload (' .. target .. '); check DATA filesystem permissions.')
        DFileUtil:Delete(temporary)
        return false
    end

    DFileUtil:Delete(temporary)
    return true
end

local function _replaceLocationsInPlace(source)
    DTravel.Locations = DTravel.Locations or { }
    local target = DTravel.Locations

    for id in _pairs(target) do
        target[id] = nil
    end

    for id, location in _pairs(source or { }) do
        target[id] = location
    end

    return target
end

local function _loadJSON()
    local target = _jsonPath()
    if (not DFileUtil:Exists(target, 'DATA')) then
        return false, 'missing'
    end

    local raw = DFileUtil:Read(target, 'DATA')
    local decoded = raw and DNetworkUtil:JSONToTable(raw)
    if (not _istable(decoded) or not _istable(decoded.locations)) then
        return false, 'invalid'
    end

    local locations = { }
    for id, record in _pairs(decoded.locations) do
        local location = _deserializeLocation(record)
        if location then
            locations[_tostring(id)] = location
        end
    end
    _replaceLocationsInPlace(locations)
    return true
end

local function _loadDatabaseRows()
    if (not connection or not mapID) then
        return
    end

    loading = true
    connection:Select(LocationsTable, { 'LocationID', 'Data' }, 'MapID = ?', { mapID }, 'LocationID ASC', nil, function(result)
        local locations = { }
        local rows = result and result.results or { }
        persistedRows = { }
        for _, row in _ipairs(rows) do
            if (row and row.LocationID and row.Data) then
                local id = _tostring(row.LocationID)
                local decoded = _istable(row.Data) and row.Data or DNetworkUtil:JSONToTable(row.Data)
                local location = _deserializeLocation(decoded)
                if location then
                    locations[id] = location
                end
                -- Keep even invalid legacy rows in the cache so the next
                -- synchronization can remove them instead of inserting a duplicate.
                persistedRows[id] = _istable(row.Data) and DNetworkUtil:TableToJSON(row.Data) or _tostring(row.Data)
            end
        end

        _replaceLocationsInPlace(locations)
        loading = false
        loaded = true
        backendReady = true

        if (not _next(DTravel.Locations) and DTravel.Legacy and DTravel.Legacy.Import) then
            if DTravel.Legacy.Import() then
                dirty = true
            end
        end

        if (DTravel.Zones and DTravel.Zones.SpawnAll) then
            DTravel.Zones.SpawnAll()
        end

        DHook:Run('DDITravel.StorageLoaded', DTravel.Locations)

        if dirty then
            dirty = false Storage.Save()
        end
    end, function(err)
        loading = false
        _logError('database read failed: ' .. _tostring(err or 'unknown error'))
        if (connection and not connection:IsConnected()) then
            _scheduleDatabaseRetry(_loadDatabaseRows)
        end
    end)
end

local function _resolveMap()
    connection:Select(MapsTable, { 'ID' }, 'Map = ?', { _gameGetMap() }, nil, 1, function(result)
        local row = result and result.results and result.results[1]
        if (row and row.ID) then
            mapID = _tonumber(row.ID)
            _loadDatabaseRows()
            return
        end

        connection:Insert(MapsTable, {
            Map = _gameGetMap()
        }, function(insertResult)
            mapID = _tonumber(insertResult and insertResult.lastID)
            if (not mapID or mapID <= 0) then
                -- Some drivers omit lastID; resolve the row again instead of guessing.
                _resolveMap()
                return
            end
            _loadDatabaseRows()
        end, function(err)
            _logError('could not register current map: ' .. _tostring(err or 'unknown error'))
            if (connection and not connection:IsConnected()) then
                _scheduleDatabaseRetry(_resolveMap)
            end
        end)
    end, function(err)
        _logError('could not resolve current map: ' .. _tostring(err or 'unknown error'))
        if (connection and not connection:IsConnected()) then
            _scheduleDatabaseRetry(_resolveMap)
        end
    end)
end

local function _setupTables()
    connection:CreateTable(MapsTable, 'ID INTEGER PRIMARY KEY AUTO_INCREMENT, Map TEXT', function(ok)
        if (not ok) then
            _logError('could not create or verify the maps table.')
            if (connection and not connection:IsConnected()) then
                _scheduleDatabaseRetry(_setupTables)
            end
            return
        end
        connection:CreateTable(LocationsTable, 'ID INTEGER PRIMARY KEY AUTO_INCREMENT, MapID INTEGER, LocationID TEXT, Data TEXT', function(locationsOK)
            if (locationsOK) then
                _resolveMap()
            else
                _logError('could not create or verify the locations table.')
                if (connection and not connection:IsConnected()) then
                    _scheduleDatabaseRetry(_setupTables)
                end
            end
        end)
    end)
end

local function _startDatabase()
    if (not DDIDB) then
        _logError('DDIDB is unavailable; install/enable the DDIDB module or select JSON storage.')
        return
    end

    local db = DatabaseConfig.DDIDB or { }
    local mysql = Mode == 'mysql'
    local options
    if mysql then
        options = {
            Enable = true,
            Host = db.Host or 'localhost',
            Port = _tonumber(db.Port) or 3306,
            User = db.User or 'root',
            Password = db.Password or '',
            Database = db.Database or 'gmod',
            Debug = db.Debug == true,
            FallbackToSQLite = false
        }
    else
        options = {
            Enable = false,
            Debug = db.Debug == true
        }
    end

    if (DatabaseConfig.UseExistingConnection == true) then
        connection = DDIDB:GetConnection(ConnectionName)
        if (not connection) then
            _logError('configured existing DDIDB connection is unavailable: ' .. _tostring(ConnectionName))
            return
        end
    else
        connection = DDIDB:GetConnection(ConnectionName)
        if (not connection) then
            connection = DDIDB:Connect(ConnectionName, options)
        end
    end

    if (not connection) then
        _logError('DDIDB did not return a connection.')
        return
    end

    if (connection:IsMySQL() ~= mysql) then
        _logError('the existing named DDIDB connection uses a different backend than configured.')
        return
    end

    connection:WaitForConnection(function(connected)
        if (not connected) then
            _logError('database connection timed out or failed; waiting to retry storage initialization.')
            _scheduleDatabaseRetry(_setupTables)
            return
        end
        if (connection:IsMySQL() ~= mysql) then
            _logError('connected backend does not match configured storage type.')
            return
        end
        _setupTables()
    end, 60)
end

local function _notifySaveCallbacks(success, err)
    local callbacks = saveCallbacks
    saveCallbacks = { }

    for _, callback in _ipairs(callbacks) do
        if (_type(callback) == 'function') then
            local ok, callbackError = pcall(callback, success, err)
            if (not ok) then
                _logError('save callback failed: ' .. _tostring(callbackError))
            end
        end
    end
end

local function _persistDatabase(callback)
    if (_type(callback) == 'function') then
        saveCallbacks[#saveCallbacks + 1] = callback
    end

    if (not backendReady or not loaded or not connection or not mapID) then
        dirty = true
        if (not databaseSyncing) then
            _notifySaveCallbacks(false, 'database_not_ready')
        end
        return false
    end

    if databaseSyncing then
        dirty = true
        return true
    end

    databaseSyncing = true
    -- A new pass consumes the previous dirty state. Further Save() calls while
    -- this pass is active set it again and trigger one follow-up pass.
    dirty = false

    local current = _snapshot().locations
    local operations = { }
    local tableName = connection:TableName(LocationsTable)
    if (not tableName) then
        databaseSyncing = false
        dirty = true
        _notifySaveCallbacks(false, 'invalid_table_name')
        return false
    end

    -- Build a delta against the last successfully committed state. All row
    -- changes are queued into one DDIDB transaction so a failed batch cannot
    -- leave a partially-applied location snapshot.
    for id, record in _pairs(current) do
        local encoded = DNetworkUtil:TableToJSON(record)
        if (not encoded) then
            _logError('could not encode location "' .. id .. '" for database storage.')
            databaseSyncing = false
            dirty = true
            _notifySaveCallbacks(false, 'encode_failed')
            return false
        end

        if persistedRows[id] == nil then
            operations[#operations + 1] = {
                query = 'INSERT INTO ' .. tableName .. ' (MapID, LocationID, Data) VALUES (?, ?, ?)',
                params = { mapID, id, encoded },
                id = id,
                value = encoded
            }
        elseif persistedRows[id] ~= encoded then
            operations[#operations + 1] = {
                query = 'UPDATE ' .. tableName .. ' SET Data = ? WHERE MapID = ? AND LocationID = ?',
                params = { encoded, mapID, id },
                id = id,
                value = encoded
            }
        end
    end

    for id in _pairs(persistedRows) do
        if (current[id] == nil) then
            operations[#operations + 1] = {
                query = 'DELETE FROM ' .. tableName .. ' WHERE MapID = ? AND LocationID = ?',
                params = { mapID, id },
                id = id,
                delete = true
            }
        end
    end

    local function _finish(success, err)
        if (not databaseSyncing) then return end
        databaseSyncing = false
        if (not success) then
            dirty = true
            _notifySaveCallbacks(false, err or 'database_write_failed')
            -- A lost connection during COMMIT can leave the write outcome
            -- unknown. Reload the authoritative rows after reconnecting rather
            -- than blindly replaying INSERTs and risking duplicate records.
            -- SQL/schema errors against a live connection remain visible.
            if (connection and not connection:IsConnected()) then
                _scheduleDatabaseRetry(_loadDatabaseRows)
            end
            return
        end

        -- Update the local persistence cache only after DDIDB confirms COMMIT.
        for _, operation in _ipairs(operations) do
            if operation.delete then
                persistedRows[operation.id] = nil
            else
                persistedRows[operation.id] = operation.value
            end
        end

        -- A mutation may have happened while the previous snapshot was being
        -- committed. Persist the latest state before confirming waiting callers.
        if dirty then
            dirty = false
            _persistDatabase()
            return
        end

        _notifySaveCallbacks(true)
    end

    if (#operations == 0) then
        _finish(true)
        return true
    end

    local started = connection:BeginTransaction()
    if (not started) then
        _finish(false, 'transaction_begin_failed')
        return false
    end

    local queueRejected = false
    local queueError
    for _, operation in _ipairs(operations) do
        local queued = connection:QueueQuery(operation.query, operation.params, nil, function(err)
            queueError = err or 'transaction_query_failed'
            _logError('database transaction query failed: ' .. _tostring(queueError))
        end)
        if (not queued) then
            queueRejected = true
            break
        end
    end

    if queueRejected then
        local rollbackStarted = connection:RollbackTransaction(function()
            _finish(false, queueError or 'transaction_query_rejected')
        end)
        if (not rollbackStarted) then
            _finish(false, queueError or 'transaction_rollback_failed')
        end
        return false
    end

    local commitStarted = connection:CommitTransaction(function(success)
        if (success == true) then
            _finish(true)
        else
            _finish(false, queueError or 'transaction_commit_failed')
        end
    end)
    if (not commitStarted) then
        local rollbackStarted = connection:RollbackTransaction(function()
            _finish(false, 'transaction_commit_rejected')
        end)
        if (not rollbackStarted) then
            _finish(false, 'transaction_commit_rejected')
        end
        return false
    end

    return true
end

function Storage.Save(callback)
    if (Mode == 'json') then
        local success = _saveJSON()
        if (_type(callback) == 'function') then
            local err
            if (not success) then err = 'json_write_failed' end
            callback(success, err)
        end
        return success
    end
    return _persistDatabase(callback)
end

function Storage.Delete(id, callback)
    id = _tostring(id or '')

    if (Mode == 'json') then
        local success = _saveJSON()
        if (_type(callback) == 'function') then
            local err
            if (not success) then err = 'json_write_failed' end
            callback(success, err)
        end
        return success
    end

    -- _persistDatabase owns readiness checks and callback completion for both
    -- Save and Delete; keep the callback contract consistent during startup.
    return _persistDatabase(callback)
end

function Storage.Load()
    if (Mode == 'json') then
        return _loadJSON()
    end
    return false, 'async_backend'
end

function Storage.Initialize()
    if initialized then
        return
    end
    initialized = true

    if (Mode == 'json') then
        local ok, reason = _loadJSON()
        if (not ok and reason == 'missing' and DTravel.Legacy and DTravel.Legacy.Import) then
            if DTravel.Legacy.Import() then
                _saveJSON()
            end
        elseif (not ok and reason == 'invalid') then
            _logError('invalid JSON file ' .. _jsonPath() .. '; it was not overwritten.')
            return
        end

        loaded = true
        backendReady = true
        DTravel.Locations = DTravel.Locations or { }
        
        if (DTravel.Zones and DTravel.Zones.SpawnAll) then
            DTravel.Zones.SpawnAll()
        end

        DHook:Run('DDITravel.StorageLoaded', DTravel.Locations)
        return
    end

    if (Mode ~= 'sqlite' and Mode ~= 'mysql') then
        _logError('invalid DatabaseConfig.Type: ' .. _tostring(Mode) .. ' (expected json, sqlite or mysql).')
        return
    end
    _startDatabase()
end

-- Public status is useful for diagnostics and admin integrations.
function Storage.GetStatus()
    return {
        type = Mode,
        ready = backendReady,
        loaded = loaded,
        syncing = databaseSyncing,
        dirty = dirty,
        map = _gameGetMap(),
        path = Mode == 'json' and _jsonPath() or nil
    }
end
