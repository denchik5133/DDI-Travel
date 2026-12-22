/***
 *   @addon         DDI-Travel
 *   @component     Shared adapter registry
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
 *                  Provides the adapter registration API used by vehicle
 *                  integrations to define detection, driver lookup, and
 *                  player-to-vehicle resolution.
 */



DDI = DDI or { }
DDI.Travel = DDI.Travel or { }

local DTravel = DDI.Travel
DTravel.Adapters = DTravel.Adapters or { }
local DTAdapters = DTravel.Adapters

function DTravel.RegisterAdapter(id, definition)
    assert(isstring(id) and id ~= '', 'adapter id must be a non-empty string')
    assert(istable(definition), 'adapter definition must be a table')
    assert(isfunction(definition.IsVehicle), 'adapter requires IsVehicle(entity)')
    assert(isfunction(definition.GetDriver), 'adapter requires GetDriver(entity)')
    assert(definition.GetPlayerVehicle == nil or isfunction(definition.GetPlayerVehicle), 'adapter GetPlayerVehicle(player) must be a function when provided')
    DTAdapters[id] = definition
end

