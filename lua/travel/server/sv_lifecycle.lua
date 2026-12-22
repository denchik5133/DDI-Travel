/***
 *   @addon         DDI-Travel
 *   @component     Server lifecycle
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
 *                  Initializes persistent storage after map entities
 *                  are ready and connects the storage subsystem to the
 *                  addon lifecycle.
 */



local DTravel = DDI.Travel
local initialized = false

local function _initializeStorage()
    if (initialized or not DTravel.Storage) then
        return
    end
    initialized = true
    DTravel.Storage.Initialize()
end
DanLib.Hook:Add('InitPostEntity', 'DDI.Travel.StorageInitialize', _initializeStorage)
