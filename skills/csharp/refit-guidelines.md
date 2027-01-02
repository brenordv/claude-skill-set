# Refit guidelines

This file is the Refit reference of the csharp skill. `SKILL.md` §8 gives the rules for HTTP calls. This file gives the versions, the packages, and the registration. The facts are from Refit 18.3.0 and from the pages in "Sources", read on 2027-01-01.

## 1. Which Refit version

The target framework of the project selects the Refit version and the registration.

| Target framework | Refit version | Registration |
|------------------|---------------|--------------|
| .NET 10 or later | 18 | `AddRefitGeneratedClient<T>(context)` |
| .NET Framework 4.7 to 4.8.1 | 18 | `AddRefitClient` |
| .NET 8, .NET 9, or .NET Framework 4.6.2 | 16 (16.4.0 is the newest) | `AddRefitClient` |

Refit 17.0.0 removed .NET 8, .NET 9, and .NET Framework 4.6.2. The `JsonSerializerContext` overloads need .NET 10 or later. `Refit.HttpClientFactory` 18.3.0 has assemblies for .NET Framework 4.7 to 4.8.1. The `AddRefitGeneratedClient<T>` overloads without a `JsonSerializerContext` have no target framework condition in the [source file](https://raw.githubusercontent.com/reactiveui/refit/main/src/Refit.HttpClientFactory/HttpClientFactoryExtensions.ServiceCollection.cs). This file did not test them on .NET Framework.

## 2. Packages

- `Refit`: the attributes, the source generator, and the analyzers.
- `Refit.HttpClientFactory`: `AddRefitGeneratedClient` and `AddKeyedRefitGeneratedClient`.
- `Refit.HttpClientFactory.Reflection`: `AddRefitClient` and `AddKeyedRefitClient`, from 17.0.0.
- `Refit.Newtonsoft.Json`: the Newtonsoft.Json serializer (section 5).

Reference `Refit` in each project that declares a Refit interface. The source generator is an analyzer asset, and analyzer assets do not pass through a project reference by default. The [Refit project file](https://raw.githubusercontent.com/reactiveui/refit/main/src/Refit/Refit.csproj) puts the generator in the `analyzers` folder of the package. The default of `PrivateAssets` is `contentfiles;analyzers;build` ([PackageReference](https://learn.microsoft.com/en-us/nuget/consume-packages/package-references-in-project-files)).

## 3. New clients on .NET 10 or later

Register each client with `AddRefitGeneratedClient<T>(context)`. The `context` is a `JsonSerializerContext`. Set `BaseAddress` from configuration on the builder that the registration returns.

```csharp
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;
using Refit;

/// <summary>
/// Registers the Refit client of the orders API.
/// </summary>
public static class OrdersClientRegistration
{
    /// <summary>
    /// Adds <see cref="IOrdersApi"/> with the base address from <see cref="OrdersApiOptions"/>.
    /// </summary>
    /// <param name="services">The service collection that receives the client.</param>
    /// <returns>The same service collection.</returns>
    public static IServiceCollection AddOrdersClient(this IServiceCollection services)
    {
        services.AddRefitGeneratedClient<IOrdersApi>(OrdersJsonContext.Default)
            .ConfigureHttpClient((serviceProvider, client) =>
            {
                var options = serviceProvider.GetRequiredService<IOptions<OrdersApiOptions>>().Value;
                client.BaseAddress = options.BaseAddress;
            });

        return services;
    }
}
```

```csharp
[JsonSourceGenerationOptions(JsonSerializerDefaults.Web)]
[JsonSerializable(typeof(Order))]
[JsonSerializable(typeof(List<Order>))]
internal sealed partial class OrdersJsonContext : JsonSerializerContext;
```

- The keyed form is `AddKeyedRefitGeneratedClient<T>(serviceKey, context)`.
- The registration methods are in the namespace `Refit`, so add `using Refit;`. The Refit page on dependency injection names a different namespace, and the [source file](https://raw.githubusercontent.com/reactiveui/refit/main/src/Refit.HttpClientFactory/HttpClientFactoryExtensions.JsonContext.cs) is the stronger evidence.
- The client is transient.
- List each JSON request type and each JSON reply type on the context. A type that is not on the context throws `NotSupportedException`.
- Keep `JsonSourceGenerationOptions(JsonSerializerDefaults.Web)` on the context. A context without that line matches property names by exact case ([Refit AOT](https://www.reactiveui.net/documentation/refit/aot/)).
- The warning RF006 marks a method that needs the reflection request builder. Fix each RF006 warning.

## 4. A repository on an older Refit

The repository should probably update the package. The update has two paths. Path 1 keeps `AddRefitClient` and adds the package `Refit.HttpClientFactory.Reflection`. Path 2 changes the registration to `AddRefitGeneratedClient`. Prefer path 2, but not for a repository on Newtonsoft.Json. Do not update as a side effect of a different task.

Propose the update to the user in the handoff, with the list below. When the update is the task, do it.

An old version has one more reason for the update. The advisory CVE-2024-51501 is a CRLF injection through a header value. The [GitHub Advisory Database](https://github.com/advisories/GHSA-3hxg-fxwm-8gf7) gives versions before 7.2.22 as affected. The [advisory page of Refit](https://github.com/reactiveui/refit/security/advisories/GHSA-3hxg-fxwm-8gf7) gives 8.0.0 as the patched version.

- The two paths need Refit 17 or later. On .NET 8, .NET 9, or .NET Framework 4.6.2, update to Refit 16 (section 1). The registration stays as it is.
- Path 2 with a `JsonSerializerContext` needs .NET 10 or later.
- Refit 17.0.0 changed three serializer defaults. Enums are numbers. Numbers in JSON strings are not accepted. `object` values read as `JsonElement`.
- Rebuild each project that has generated clients.
- From 18.0.0, the default primary handler is a routing handler. Find code that casts the primary handler (to `HttpClientHandler`, for example, to set a certificate, a proxy, or credentials). That code must supply its own handler with `ConfigurePrimaryHttpMessageHandler`.
- From 18.0.0, Refit limits the size of a response. Each limit is a property of `RefitSettings`, and the value `null` turns the limit off.
    - A response that Refit reads as a string or as a deserialized value has a limit of 16 MiB (`MaxResponseContentLength`). A larger body throws `HttpRequestException`.
    - Each frame of JSON Lines or of server-sent events has a limit of 1 MiB (`MaxStreamingFrameLength`). A larger frame throws `InvalidDataException`.
    - `ApiException.Content` keeps a maximum of 65,536 characters (`MaxExceptionContentLength`).
    - Find the calls that return a large body. For a large list, return `IAsyncEnumerable<T>`. For a file, return `Stream`, `HttpContent`, or `HttpResponseMessage`. Refit does not read those three bodies.

## 5. Newtonsoft.Json

A change from Newtonsoft.Json to System.Text.Json can introduce bugs. Never make that change as a side effect of a Refit task. A repository on Newtonsoft.Json keeps `AddRefitClient` with `Refit.Newtonsoft.Json`. That registration is the reflection path, which supports no trimming and no Native AOT. §6 of `SKILL.md` stays the rule.

## 6. Credentials, responses, and tests

- Credentials: `SKILL.md` Hard Rule 18 and §8.
- `ApiResponse<T>` and `IApiResponse`: `SKILL.md` §8.
- The test of a registration: `testing-guidelines.md`.

## 7. Retries

If the repository has a retry setup for HTTP clients, use it. On .NET 10 and later, Refit has `HttpRetryHandler` with `HttpRetryOptions`. The default is three retries after the first send, for GET, HEAD, OPTIONS, and TRACE. The handler retries on 408, 429, 500, 502, 503, 504, and `HttpRequestException` ([Refit retries](https://raw.githubusercontent.com/reactiveui/refit/main/docs/retries.md)).

Use one retry mechanism for each client. Do not add a second retry on top of `HttpRetryHandler`. The standard resilience handler of `Microsoft.Extensions.Http.Resilience` has a retry strategy of its own. The default of that strategy is three retries, for all HTTP methods. Microsoft says to add only one resilience handler ([HTTP resilience](https://learn.microsoft.com/en-us/dotnet/core/resilience/http-resilience)).

## 8. Sources

Read on 2027-01-01, for Refit 18.3.0:

- Packages and target frameworks: <https://www.nuget.org/packages/Refit>, <https://www.nuget.org/packages/Refit/16.4.0>, <https://raw.githubusercontent.com/reactiveui/refit/main/src/Refit/Refit.csproj>
- Breaking changes of 17 and 18: <https://raw.githubusercontent.com/reactiveui/refit/main/docs/breaking-changes.md>
- Registration source: <https://raw.githubusercontent.com/reactiveui/refit/main/src/Refit.HttpClientFactory/HttpClientFactoryExtensions.ServiceCollection.cs>, <https://raw.githubusercontent.com/reactiveui/refit/main/src/Refit.HttpClientFactory.Reflection/HttpClientFactoryReflectionExtensions.ServiceCollection.cs>
- Dependency injection: <https://www.reactiveui.net/documentation/refit/clients/dependency-injection/>
- Generated clients and RF006: <https://www.reactiveui.net/documentation/refit/aot/>, <https://www.reactiveui.net/documentation/refit/diagnostics/>
- JSON: <https://www.reactiveui.net/documentation/refit/serialization/json/>
- Releases: <https://github.com/reactiveui/refit/releases>
- Advisory CVE-2024-51501: <https://github.com/advisories/GHSA-3hxg-fxwm-8gf7>, <https://github.com/reactiveui/refit/security/advisories/GHSA-3hxg-fxwm-8gf7>
- Target frameworks of `Refit.HttpClientFactory`: <https://www.nuget.org/packages/Refit.HttpClientFactory>
- Resilience handlers: <https://learn.microsoft.com/en-us/dotnet/core/resilience/http-resilience>
