# DDI-Travel

**DDI-Travel** adds configurable vehicle travel between destinations in Garry's Mod. It provides destination management, volume-based spawn areas, safe vehicle placement, and hyperspace integration. The addon is built on DanLib and includes adapters for LFS and LVS vehicles.

> **Version:** `2.0.0` · **License:** MIT

## Features

- Create, edit, enable, disable, and remove travel destinations through the in-game administration interface.
- Define each destination by its unique ID, planet ID, name, description, and 3D boundary volume.
- Configure destination spawn behavior: random position, center position, or manually placed spawn points.
- Preview and inspect destination bounds with the included `ddi_travel_tool` weapon.
- Search for a safe vehicle spawn position using vehicle bounds, configured clearance, and multiple placement attempts.
- Support LFS and LVS vehicles through built-in vehicle adapters.
- Register additional vehicle integrations through the adapter registry.
- Use `trigger_hyperspace` entities to identify the current planet and open the destination menu.
- Persist destination data using JSON, SQLite, or MySQL storage.
- Import legacy destination data when the legacy data directory is present and the new storage is empty.
- Includes English, French, German, and Russian translations.

## Requirements

- A Garry's Mod Dedicated Server.
- **DanLib 4.0.0+ or newer**. DDI-Travel uses DanLib for loading, configuration, permissions, networking, UI, and entity/weapon creation.
- **DDIDB** when using SQLite or MySQL storage.
- LFS and/or LVS only when you want to use vehicles from those frameworks. Both integrations can be enabled or disabled in the Travel settings.

> [!IMPORTANT]
> The included database configuration defaults to MySQL. Install and configure DDIDB before starting the addon with that backend, or change the storage type to `json` if you do not need a database. JSON storage does not require DDIDB.

## Installation

1. Install DanLib 4.0.0+ or newer on the server.
2. Copy the `DDI-Travel` folder into `garrysmod/addons/`.
3. Choose and configure the storage backend before the first server start. See [Storage configuration](#storage-configuration).
4. Install LFS/LVS if your server uses those vehicle frameworks.
5. Restart the server and check the console for `[DDI-Travel]` errors.

The addon checks for DanLib during startup and will not load without it.

## Initial setup

After the server has loaded the addon, players can enter `/travel` or `!travel` in chat (the default command) to open the travel interface. Players with the `DDITravel.Edit` permission receive the destination administration interface; other players receive the destination list. The command can be changed with `ChatCommand` in the DanLib Travel settings.

### Configure the addon

After the addon loads, open the DanLib configuration interface and find the **Travel** module. Its settings are grouped into the following categories:

| Category | Setting | Default | Description |
|---|---|---:|---|
| General | `ChatCommand` | `travel` | Chat command used to open the travel menu. Players can use `/travel` or `!travel` by default. |
| General | `Debug` | `false` | Enables additional diagnostic output. |
| Vehicles | `EnableLFS` | `true` | Enables the built-in LFS adapter. |
| Vehicles | `EnableLVS` | `true` | Enables the built-in LVS adapter. |
| Vehicles | `PreserveVelocity` | `false` | Preserves vehicle velocity after teleportation. |
| Spawn | `SpawnAttempts` | `25` | Maximum number of attempts to find a free spawn position (1–100). |
| Spawn | `SpawnClearance` | `24` | Additional clearance around a vehicle (0–256). |
| Hyperspace | `HyperspaceEnabled` | `true` | Enables hyperspace travel triggers. |
| Hyperspace | `HyperspaceDebug` | `false` | Displays hyperspace diagnostics to administrators. |
| Hyperspace | `HyperspaceCloseOnLeave` | `true` | Closes the destination menu when the player leaves a hyperspace trigger. |
| Tool | `ToolAimDistance` | `200` | Default aiming distance for the zone tool (64–2048). |

## Permissions

DDI-Travel registers two DanLib permissions on the server:

| Permission | Purpose | Default group |
|---|---|---|
| `DDITravel.Edit` | Create, edit, and delete destinations. | `rank_owner` |
| `DDITravel.Tool` | Use the DDI-Travel zone placement tool. | `rank_owner` |

Adjust these permissions through your DanLib permission management workflow if other staff groups need access. Do not grant editing or tool access to untrusted users.

## Creating destinations

A destination is made up of a unique ID, a planet ID, and a 3D volume. The volume defines the area in which DDI-Travel can place a vehicle at the destination.

1. Give the staff member the `DDITravel.Edit` permission and, when using the placement tool, `DDITravel.Tool`.
2. Use the DDI-Travel administration interface to create a destination.
3. Enter a unique destination ID, a display name, and the exact planet ID used by the corresponding `trigger_hyperspace` entity.
4. Define the volume boundaries. The zone tool can be used to place and preview the two boundary points.
5. Choose a spawn mode:
   - **Random:** find a suitable position within the destination volume.
   - **Center:** use the center of the volume as the spawn reference.
   - **Fixed points:** use manually recorded spawn positions.
6. Set the safety clearance and orientation as needed, then save the destination.

The destination ID is an internal identifier and should remain unique. The planet ID is not the destination's display name: it must match the `Planet` KeyValue of the relevant `trigger_hyperspace` entity.

### Zone placement tool

The addon registers the `ddi_travel_tool` weapon. It is used to define the destination's 3D bounds by aiming and selecting the two opposite corners of the volume. Its HUD preview displays the placement stage and measurements. The maximum trace distance can be adjusted through `ToolAimDistance`.

## Hyperspace integration

DDI-Travel provides a `trigger_hyperspace` entity integration. Configure its `Planet` KeyValue with the exact planet ID referenced by destination records. When a player piloting a supported vehicle enters the trigger, the addon updates that player's current-planet context and can open the destination interface.

The destination volume (`travel_brush`) and the hyperspace trigger serve different purposes:

- `trigger_hyperspace` identifies the player's current planet and controls access to the travel menu.
- `travel_brush` represents a destination's spawn volume. It is not used to identify the current planet.

If the destination menu reports that a destination is on the same planet, verify the `Planet` KeyValue and the destination's planet ID. They must use the same identifier.

## Vehicle integrations

LFS and LVS support is provided by built-in adapters and can be toggled independently in the Travel settings. DDI-Travel resolves the vehicle and its driver before attempting transport, then checks the destination volume for a suitable spawn position.

### Registering a custom vehicle adapter

Third-party vehicle systems can be integrated through `DDI.Travel.RegisterAdapter`. An adapter has **two required callbacks** and one optional callback:

| Callback | Required | Contract |
|---|---:|---|
| `IsVehicle(ent)` | Yes | Returns `true` when `ent` belongs to this vehicle system. |
| `GetDriver(ent)` | Yes | Returns the current driver player, or `NULL`/`nil` when there is no driver. |
| `GetPlayerVehicle(pPlayer)` | No | Returns the vehicle controlled or occupied by `pPlayer`, or `nil` when it cannot resolve one directly. |

Example:

```lua
DDI.Travel.RegisterAdapter('my_vehicle_base', {
    IsVehicle = function(ent)
        return IsValid(ent) and ent.IsMyVehicle == true
    end,

    GetDriver = function(ent)
        if (not IsValid(ent)) then
            return NULL
        end

        return ent:GetDriver()
    end,

    -- Optional, but recommended when the vehicle framework exposes this API.
    GetPlayerVehicle = function(pPlayer)
        if (not IsValid(pPlayer) or not pPlayer:IsPlayer()) then
            return nil
        end

        return pPlayer:GetMyVehicle()
    end
})
```

`GetPlayerVehicle` is optional because DDI-Travel has fallback lookup paths. It first tries the callback supplied by enabled adapters. If no callback returns a supported vehicle, it checks the player's occupied seat parent and then the addon's tracked vehicle candidates using each adapter's `GetDriver` callback. Implementing `GetPlayerVehicle` is recommended because a framework-native lookup is usually faster and more reliable than the fallbacks.

Register adapters on the server after `DDI.Travel` and its registry are available. Adapter IDs must be unique. Callbacks are invoked safely; an error in one callback does not stop other adapters from being checked. Return a valid entity or `nil` from `GetPlayerVehicle`, and avoid expensive full-map scans inside adapter callbacks.

## Storage configuration

DDI-Travel stores destination records using one of three backends. Select the backend in `lua/travel/storage/sv_database.lua`, in `DDI.Travel.DatabaseConfig`, **before the first server start**.

### Configuration file

The addon loads the default configuration from `lua/travel/storage/sv_database.lua`. It uses `DDI.Travel.DatabaseConfig = DDI.Travel.DatabaseConfig or { ... }`, so an already-defined configuration is preserved. Edit the values in this file directly, or define `DDI.Travel.DatabaseConfig` earlier in your server startup if you maintain a separate server configuration.

The available top-level fields are:

| Field | Description |
|---|---|
| `Type` | Storage backend: `json`, `sqlite`, or `mysql`. |
| `Directory` | JSON storage directory under `garrysmod/data/`. Default: `ddi_travel/maps`. |
| `LegacyDirectory` | Legacy import directory. Default: `ddi/travel`. |
| `ConnectionName` | Named DDIDB connection used by DDI-Travel. Default: `DDI-Travel`. |
| `UseExistingConnection` | When `true`, requires an existing DDIDB connection with the specified name. When `false`, DDI-Travel reuses a connection with that name if present, otherwise asks DDIDB to create it. |
| `DDIDB` | Backend connection options. MySQL uses `Host`, `Port`, `User`, `Password`, `Database`, and `Debug`. |

### JSON

JSON is the simplest option and does not require DDIDB. Destination data is saved per map in `garrysmod/data/ddi_travel/maps/`.

```lua
DDI.Travel.DatabaseConfig = {
    Type = 'json',
    Directory = 'ddi_travel/maps',
    LegacyDirectory = 'ddi/travel'
}
```

Use JSON when you do not need a database server or want a straightforward file-based setup.

### SQLite

SQLite uses DDIDB and its SQLite connection layer. Install and load DDIDB before DDI-Travel, then select `sqlite`:

```lua
DDI.Travel.DatabaseConfig = {
    Type = 'sqlite',
    ConnectionName = 'DDI-Travel',
    UseExistingConnection = false,
    LegacyDirectory = 'ddi/travel',
    DDIDB = {
        Debug = false
    }
}
```

When `UseExistingConnection` is `false`, DDI-Travel asks DDIDB to create the named connection if one does not already exist. The selected connection must be SQLite.

### MySQL

MySQL also requires DDIDB. Configure the connection details and ensure that the database exists and the supplied account has the required permissions:

```lua
DDI.Travel.DatabaseConfig = {
    Type = 'mysql',
    ConnectionName = 'DDI-Travel',
    UseExistingConnection = false,
    LegacyDirectory = 'ddi/travel',
    DDIDB = {
        Host = 'localhost',
        Port = 3306,
        User = 'root',
        Password = 'change-me',
        Database = 'ddi_travel',
        Debug = false
    }
}
```

Replace the example credentials with your actual database details. Do not publish real passwords or commit them to a public repository.

### Reusing an existing DDIDB connection

Set `UseExistingConnection = true` when another addon or server bootstrap has already created the connection. The connection must be registered in DDIDB under the exact `ConnectionName`, and its backend must match `Type` (`sqlite` or `mysql`). DDI-Travel will not create a replacement connection if the named connection is missing.

### Backend behavior and migration

| Backend | DDIDB required | Storage location |
|---|---:|---|
| JSON | No | `garrysmod/data/<Directory>/<map>.json` |
| SQLite | Yes | DDIDB-managed SQLite database. |
| MySQL | Yes | Configured MySQL database; DDI-Travel creates its required tables. |

For database backends, DDI-Travel initializes the required tables and loads destinations for the current map. The addon also supports importing legacy records from `LegacyDirectory` when the new storage is empty. Back up existing destination data before changing backends or migrating a live server. Do not run two different backends as if they were synchronized: changing `Type` does not automatically mirror future writes between them.

## Localization

The included runtime languages are:

- English
- French
- German
- Russian

The language files are located in `lua/danlib/languages/travel/`. DDI-Travel uses DanLib's localization system; the active language is controlled by DanLib rather than by an individual DDI-Travel player setting.

## Troubleshooting

### DDI-Travel does not load

- Confirm DanLib is installed and loaded before DDI-Travel.
- Confirm the installed DanLib version is `4.0.0+` or newer.
- Check the server console for the `[DDI-Travel]` dependency error.

### Storage initialization fails

- If using JSON, set `Type = 'json'` in `lua/travel/storage/sv_database.lua`.
- If using SQLite or MySQL, verify DDIDB is installed and loaded.
- For MySQL, check the host, port, username, password, database name, and connection name.
- If reusing a DDIDB connection, verify that it exists and uses the same backend selected in `Type`.

### A player cannot create or edit destinations

- Check the `DDITravel.Edit` permission in DanLib.
- If the player cannot use the placement tool, also check `DDITravel.Tool`.

### No safe spawn position is found

- Verify that the destination volume is large enough for the vehicle.
- Check for props, map geometry, or other entities obstructing the volume.
- Try a different spawn mode or add more fixed spawn points.
- Review the destination's safety clearance and the global `SpawnClearance` / `SpawnAttempts` settings.

### A destination is reported as being on the same planet

- Verify that the destination's planet ID exactly matches the `Planet` KeyValue on the relevant `trigger_hyperspace` entity.
- Do not use the destination's display name as the planet ID.

### A vehicle is not detected

- Confirm the relevant vehicle framework is installed and enabled (`EnableLFS` or `EnableLVS`).
- For another vehicle base, register an adapter with valid `IsVehicle` and `GetDriver` callbacks. Add `GetPlayerVehicle` when the framework provides a reliable native lookup.

## Links and support

- [Project documentation](https://ddi-docs.site/travel)
- [GitHub repository](https://github.com/denchik5133/DDI-Travel)
- [DDI Scripts Discord](https://discord.gg/CND6B5sH3j)
- [Original version partner Discord](https://discord.gg/T4jQPNGV7z) — the partner who created the first version of this addon.

When reporting an issue, include the relevant server-console output, the storage backend in use, and the affected vehicle framework. Remove passwords and other credentials before sharing logs or configuration files.

## License

MIT License. See the repository for the license text.
