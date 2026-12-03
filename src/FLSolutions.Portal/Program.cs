using System.Globalization;
using FLSolutions.Core;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Localization;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddFlSolutionsCore(builder.Configuration);
builder.Services.AddScoped<RequestContext>();

builder.Services
    .AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
    .AddCookie(options =>
    {
        options.Cookie.Name = "fl.sesion";
        options.Cookie.HttpOnly = true;
        options.Cookie.SameSite = SameSiteMode.Lax;
        options.Cookie.SecurePolicy = builder.Environment.IsDevelopment()
            ? CookieSecurePolicy.SameAsRequest
            : CookieSecurePolicy.Always;
        options.LoginPath = "/Cuenta/Ingresar";
        options.AccessDeniedPath = "/Cuenta/SinPermiso";
        options.ExpireTimeSpan = TimeSpan.FromHours(8);
        options.SlidingExpiration = true;
    });

builder.Services.AddAuthorization(options =>
{
    // Todo pide sesión iniciada salvo lo que se marque como anónimo.
    options.FallbackPolicy = new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build();
    options.AddPolicy(Policies.TenantAdmin, policy => policy
        .RequireAuthenticatedUser()
        .AddRequirements(new TenantAdminRequirement()));
    options.AddPolicy(Policies.PlatformAdmin, policy => policy
        .RequireAuthenticatedUser()
        .AddRequirements(new PlatformAdminRequirement()));
});
builder.Services.AddScoped<IAuthorizationHandler, TenantAdminHandler>();
builder.Services.AddScoped<IAuthorizationHandler, PlatformAdminHandler>();
builder.Services.Configure<AdminOptions>(builder.Configuration.GetSection(AdminOptions.SectionName));
builder.Services.AddSingleton<IPlatformAdminDirectory, PlatformAdminDirectory>();

builder.Services
    .AddRazorPages(options =>
    {
        options.Conventions.AllowAnonymousToPage("/Cuenta/Ingresar");
        options.Conventions.AllowAnonymousToPage("/Error");
        // Propiedades, unidades, anuncios y usuarios: solo administradores del cliente.
        options.Conventions.AuthorizeFolder("/Configuracion", Policies.TenantAdmin);
        // Cargas: todos suben y confirman; definir el formato de un archivo es de administradores.
        options.Conventions.AuthorizePage("/Cargas/Mapeo", Policies.TenantAdmin);
        // Administración interna: solo el equipo de FL (Admin:Emails).
        options.Conventions.AuthorizeFolder("/Admin", Policies.PlatformAdmin);
    })
    .AddMvcOptions(options => options.Filters.Add<ReadOnlySubscriptionFilter>());

// Ingreso de desarrollo: solo existe en el ambiente Development. En prod el ingreso es Entra External ID.
if (builder.Environment.IsDevelopment())
    builder.Services.AddSingleton<IDevLoginDirectory, DevLoginDirectory>();

var app = builder.Build();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Error");
    app.UseHsts();
}

// Todo el portal en español de Argentina, sin depender del idioma del navegador.
var culture = new CultureInfo("es-AR");
var localization = new RequestLocalizationOptions
{
    DefaultRequestCulture = new RequestCulture(culture),
    SupportedCultures = [culture],
    SupportedUICultures = [culture],
};
localization.RequestCultureProviders.Clear();
app.UseRequestLocalization(localization);

app.Use(async (context, next) =>
{
    context.Response.Headers.XContentTypeOptions = "nosniff";
    context.Response.Headers.XFrameOptions = "DENY";
    context.Response.Headers["Referrer-Policy"] = "same-origin";
    await next();
});

// Antes de la autorización: el CSS de la pantalla de ingreso se sirve sin sesión.
app.UseStaticFiles();

app.UseRouting();
app.UseAuthentication();
app.UseMiddleware<TenantContextMiddleware>();
app.UseAuthorization();

app.MapRazorPages();

app.Run();

public partial class Program;
