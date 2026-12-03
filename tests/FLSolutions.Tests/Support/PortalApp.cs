using System.Net;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;

namespace FLSolutions.Tests.Support;

/// <summary>El portal real levantado en memoria contra la base de pruebas.</summary>
public sealed class PortalApp : WebApplicationFactory<Program>
{
    public string EnvironmentName { get; init; } = "Development";

    /// <summary>Configuración que pisa a la de prueba (por ejemplo, otra lista de administradores).</summary>
    public Dictionary<string, string?> ExtraConfiguration { get; init; } = [];

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment(EnvironmentName);
        builder.ConfigureAppConfiguration((_, config) => config
            .AddInMemoryCollection(TestDb.PortalConfiguration())
            .AddInMemoryCollection(ExtraConfiguration));
    }

    /// <summary>Un navegador: guarda cookies y no sigue las redirecciones (así se pueden comprobar).</summary>
    public PortalBrowser NewBrowser()
        => new(CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false, HandleCookies = true }));
}

public sealed partial class PortalBrowser(HttpClient client)
{
    public HttpClient Client { get; } = client;

    public Task<HttpResponseMessage> GetAsync(string url) => Client.GetAsync(url);

    public async Task<string> GetHtmlAsync(string url)
    {
        var response = await Client.GetAsync(url);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        return WebUtility.HtmlDecode(await response.Content.ReadAsStringAsync());
    }

    /// <summary>Envía un formulario con el token antifalsificación tomado de <paramref name="tokenPage"/>.</summary>
    public async Task<HttpResponseMessage> PostAsync(string url, string tokenPage, params (string Key, string Value)[] fields)
    {
        var html = await (await Client.GetAsync(tokenPage)).Content.ReadAsStringAsync();
        var match = TokenInput().Match(html);
        Assert.True(match.Success, $"No hay token antifalsificación en {tokenPage}.");

        var form = fields.Select(f => new KeyValuePair<string, string>(f.Key, f.Value))
            .Append(new KeyValuePair<string, string>("__RequestVerificationToken", match.Groups[1].Value));
        return await Client.PostAsync(url, new FormUrlEncodedContent(form));
    }

    /// <summary>Sube un archivo con un formulario multipart, con el token antifalsificación de <paramref name="tokenPage"/>.</summary>
    public async Task<HttpResponseMessage> PostFileAsync(string url, string tokenPage, string field, string fileName, byte[] content)
    {
        var html = await (await Client.GetAsync(tokenPage)).Content.ReadAsStringAsync();
        var match = TokenInput().Match(html);
        Assert.True(match.Success, $"No hay token antifalsificación en {tokenPage}.");

        using var form = new MultipartFormDataContent();
        form.Add(new StringContent(match.Groups[1].Value), "__RequestVerificationToken");
        form.Add(new ByteArrayContent(content), field, fileName);
        return await Client.PostAsync(url, form);
    }

    /// <summary>Entra con el ingreso de desarrollo como el usuario de ese email.</summary>
    public async Task<HttpResponseMessage> SignInAsync(string email)
    {
        var userId = await TestDb.UserIdAsync(email);
        var response = await PostAsync("/Cuenta/Ingresar", "/Cuenta/Ingresar", ("userAccountId", userId.ToString()));
        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        return response;
    }

    public async Task<HttpResponseMessage> SelectTenantAsync(int tenantId)
        => await PostAsync("/Cuenta/Cliente", "/Cuenta/Cliente", ("tenantId", tenantId.ToString()));

    [GeneratedRegex("name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"")]
    private static partial Regex TokenInput();
}

public static class ResponseExtensions
{
    /// <summary>Ruta a la que redirige la respuesta, venga como URL absoluta o relativa.</summary>
    public static string LocationPath(this HttpResponseMessage response)
    {
        var location = response.Headers.Location ?? throw new Xunit.Sdk.XunitException("La respuesta no redirige.");
        return location.IsAbsoluteUri ? location.PathAndQuery : location.OriginalString;
    }
}
