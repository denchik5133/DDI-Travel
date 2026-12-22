/***
 *   @addon         DDI-Travel
 *   @component     DanLib module configuration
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
 *                  Registers the Travel settings page in DanLib,
 *                  including general options, LFS/LVS support, vehicle
 *                  spawn behavior, hyperspace controls, and tool range.
 */



local TRAVEL = DanLib.Func.CreateModule('TRAVEL')
    :SetTitle('Travel')
    :SetIcon('Gv2bPhD')
    :SetAuthor(DanLib.Author)
    :SetVersion('2.0.0')
    :SetDescription('A system of convenient teleportation...')
    :SetColor(Color(0, 0, 139))
    :SetSortOrder(3)

-- General
local GENERAL = TRAVEL:AddCategory('General', Color(0, 180, 255))
GENERAL:AddOption('ChatCommand', 'Chat command', 'Chat command without / or !.', DanLib.Type.String, 'travel')
    :SetValidation(function(value)
        return value == '' or (#value <= 64 and string.match(value, '^[A-Za-z]+$') ~= nil), 'Use English letters only; leave blank to disable the chat command.'
    end)
GENERAL:AddOption('Debug', 'Debugging mode', 'System debug mode. Admin only.', DanLib.Type.Bool, false)

-- Vehicles
local VEHICLES = TRAVEL:AddCategory('Vehicles', Color(100, 200, 100))
VEHICLES:AddOption('EnableLFS', 'Enable LFS', 'Enable LFS vehicle support.', DanLib.Type.Bool, true)
VEHICLES:AddOption('EnableLVS', 'Enable LVS', 'Enable LVS vehicle support.', DanLib.Type.Bool, true)
VEHICLES:AddOption('PreserveVelocity', 'Preserve velocity', 'Preserve vehicle velocity after teleportation.', DanLib.Type.Bool, false)

-- Spawn
local SPAWN = TRAVEL:AddCategory('Spawn', Color(255, 180, 80))
SPAWN:AddOption('SpawnAttempts', 'Spawn attempts', 'Number of attempts to find a free spawn position.', DanLib.Type.Int, 25)
    :SetMinMax(1, 100)
SPAWN:AddOption('SpawnClearance', 'Spawn clearance', 'Additional clearance around spawned vehicles.', DanLib.Type.Int, 24)
    :SetMinMax(0, 256)

-- Hyperspace
local HYPERSPACE = TRAVEL:AddCategory('Hyperspace', Color(150, 100, 220))
HYPERSPACE:AddOption('HyperspaceEnabled', 'Enable hyperspace', 'Enable hyperspace travel triggers.', DanLib.Type.Bool, true)
HYPERSPACE:AddOption('HyperspaceDebug', 'Hyperspace debugging', 'Display hyperspace trigger diagnostics for administrators.', DanLib.Type.Bool, false)
HYPERSPACE:AddOption('HyperspaceCloseOnLeave', 'Close menu on leave', 'Close the location menu when leaving a hyperspace trigger.', DanLib.Type.Bool, true)

-- Tool
local TOOL = TRAVEL:AddCategory('Tool', Color(80, 160, 220))
TOOL:AddOption('ToolAimDistance', 'Tool aim distance','Maximum distance for zone tool interaction.',DanLib.Type.Int, 200)
    :SetMinMax(64, 2048)

TRAVEL:Register()