---
name: csharp
description: >-
  Production-quality C# development following .NET best practices.
  Covers formatting, naming, async patterns, error handling, logging,
  dependency injection, testing (xUnit), and Web API conventions.
  Use for any C# coding task.
---

# C# skill

## Instructions

> **Shared Knowledge**: This skill builds on `brain/knowledge/general-problem-solving.md`, `brain/knowledge/coding-general.md`, and `brain/knowledge/testing.md`. Always apply those principles alongside the language-specific guidance below.
> **Language-Specific Testing**: Read `testing-guidelines.md` in this skill folder before adding or changing any test, however small the task. It is part of this skill, and skipping it skips the skill.
> **Style & Formatting**: See `style-guidelines.md` in this skill folder for C# formatting, naming, and `.editorconfig` rules.

### ⛔ Hard Rules: non-negotiable

These bind every line of C# you add or modify. They are the ONE exception to "the repository is the
source of truth": when the repo itself violates one of them, the rule still wins for the code you
write. Leave existing violations in untouched code alone (never mass-refactor), but nothing new may
break these. Re-read this list before writing code, and walk it again at handoff (§18).

C# that Unity compiles follows the `unity` skill where the two disagree. Unity stops at C# 9.0 and
doesn't support init only setters, so rule 4 falls back to get-only properties and `readonly`,
except for fields Unity serializes, which can't be `readonly`; rule 5 gives way on those fields
too, whose types follow Unity's serialization rules (an array or a `List<T>` where rule 5 would
pick `IReadOnlyList<T>`); Unity tests are NUnit, so rule 2's ban on Moq and FluentAssertions holds
but its xUnit `Assert` becomes NUnit's; and rule 19 does not rely on the
`.editorconfig` for its error there: CS8524 is the `Assets/csc.rsp` flag in the unity skill's
§2, since the `.csproj` files Unity generates aren't authoritative.

§1 to §3 below, and `style-guidelines.md`, give way to the unity skill too. The `.editorconfig` that
§1 copies in still sets formatting and naming, but a preference in it for a feature from C# 10 on
(file-scoped namespaces, primary constructors, collection expressions, and others) loses to the
C# 9.0 limit. Its `?.` and `??` preferences lose to the unity skill on a type that derives from
`UnityEngine.Object`, as does its `readonly` preference on a field Unity serializes. §2's
file-scoped namespaces and primary constructors and §3's collection expressions don't compile under
C# 9.0, and §2's records follow the unity skill's §2: no positional records, and none in data Unity
serializes. On a type that derives from `UnityEngine.Object`, §3's `is null` and `is not null`
become `== null`, `!= null`, or the `bool` check (the unity skill's §2, "Null checks in Unity").
Every other rule and section here still binds Unity C#.

1. **One public type per file.** Never declare two public classes/records/enums/structs in the same file, even when neighboring files in the repo do.
2. **Never use Moq or FluentAssertions. Ever.** Not one new usage, even in a repo already full of them. Assert with native xUnit `Assert`; replace mocking with small hand-rolled fakes/stubs that implement the interface.
3. **Mark every test body with `// Arrange`, `// Act`, `// Assert`, and add no other comment.** All three markers are required, not optional: capitalized, one space after the slashes, each above its section, in that order. Act and Assert are always present, and Arrange whenever the test sets anything up, which is nearly always. A test written with the markers missing breaks this rule exactly as a stray explanatory comment does. No other comment appears in a test body: the test name and plainly written code carry the meaning, and a test that seems to need one is too clever, so rewrite it.
4. **`init` over `set`.** Every property defaults to `init` (or get-only/`readonly`). Use `set` only when post-construction mutation is a genuine requirement of the flow.
5. **Depend on interfaces, not concrete types.** Constructor dependencies, public members, and collection-typed properties use the narrowest fitting abstraction (`IUserService`, `IReadOnlyList<T>`), not the concrete class, and not `List<T>` where an interface fits.
6. **No useless default values.** Never initialize a property or field to `string.Empty`, `0`, `false`, or `new()` "just in case", and never coalesce to one as a fallback (`value ?? string.Empty`) when `null` produces the same downstream result. Add a default only when it is a real, meaningful domain default.
7. **`const` over `var` for locals when possible.** A local whose value is a compile-time constant and is never reassigned is declared `const`.
8. **`string.IsNullOrWhiteSpace`, never `string.IsNullOrEmpty`**, unless whitespace-only is explicitly documented as a valid value for that field.
9. **No magic values or magic behavior.** Every enum member gets an explicit value and numbering starts at 1, so `0`/`default` always means "bug: never assigned". Never rely on an implicit default (enum, config value, parameter) to make a flow work.
10. **Never point at separate documentation.** Code, XML docs, comments, READMEs, and summaries must not reference ADRs, design docs, wikis, or tickets. Briefly explain the relevant decision inline instead; documentation does not ship with the code. The inline explanation goes at the code that acts on the decision; a type's summary never carries how other components use it (`brain/knowledge/coding-general.md` ⛔ Hard Rule 9).
11. **Test files mirror the source folder structure; never flatten them to the test project root.** A test for `src/App.Domain/Services/OrderService.cs` lives at `tests/App.Domain.Tests/Services/OrderServiceTests.cs`, and you create the `Services/` folder to hold it. Scaffolding the test project yourself is not an exception: a fresh, empty project is where this mistake happens most, so build the mirrored folders as you add each file instead of dropping everything at the root.
12. **Hard Rules apply to YOUR code only; never expand the task's scope to enforce them.** If a class is full of `set` properties, the property you add uses `init` and the existing ones stay untouched. If the test project uses FluentAssertions or Moq, your new tests use native `Assert` and hand-rolled fakes while the existing tests stay as they are. Fixing pre-existing violations is a separate task: mention them in your handoff summary and move on.
13. **`var` wherever it compiles, delegate lambdas included.** A local whose initializer lets the compiler infer the type is `var` (or `const` per rule 7), never an explicit type, even when the repo spells types out. The deferred-action local for exception asserts is where this regresses: `var act = () => sut.UpdateDocumentAsync(document, CancellationToken.None);`, never `Func<Task> act = ...`. An explicit type is allowed only where `var` genuinely cannot compile (no initializer, a bare `null`/`default`, a language version below C# 10 that can't infer the lambda's natural type).
14. **Time: read `UtcNow` directly, and no stale-prone hard-coded test data.** Code that needs the current time reads `DateTime.UtcNow` or `DateTimeOffset.UtcNow` directly. Do not add a `TimeProvider`, a clock interface, or a fake clock for that read. Do not ask the user about that read. A stamp of the current time is such a read. A class that already has a clock injected uses that clock. Never add a clock for `UtcNow` alone, and never remove a clock that exists. A new `TimeProvider` is for two cases only. The first case is a distributed system that works under NTP. The second case is a complex multi-time-zone system where a few extension methods on `DateTime` are not enough. A case applies only when the repository or the user states it. For a need that a read of the current time cannot meet (a timer, a delay, a framework API that takes a `TimeProvider`), ask the user before you add a `TimeProvider`. A test controls time in one of three ways: values relative to now, the instant as a parameter, or a tolerance assertion (`testing-guidelines.md` §"Dates & times"). When a test needs an exact instant or a boundary, the method that holds the logic takes the instant or the duration as a parameter. The production caller passes `DateTime.UtcNow`. A date or time in a test derives from the clock (`DateTime.UtcNow` with offsets, for example `.AddDays(-30)`), or from the clock that the class already has. A literal calendar date silently rots: "one year ago" becomes "five years ago" and the scenario changes without anyone touching the test. A fixed literal is allowed only when that exact value is the scenario (a boundary, a regression's input), and then it lives in a named `const` (or `static readonly` for types `const` can't hold, `DateTime` included) whose name says why. The same instinct applies to other data: generated realistic values (`Faker`/`MockDataGenerators`) over invented literals, and any literal used twice becomes a named const. When the method under test already takes the instant as a parameter (`DateOnly day`, `DateTime asOf`), the test passes it: a `TimeProvider` injected beside an existing date parameter is the oversized mechanism `brain/knowledge/coding-general.md` ⛔ Hard Rule 6 bans, and a real-clock fallback on that parameter that no production caller uses is removed, never faked around.
15. **No AutoMapper. Ever.** Not the package, not a new `Profile`, not a single new `Map` call, even in a repo built on it. Mapping is explicit code: hand-written extension methods (`ToDto()`, `ToDomain()`) or constructors, testable and greppable, with no convention magic deciding what maps where. Existing AutoMapper usage in untouched code stays as it is (rule 12).
16. **File size: split new code into a new file; never mass-refactor an existing file for size.** A `.cs` file you create, or a pre-existing one your change grows across 1,500 lines (the hard cap; the warn tier starts at 700), goes into a new cohesive type and file instead of sailing past the cap. The per-language tier table is in `brain/knowledge/coding-general.md` §3 (File size). Like rule 12, this is your-code-only: a file already over the cap stays untouched for size; route your addition into a new file and name the oversized one in the handoff. Test files (`*Tests.cs`, `test`/`tests`/`*.Tests` path segments) are warn-only, never a hard failure. One public type per file (rule 1) already points you at the split; the new-code quality gate (§18) enforces the cap.
17. **A catch never ends on the success path, and every catch you add has a test that drives it.** This is `brain/knowledge/coding-general.md` ⛔ Hard Rule 10 in C# terms. A catch rethrows with `throw;`, wraps into the repo's exception with the original as the inner exception, or handles an expected status through a `when` filter, as in `catch (CosmosException ex) when (ex.StatusCode == HttpStatusCode.NotFound) { return null; }` with the null documented in `<returns>`. It may also recover for real, or report at a boundary: an endpoint with no error-handling middleware returns a generic `ProblemDetails` (§9, §16), and a message or event handler follows coding-general Hard Rule 10's handler rules. The trailing broad `catch (CosmosException)` after the filtered handlers is the shape that regresses: delete it so other statuses propagate, or make it wrap with context, and never let it log and return normally (§5 has the pair). A broad catch never absorbs `OperationCanceledException` (`when (ex is not OperationCanceledException)` where a broad catch is unavoidable). The test that drives each catch follows `brain/knowledge/testing.md` ⛔ Hard Rule 1 and `testing-guidelines.md` §"Failure paths".
18. **Credentials attach at client registration, never on a Refit interface.** A Refit method never carries a credential as a `[Header]`, `[HeaderCollection]`, `[Query]`, `[AliasAs("code")]`, or `[Authorize]` parameter, and `[Headers]` never holds a credential literal. A static key is set in the client's registration and a token comes from a handler on its pipeline (§8; `brain/knowledge/coding-general.md` ⛔ Hard Rule 11).
19. **A state enum is dispatched by a switch expression that names every member and ends in a discard arm that throws.** This is `brain/knowledge/coding-general.md` ⛔ Hard Rule 12 in C# terms. A switch you write over a status or state enum is a switch expression with an arm for every member and a last `_` arm that throws an exception carrying the value: `_ => throw new ArgumentOutOfRangeException(nameof(state), state, "Unknown order state.")`, or the repo's own exception for an invalid state, which carries the value too. When the switched value is not a parameter (`order.Status switch`), throw the repo's exception or `InvalidOperationException` with the value in the message. The `_` arm is only for a value that no member names: the `0` that rule 9 reserves for "never assigned", a value from a newer writer, or an old row. It never returns a value, never does work, and never stands in for a member. The canonical `.editorconfig` makes CS8524 an error. CS8524 rejects a switch expression that names every member and has no arm for the other values. No build check and no format check reports a member that the switch misses: CS8509, the compiler's own warning for a missed member, never fires behind a `_` arm. The missed member reaches the `_` arm and throws at run time. Before handoff, compare each state switch you wrote or extended with its enum. When you add a member, give it an arm in every switch over that enum (the reader search of coding-general Hard Rule 12). A `_` arm that only throws is the default that fails when reached of that rule, not its catch-all arm. The canonical `.editorconfig` keeps IDE0072, the code-style rule for a missed member, at `suggestion`, which shows in the editor and fails no check. Do not raise it. As a warning or an error, it fails the format check on a non-state switch whose `_` arm returns a value (`HttpStatusCode`). CS8524 fires on every enum, so a switch expression you write over any enum that names every member ends in a `_` arm; a finding in code the change doesn't touch stays as it is and goes in the handoff (rule 12). **Never silence CS8524, in any scope.** That bans `NoWarn`, `#pragma warning disable`, `[SuppressMessage]`, and a severity changed in an `.editorconfig`, a `.globalconfig`, or a ruleset. No ground in `brain/knowledge/coding-general.md` ⛔ Hard Rule 13 covers it; the fix is the missing arm. The shape holds where the project's `.editorconfig` lacks the CS8524 line, and where an existing `NoWarn` lists 8524, which keeps that error from firing. Name either in the handoff. Both are the owner's to change. A grouping property (`IsTerminal`) is a switch expression too, never `is Completed or Cancelled`; an existing one-state check a new state joins (`is Locked or Suspended`) is not a grouping property and keeps its inline form. CS8524 does not check a switch statement, so new state dispatch is never a switch statement; an existing one you extend, like an existing switch expression whose `_` arm returns a value or does work, keeps its form, gets the case, and goes in the handoff. Arms that do work call one method each, and the expression's value is what the caller awaits or uses (`await (state switch { ... })`); for synchronous work with no result, each arm names a method group and the caller invokes the delegate the expression yields (`Action handle = state switch { State.A => HandleA, ..., _ => throw ... }; handle();`). That local is typed because a switch expression over method groups has no type for `var` to infer (CS8506), the case rule 13 allows. A status that transitions is the genuine-mutation case rule 4 allows: a `private set` moved only by the transition method or the guarded write. The shapes that regress are a `switch` statement with `default:`, a `_` arm that returns a value, and a member left to the `_` arm.

### 1. Prime directives

- Treat the repository as the source of truth **for patterns and structure**; match existing conventions, **except where a Hard Rule above says otherwise. Hard Rules always win over repo conventions.** Below the Hard Rules, a repo convention that contradicts this skill's guidance is not yours to resolve either way: ask the user whether new code matches the repo or uses the modern pattern (`brain/knowledge/coding-general.md` §2, "When the repo and the guidelines disagree"). A deliberate change the user just made outranks both old code and old tests: when it breaks a test or diverges from the code being ported, conform the test to the change. Never revert the change or relax a validation to satisfy a stale test (see `brain/knowledge/general-problem-solving.md` §3, "A deliberate change is the source of truth"). A test is stale only when you can quote the sentence that changed the behavior it asserts; a red test with no ground for one of the other dispositions means the code is wrong, and it is never skipped, deleted, or loosened to pass (`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3).
- Follow `.editorconfig` strictly, even when other guidance conflicts. The canonical `.editorconfig` lives in this skill's folder; it must be used as it is, and work in a project never modifies it or the project's copy of it. If the project does not have one, copy it there from the skill folder.
- Prefer design patterns already present in the repo; do not introduce new ones unless required.
- Any new code should always follow the prime directives, be testable, and have well-thought-out unit tests.

### 2. Formatting, style & naming

This section is a summary. See `style-guidelines.md` for the full formatting, naming, and `.editorconfig` rules.

- Obey `.editorconfig` without exceptions and match the surrounding code style; use file-scoped namespaces when the repo does, with usings outside the namespace.
- Prefer `var`; use records for data-only types, `init`/`readonly` properties, object/collection initializers, and Primary Constructors where they apply.
- Always use braces; only one public type per file; place each chained LINQ method on its own line.
- Follow C# naming conventions: PascalCase types/members, camelCase locals/parameters, `_camelCase` private fields (instance and static), `Async` suffix on async methods, `I` and `T` prefixes, `Attribute` suffix.

### 3. Language & runtime practices

- Use modern C# syntax: pattern matching (`is null`, `is not null`), pattern matching combinators (`is`, `and`, `or`, `not`), `using var`, target-typed `new()`, and collection expressions. (See `style-guidelines.md` for combinator and fully-qualified-name examples.)
- Pass `CancellationToken` through call chains when available.
- Use `ValueTask<T>` only for hot paths that frequently complete synchronously.
- If the validation is complex (more than a single check) or done in multiple places, follow the logic below:
    - If the validation is only useful for that specific class/service, create a private validation method.
    - If the validation depends on a single variable, and is generic enough to be used on the whole system, create a validation method in the most appropriate custom exception, following patterns like `ArgumentException.ThrowIfNullOrWhiteSpace`.
    - Otherwise, create an extension method, based on the most appropriate variable involved in the validation, adding unit tests to make sure the validation works.

### 4. Forbidden

- `dynamic` type. If that's the absolute only option, stop, explain to the user what is going on and your reasoning to think this is the only option, and ask the user for insights.
- Reflection: it drastically reduces code readability and creates "magical" behavior in the code.
- AutoMapper (Hard Rule 15): mapping is hand-written extension methods or constructors, never convention-driven reflection.
- LINQ Query syntax: only LINQ Methods (`Where`, `Select`, `GroupBy`, etc.) are allowed.
- `#region` / `#endregion`, except a `Test Helpers` region at the end of test files.
- `ConfigureAwait`: async code should be awaited by using `await`.
- Enabling nullable reference types: they must stay disabled in all projects.

### 5. Exceptions & error handling

- Discover the repository's base exception type and use it for custom exceptions.
- If no base exception exists, introduce a domain-appropriate base and inherit from it.
- Avoid throwing or catching `Exception`; catch specific exceptions, and end every catch the way Hard Rule 17 says. A swallowed failure usually hides in the last catch of a chain, after the specific handlers:

```csharp
// Bad: a failed save returns normally, so the caller publishes OrderSaved anyway
public async Task SaveAsync(Order order, CancellationToken cancellationToken)
{
    try
    {
        await _container.ReplaceItemAsync(
            order,
            order.Id,
            new PartitionKey(order.CustomerId),
            new ItemRequestOptions { IfMatchEtag = order.ETag },
            cancellationToken);
    }
    catch (CosmosException ex) when (ex.StatusCode == HttpStatusCode.PreconditionFailed)
    {
        throw new OrderConcurrencyException(order.Id, ex);
    }
    catch (CosmosException ex)
    {
        _logger.LogError(ex, "Saving order [{OrderId}] failed", order.Id);
    }
}

// Good: any other status propagates, so the caller's publish never runs
public async Task SaveAsync(Order order, CancellationToken cancellationToken)
{
    try
    {
        await _container.ReplaceItemAsync(
            order,
            order.Id,
            new PartitionKey(order.CustomerId),
            new ItemRequestOptions { IfMatchEtag = order.ETag },
            cancellationToken);
    }
    catch (CosmosException ex) when (ex.StatusCode == HttpStatusCode.PreconditionFailed)
    {
        throw new OrderConcurrencyException(order.Id, ex);
    }
}
```

- If the repo provides error helpers (for example, `LogAndProcessError`), use them consistently.

### 6. Serialization

- If the repository has `Newtonsoft.Json`, then use it as a source of truth, and avoid using other packages. Otherwise, use `System.Text.Json`.

### 7. Logging

- Always use structured logging with message templates and named placeholders.
- Never use string interpolation inside log messages.
- Use logging scopes when available to enrich context.
- Log messages should be concise but meaningful. Indicating which step of the flow failed, and include available data to facilitate debugging.
- When adding a nullable variable to the log message template, include braces around it, to facilitate the visualization of null/empty variables. Example: `User Name: [{UserName}]`.
- Avoid making the code too verbose by adding too much `LogInformation` entries. Add them when they provide meaningful insights to the flow.
- Check if there's an Error Handling Middleware that logs the errors and avoids double-logging an exception.
    - If the method where the error happened has more details to include in the log message, create an error log with the relevant data.
- Avoid generic error log messages. (I.E: `An error has happened: {ExceptionMessage}`); The error messages must be meaningful and provide insights on what happened.

### 8. HTTP calls to external services (Refit preferred)

- Prefer Refit for HTTP calls to external services. Read `refit-guidelines.md` in this skill folder before you add or change a Refit client.
- If the project has no Refit and the task needs a new HTTP client, add Refit. Name the new package in the handoff. If the repository already has a different typed-client pattern, ask the user.
- Define Refit interfaces under the API clients area and use Refit attributes for routes, bodies, and parameters.
- Register the Refit clients in one extension method, and call it from `Program.cs`. If the repository already has a registration method, use it.
- Set `BaseAddress` from configuration for each client. If the repository has a shared client setup method, use it.
- Every credential the client sends is attached by its registration, never by a method parameter (Hard Rule 18). For client-credentials authentication, use the authentication setup that the repository already has.
    - If the repository has a dedicated authentication package already installed, use it consistently.
    - Otherwise, create an extension method to configure authentication in a centralized place.
- Where each kind of credential attaches:
    - A static key (function key, API key, subscription key): set it with `.ConfigureHttpClient((sp, client) => ...)` on the builder that the Refit registration returns, reading the key from validated options (`IOptions<T>`, §10); the two-argument overload hands the delegate the root service provider ([ConfigureHttpClient](https://learn.microsoft.com/en-us/dotnet/api/microsoft.extensions.dependencyinjection.httpclientbuilderextensions.configurehttpclient)), and `client.DefaultRequestHeaders.Add(...)` is the shape [Make HTTP requests using IHttpClientFactory](https://learn.microsoft.com/en-us/aspnet/core/fundamentals/http-requests) shows for Refit. An Azure Function takes the key in the `x-functions-key` header, which the host accepts in place of the `code` query parameter ([Azure Functions access keys](https://learn.microsoft.com/en-us/azure/azure-functions/function-keys-how-to)).
    - A static key that rotates: a `DelegatingHandler` registered as transient with `AddHttpMessageHandler`, reading `IOptionsMonitor<T>.CurrentValue` inside `SendAsync` so a rotated value takes effect.
    - An expiring or per-user token: a handler that gets it from the token provider the repo already uses (the authentication package or extension above), or Refit's `AddAuthorizationHeaderValueProvider` ([Refit dependency injection](https://www.reactiveui.net/documentation/refit/clients/dependency-injection/)). A token is never stored in options.
- Keep the key out of logs. From .NET 9, IHttpClientFactory redacts every logged header value by default, but any `RedactLoggedHeaders` call replaces that default with its own list, so a client that calls it names the key header too; below .NET 9 the keyed client calls `RedactLoggedHeaders` naming the key header ([.NET 9 breaking change](https://learn.microsoft.com/en-us/dotnet/core/compatibility/networking/9.0/redact-headers)). Never log the options object that holds the key.
- If the repository has retry policies for HTTP clients, apply them. If it has none, see `refit-guidelines.md`.
- Configure request timeouts and shared message handlers centrally when the repo provides them.
- Prefer typed `ApiResponse<T>` when you need to access the body/content returned; If all you need is the status codes and headers, use `IApiResponse` instead.
- Always validate responses with custom methods in the repository, if available. Otherwise, use `EnsureSuccessStatusCode`.
- Rethrow a domain-appropriate exception carrying the request context, and log only what the error-handling middleware can't see (Hard Rule 17, §7).

### 9. Global error handling

When an Error Handling Middleware is present:
- Use single error-handling middleware to capture exceptions and return `ProblemDetails` (dotnet native).
    - Do not include technical details in production. For production only a meaningful error message should be returned.
    - In case of doubt of which environment is being targeted, assume it is production.
- Check `HttpResponse.HasStarted` before writing any error response.
- Map known exception types to consistent status codes and titles.
- Log errors with structured context (method, path, client identifiers) before responding.

### 10. Configuration validation

- Validate configuration at startup with Options `Validate` + `ValidateOnStart`.
- Use reusable validation helpers and clear failure messages.
- Fail fast on invalid configuration; do not defer config errors to runtime.
- All variables read from settings files (`appsettings.json`, `local.settings.json`, etc.) must be validating during startup, as soon as possible, and if missing/invalid,
  follow the repositories pattern to propagate a meaningful error message that will make it clear what is wrong.
- If the repository doesn't have a pattern, throw a domain-appropriate exception instead.

### 11. Dependency injection organization

- Register services via extension methods grouped by concern (DI, HTTP clients, options, etc.).
- Keep `Program.cs` minimal by delegating setup to these extensions.
- Choose explicit lifetimes (`Singleton`, `Scoped`, `Transient`) based on behavior.

### 12. Documentation comments (summary required)

- A summary describes the type or member it sits on: what it represents or does, what its members mean, its constraints. It never says who sends, relays, or consumes it (`brain/knowledge/coding-general.md` ⛔ Hard Rule 9):

```csharp
// Bad: the summary narrates the system around the record
/// <summary>
/// Message the Frontend relays to the order-processing Event Hub function, which stores it in Cosmos.
/// </summary>
public sealed record OrderStatusChanged;

// Good: the summary describes the message
/// <summary>
/// A change to an order's status.
/// </summary>
public sealed record OrderStatusChanged
{
    /// <summary>The order whose status changed.</summary>
    public string OrderId { get; init; }

    /// <summary>The status the order moved to.</summary>
    public OrderStatus Status { get; init; }

    /// <summary>When the change happened, in UTC.</summary>
    public DateTime ChangedAtUtc { get; init; }
}
```

- Every new public class, interface, struct, record, and method must have XML documentation comments.
- Every new internal/private methods or classes should be documented unless the repo explicitly avoids it.
- Use `/// <summary>` on types and members; keep it concise and action-oriented.
- Use `<see cref="..."/>` when referencing other types or members in the summary.
- For orchestration methods, write a high-level overview in the orchestrator summary and put step detail in the called methods.
- Use `<param>` for every parameter and `<returns>` for non-`void` methods.
- Use `<exception cref="...">` for exceptions the method may throw and document the condition.
- Use `<remarks>` for important constraints or non-obvious behavior.
- Keep XML well-formed and place comments directly above the declaration (and above attributes).

### 13. Architecture & design

- Create domain-specific folders for models, requests, responses, and constants when adding new domains.
- Prefer extension methods over helper classes; document extension methods with summaries.
- SQL data access uses Dapper, not hand-rolled ADO.NET command/reader code. EF Core only when an ORM is genuinely warranted, never as the default.

### 14. Testing

Use xUnit with native `Assert` methods and the AAA (Arrange, Act, Assert) pattern. Every test carries all three capitalized `// Arrange` / `// Act` / `// Assert` markers and **no other comments anywhere in the body** (Hard Rule 3): the markers are mandatory, so a test written without them is a violation, not a shortcut. **Moq and FluentAssertions are banned outright** (Hard Rule 2), including in repos that already use them: new tests use native `Assert` and hand-rolled fakes. Deferred-action locals for `Assert.Throws` / `Assert.ThrowsAsync` are `var`, never `Func<Task>`/`Action` (Hard Rule 13), and test dates derive from `DateTime.UtcNow` offsets or the clock that the class already has, never literal calendar dates that rot (Hard Rule 14). Before writing tests, understand the code and the flow it participates in, then plan happy path, sad/broken path, and grounded edge cases; avoid tests that differ only in test data. Test files mirror the source folder structure with a `.Tests` / `Tests.cs` suffix and are never dumped at the test project root, even when you created that project yourself (Hard Rule 11). Coverage should stay at least 90% where ROI justifies it. See `testing-guidelines.md` for `[Theory]`/`TheoryData`, `Faker`/`MockDataGenerators`, `BuildSut` helpers, naming, folder layout, and coverage detail. The new-code quality gate at `scripts/csharp_quality_gate.py` checks diff coverage before handoff (run it with `--skip-mutants`); its mutation half is offered once, as the last step of a full-work task, and runs only on the user's yes and on committed work. See `testing-guidelines.md` §"New-code quality gate".

### 15. NuGet packages

- A package you add or upgrade goes in at the latest stable version compatible with the project's target framework; packages the task doesn't touch stay as they are (`brain/knowledge/coding-general.md` §1).
- Rely on transitive package references. When a project already gets a package through a project reference, do not add a second `PackageReference` for it. Reference each package in one project: the lowest project that needs it ([PackageReference](https://learn.microsoft.com/en-us/nuget/consume-packages/package-references-in-project-files)). This rule is for the library assets of a package. Analyzers, source generators, and build targets do not pass through a project reference by default. A project that needs them references the package itself (`Roslynator.Analyzers` and `Roslynator.Formatting.Analyzers`, §17).
    - Pay attention to the repercussions of moving a package to a more central project, if it doesn't make sense, leave a note on the csproj file explaining why.
    - The only exception to this rule is the following packages: `coverlet.collector`, and `Microsoft.NET.Test.Sdk`. They need to be present on all VSTest-runner test projects (xUnit v2) for the pipelines to work properly. On Microsoft.Testing.Platform (xUnit v3) projects, `coverlet.collector` has no role (coverage comes from an MTP extension) and `Microsoft.NET.Test.Sdk` is optional, with xUnit.net recommending it stay for VSTest and IDE compatibility; see `testing-guidelines.md` §"xUnit v3 and Microsoft.Testing.Platform repos".

### 16. Web API conventions (when applicable)

- Controller actions return `IActionResult`.
- If the API is mature enough to contain an error handling middleware, controllers will orchestrate only; no business logic and no `try/catch`.
    - If no error handling middleware is found, then add a `try/catch` to the endpoint method in a consistent way with other existing endpoints.
- Validate early in controllers; return `400 Bad Request` as soon as possible.
- `GET` returns `200 OK` with data or `204 No Content` when empty.
- `POST` returns `201 Created` with data.
- Do not return status codes inside response bodies.

### 17. Analyzer & tooling expectations

- Respect analyzer severities configured in `.editorconfig`.
- Projects reference `Roslynator.Analyzers` and `Roslynator.Formatting.Analyzers`. In a project that the task creates or edits, add each package that is missing, at its latest stable version. Do not change the version of an existing reference unless the task is an upgrade. RCS0063 is in `Roslynator.Formatting.Analyzers` ([RCS0063](https://josefpihrt.github.io/docs/roslynator/analyzers/RCS0063/)). Without that package, the RCS0063 line of the `.editorconfig` has no effect.
- No analyzer in this toolchain covers file length: the Roslyn code-style rules in `.editorconfig` have none, and neither does Roslynator (the closest, RCS1060 and RCS0056, cover one-type-per-file and line length, not file length). The canonical `.editorconfig` is deliberately left unchanged on this front. File size is enforced by Hard Rule 16 and the new-code quality gate (§18), not by an analyzer, because a repo-wide analyzer rule would fire on every legacy file.

### 18. Quality validation

Before handing off your work:
1. **Walk the Hard Rules list (⛔ section at the top) item by item against your diff.** For each rule, scan the changed lines and fix every violation. This step is mandatory even for small changes; these are the rules that keep regressing. Walk the language-agnostic ⛔ block in `brain/knowledge/coding-general.md` the same way.
2. Run `dotnet format` and fix any reported problems, then run `dotnet format --verify-no-changes`: the check form, which changes nothing and exits non-zero when a file would be reformatted ([dotnet format](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-format)). That second run is the one the verify record's format row carries (`brain/knowledge/task-workflows.md` Stage 2). Fix build, analyzer, and nullable warnings your change introduced in the code; silencing one (an inline or project-level suppression, a relaxed analyzer setting, an operator or cast whose only job is to quiet the compiler) needs one of the three grounds in `brain/knowledge/coding-general.md` ⛔ Hard Rule 13 and an entry in the handoff's suppression list. No ground covers CS8524: Hard Rule 19 bans silencing it.
3. Make sure the code is changed, and the new use-case is covered by unit tests. If there are no tests, create test coverage for it to improve repository maintainability.
4. **Open every test file you added or touched and confirm five things:** each test has its `// Arrange` / `// Act` / `// Assert` markers (Hard Rule 3); the file sits in a folder mirroring its source, not at the test project root (Hard Rule 11); no local spells out a type `var` could infer, `Func<Task> act` included (Hard Rule 13); no literal calendar date sits where a `DateTime.UtcNow` offset or the clock that the class already has belongs (Hard Rule 14); and every catch the diff adds has a test that makes the dependency fail that way and asserts what the caller sees (Hard Rule 17, `brain/knowledge/testing.md` ⛔ Hard Rule 1). These regress the most in test code, so verify them by looking, not by assuming.
5. Run `dotnet test` to make sure you didn't break anything.
6. Run the coverage half of the new-code quality gate (`scripts/csharp_quality_gate.py --skip-mutants` in this skill folder) where the dotnet toolchain is available. The mutation half is not part of this every-change run: on a full-work task, offer it once in the final handoff; it runs on the user's yes and on committed work. See `testing-guidelines.md` §"New-code quality gate". The gate also checks file size (Hard Rule 16): exit code 4 means a new or cap-crossing production file hit the 1,500-line cap. The fix is to split the new code into a new file, not to mass-refactor the existing one; the size phase runs on git and the filesystem alone, so it reports even where the dotnet toolchain is absent.
7. When the change added or upgraded a NuGet package, confirm each one is on the latest stable version compatible with the project (`dotnet list package --outdated` shows what is behind), or give the reason in the summary. Skip this step otherwise: packages the task didn't touch are not checked or updated unless the user asked (`brain/knowledge/coding-general.md` §1).
8. Summarize the change to the user and report any problems, caveats, or warnings with the code change. In the summary, include the skills that were used to solve the request.

### 19. AI guardrails

- Follow existing repository patterns before introducing new abstractions.
- If a rule conflicts, follow the order of precedence defined in `style-guidelines.md` (§9 Precedence order), remembering that the Hard Rules at the top of this skill sit above that entire list.

## When to use this skill

- Writing new C# features, services, or Web APIs
- Refactoring, debugging, or reviewing C# code
- Adding or updating xUnit test coverage
- Any C# task where production-quality, idiomatic .NET code is expected
