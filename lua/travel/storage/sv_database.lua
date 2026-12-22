/***
 *   @addon         DDI-Travel
 *   @component     Database backend defaults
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
 *                  Defines the default storage backend, DDIDB connection name,
 *                  optional connection reuse, legacy data directory, and MySQL
 *                  connection settings.
 */



local DTravel = DDI.Travel
DTravel.DatabaseConfig = DTravel.DatabaseConfig or {
    Type = 'mysql',
    ConnectionName = 'DDI-Travel',
    UseExistingConnection = false,
    LegacyDirectory = 'ddi/travel',
    Directory = 'ddi_travel/maps',
    DDIDB = {
        Host = 'localhost',
        Port = 3306,
        User = 'root',
        Password = '',
        Database = 'ddi_travel',
        Debug = false,
    }
}
