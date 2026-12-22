/***
 *   @addon         DDI-Travel
 *   @component     Shared configuration access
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
 *                  Provides dynamic access to DanLib Travel module
 *                  settings and registers the destination-editing
 *                  and zone-tool permissions.
 */



local DPermissions = DanLib.Permissions

DDI.Travel = DDI.Travel or { }
local DTravel = DDI.Travel
DTravel.Config = DTravel.Config or {
    Vehicles = {
        SafeSpawnOffset = Vector(0, 0, 48)
    }
}

-- Read DanLib module settings at call time instead of caching values during
-- file load. This keeps runtime changes from the DanLib configuration UI live.
function DTravel.GetConfig(key, default)
    local moduleConfig = DanLib and DanLib.CONFIG and DanLib.CONFIG.TRAVEL
    local value = moduleConfig and moduleConfig[key]

    -- Backward compatibility for the old misspelled Debugg option.
    if (value == nil and key == 'Debug' and moduleConfig) then
        value = moduleConfig.Debugg
    end

    if (value == nil) then
        return default
    end

    return value
end

if SERVER then
    DPermissions.Register('DDITravel.Edit', 'Create, edit and delete travel destinations.', 'rank_owner')
    DPermissions.Register('DDITravel.Tool', 'Use the DDI-Travel zone tool.', 'rank_owner')
end
