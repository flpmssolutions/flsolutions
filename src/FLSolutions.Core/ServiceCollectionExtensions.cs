using FLSolutions.Core.Admin;
using FLSolutions.Core.Background;
using FLSolutions.Core.Config;
using FLSolutions.Core.Data;
using FLSolutions.Core.Files;
using FLSolutions.Core.Home;
using FLSolutions.Core.Imports;
using FLSolutions.Core.Settings;
using FLSolutions.Core.Tenancy;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace FLSolutions.Core;

public static class ServiceCollectionExtensions
{
    public static IServiceCollection AddFlSolutionsCore(this IServiceCollection services, IConfiguration configuration)
    {
        services.Configure<DatabaseOptions>(configuration.GetSection(DatabaseOptions.SectionName));
        services.AddSingleton<IDbSessionFactory, DbSessionFactory>();
        services.AddHostedService<DbIdentityCheck>();

        services.AddSingleton<ITenantAccessService, TenantAccessService>();
        services.AddSingleton<IPlatformSettingsService, PlatformSettingsService>();
        services.AddSingleton<IHomeService, HomeService>();

        services.AddSingleton<IPropertyService, PropertyService>();
        services.AddSingleton<IUserService, UserService>();
        services.AddSingleton<IPreferencesService, PreferencesService>();

        // Cargas: archivos en carpeta local en dev (Blob Storage después, misma interfaz).
        services.Configure<FileStoreOptions>(configuration.GetSection(FileStoreOptions.SectionName));
        services.AddSingleton<IFileStore, LocalFileStore>();
        services.AddSingleton<IUploadService, UploadService>();
        services.AddSingleton<IMappingService, MappingService>();

        // Administración interna (equipo de FL): DbRole.Admin con el usuario en la sesión.
        services.AddSingleton<ITenantAdminService, TenantAdminService>();
        services.AddSingleton<IPlanAdminService, PlanAdminService>();
        services.AddSingleton<ISettingsAdminService, SettingsAdminService>();
        services.AddSingleton<IAuditQueryService, AuditQueryService>();

        // Proceso en segundo plano: el servicio solo trabaja si BackgroundWork:Enabled está encendido (dev).
        services.Configure<BackgroundWorkOptions>(configuration.GetSection(BackgroundWorkOptions.SectionName));
        services.AddSingleton<IPowerBiRefresher, LogPowerBiRefresher>();
        services.AddSingleton<IBackgroundWorkRunner, BackgroundWorkRunner>();
        services.AddHostedService<BackgroundWorkService>();
        return services;
    }
}
