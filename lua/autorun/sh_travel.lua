/***
 *   @addon         DDI-Travel
 *   @component     Loader / bootstrap
 *   @version       2.0.0
 *   @license       MIT License
 *   @release_date  11/11/2021
 *   @author        DDI Scripts
 *
 *   @contact
 *                  Discord: discord.gg/CND6B5sH3j
 *                  GitHub: https://github.com/denchik5133/DDI-Travel
 *                  Documentation: https://ddi-docs.site/travel
 *
 *   @description
 *                  Checks the DanLib dependency, creates the DDI.Travel namespace,
 *                  configures the DanLib addon loader, and loads Travel directories
 *                  in dependency order.
 */



if (not DanLib) then
    ErrorNoHalt('[DDI-Travel] DanLib is required. https://github.com/denchik5133/DanLib\n')
    return
end

DDI = DDI or { }
DDI.Travel = DDI.Travel or { }

local loader = DanLib.Func.CreateLoader({
    githubName = 'Travel',
    version = '2.0.0',
    license = DanLib_License,
    dependsOn = DanLib_AddonsName,
    requiredVersion = '4.0.0',
})

loader:SetName('Travel')
loader:SetLoadDirectory('travel')
loader:SetStartsLoading()

-- Keep the same dependency-first loading discipline as DDI-Forcefield.
loader:IncludeDir('core')
loader:IncludeDir('storage')
loader:IncludeDir('server')
loader:IncludeDir('shared')
loader:IncludeDir('client')

loader:Register()
