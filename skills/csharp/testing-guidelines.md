# C# testing guidelines

Framework-specific testing patterns for C#/.NET applications. These complement the general testing principles in `brain/knowledge/testing.md`.

## Framework & assertions

- **xUnit** as the test framework
- Use native `Assert` methods (Assert.Equal, Assert.True, Assert.Throws, etc.)

## ⛔ Banned libraries: Moq & FluentAssertions

**Never use Moq or FluentAssertions. No exceptions, ever.**

- If the repo already uses them, that changes nothing: do not add a single new usage. Write new tests with native xUnit `Assert` and hand-rolled test doubles. Leave existing tests alone unless asked to migrate them.
- Instead of Moq, write a small fake/stub class implementing the interface (see the `BuildSut` example below). Fakes are a few lines, debuggable, and don't hide behavior behind setup expressions.
- Instead of FluentAssertions, use the native `Assert` equivalent (`result.Should().Be(x)` → `Assert.Equal(x, result)`).

## Comments in tests

Every test body carries all three AAA markers (`// Arrange`, `// Act`, `// Assert`) and no other comment. The markers are required, not optional: a test written with none of them is as wrong as one with an explanatory comment. They are also the **only** comments allowed. Never add comments explaining what the test is doing or why: the test name states the scenario and expectation, and the test body must be simple enough to read without narration. If a test feels like it needs an explanatory comment, that's a signal to simplify the test, not to comment it.

## Test structure

### AAA pattern with capitalized comments

```csharp
[Fact]
public void CalculateTotal_WithDiscount_ReturnsReducedPrice()
{
    // Arrange
    var order = BuildSut();
    order.AddItem(new OrderItem("Widget", 100m));

    // Act
    var total = order.CalculateTotal(discountPercent: 10);

    // Assert
    Assert.Equal(90m, total);
}
```

All three markers appear in every test, capitalized, with a space between the comment slashes and the word (`// Arrange`, `// Act`, `// Assert`). A test that omits them is not following this pattern, regardless of how clean the body looks.

### Exception assertions

The deferred-action local is `var`, never an explicit delegate type (Hard Rule 13). The compiler
infers the lambda's natural delegate type (C# 10+), so `Func<Task> act = ...` and `Action act = ...`
spell out what `var` already carries, and repos full of explicit types don't change that for new code:

```csharp
[Fact]
public async Task UpdateDocument_WithArchivedDocument_ThrowsDocumentArchivedException()
{
    // Arrange
    var sut = BuildSut();
    var document = MockDataGenerators.ArchivedDocument();

    // Act
    var act = () => sut.UpdateDocumentAsync(document, CancellationToken.None);

    // Assert
    await Assert.ThrowsAsync<DocumentArchivedException>(act);
}
```

### Failure paths

Every catch you add has a test that drives it (`brain/knowledge/testing.md` ⛔ Hard Rule 1,
SKILL.md Hard Rule 17). Test each catch at the layer it lives in. A service that calls
`IOrderRepository` only needs `SaveAsync` to fail, whatever the exception, so its test fakes the
repository throwing and asserts both halves of the failure: the caller gets the exception, and the
success side effect never happened.

```csharp
[Fact]
public async Task CompleteOrder_WhenSaveFails_ThrowsAndPublishesNothing()
{
    // Arrange
    var repository = new FakeOrderRepository { SaveFailure = new OrderStoreException("Saving the order failed") };
    var publisher = new FakeEventPublisher();
    var sut = BuildSut(repository, publisher);
    var order = MockDataGenerators.Order();

    // Act
    var act = () => sut.CompleteOrderAsync(order, CancellationToken.None);

    // Assert
    await Assert.ThrowsAsync<OrderStoreException>(act);
    Assert.Empty(publisher.Published);
}
```

```csharp
private sealed class FakeOrderRepository : IOrderRepository
{
    public Exception SaveFailure { get; init; }

    public Task SaveAsync(Order order, CancellationToken cancellationToken)
    {
        return SaveFailure is null ? Task.CompletedTask : Task.FromException(SaveFailure);
    }
}

private sealed class FakeEventPublisher : IEventPublisher
{
    private readonly List<object> _published = [];

    public IReadOnlyList<object> Published => _published;

    public Task PublishAsync(object message, CancellationToken cancellationToken)
    {
        _published.Add(message);
        return Task.CompletedTask;
    }
}
```

The repository's own catches sit on `Container` calls, and `Container` is an abstract class too
wide to fake by hand, so its arms are driven by an integration test against the Cosmos emulator
(the azure-cosmos skill), run in the same `dotnet test` the coverage gate measures. For the
`SaveAsync` in SKILL.md §5, a replace on an id that doesn't exist returns 404, which the 412
filter doesn't match, so the `CosmosException` propagates; a replace carrying a stale ETag returns
412, which becomes the concurrency exception
([Cosmos DB status codes](https://learn.microsoft.com/en-us/rest/api/cosmos-db/http-status-codes-for-cosmosdb)).
The 412 test needs an emulator or test account that honors ETag conditions: the Linux vNext
emulator's feature table doesn't document If-Match, and it doesn't enforce authentication either,
so an auth failure can't be driven there
([vNext emulator](https://learn.microsoft.com/en-us/azure/cosmos-db/emulator-linux)).

Credential handling is tested on the outgoing request, never on an interface signature
(`brain/knowledge/coding-general.md` ⛔ Hard Rule 11). Generate the key in the test
(`var key = Guid.NewGuid().ToString("N");`) and assert the request carries it in the header and
nowhere in the URL. A `DelegatingHandler` is driven alone: give it a capturing inner handler and
send through `new HttpMessageInvoker(new FunctionKeyHandler(options) { InnerHandler = capturing })`.
A header set in `ConfigureHttpClient` is driven through the project's own registration extension:
call it on a `ServiceCollection`, then, after the registration call, swap the primary handler for
the capturing one with
`services.ConfigureAll<HttpClientFactoryOptions>(o => o.HttpMessageHandlerBuilderActions.Add(b => b.PrimaryHandler = capturing))`
([HttpMessageHandlerBuilderActions](https://learn.microsoft.com/en-us/dotnet/api/microsoft.extensions.http.httpclientfactoryoptions.httpmessagehandlerbuilderactions)),
resolve the Refit interface, and call it. That asserts what your registration produces, which is
your code rather than framework wiring. A test on Refit 18.3.0 confirmed the swap for
`AddRefitGeneratedClient<T>` without a key. That test did not cover a keyed client or
`AddRefitClient`.

### Test naming convention

```
{Method}_{Action}_{ExpectedResult}
```

Examples:
- `GetUser_WithValidId_ReturnsUser`
- `CreateOrder_WithEmptyCart_ThrowsInvalidOperationException`
- `CalculateShipping_InternationalAddress_AppliesInternationalRate`

### Test file naming

- Same as the tested file + `Tests.cs`
- Example: `OrderService.cs` -> `OrderServiceTests.cs`

## Data-driven tests

### [Theory] with TheoryData<T>

```csharp
[Theory]
[MemberData(nameof(TheoryDataGenerator.ValidEmailAddresses), MemberType = typeof(TheoryDataGenerator))]
public void Validate_ValidEmail_ReturnsTrue(string email)
{
    // Arrange
    var validator = BuildSut();

    // Act
    var result = validator.Validate(email);

    // Assert
    Assert.True(result);
}
```

### TheoryDataGenerator class

```csharp
public static class TheoryDataGenerator
{
    public static TheoryData<string> ValidEmailAddresses => new()
    {
        "user@example.com",
        "first.last@domain.org",
        "user+tag@example.co.uk",
    };
}
```

- If no `TheoryDataGenerator` or `MockDataGenerators` class exists in the test project, place generators under the `#region Test Helpers` region at the end of the test file.

## Realistic test data

- Use **Faker** (Bogus library) in `MockDataGenerators` for generating realistic test data
- Hardcoded test values used more than once should be extracted to a `const` with a meaningful name

```csharp
private const string ValidCustomerEmail = "testcustomer@example.com";
private const decimal StandardShippingRate = 5.99m;
```

### Dates & times

Test dates derive from the clock, relative to now (Hard Rule 14). A hard-coded calendar date
changes scenario as real time passes: what was "issued last month" when the test was written is
"issued years ago" later, and the test quietly stops covering what its name claims.

```csharp
// Good: stays "30 days old" no matter when the suite runs
var issuedAt = DateTime.UtcNow.AddDays(-30);

// Bad: rots; the scenario this exercises drifts further into the past every day
var issuedAt = new DateTime(2024, 1, 15);
```

Code that needs the current time reads `DateTime.UtcNow` or `DateTimeOffset.UtcNow` directly
(Hard Rule 14). The class injects no clock for that read:

```csharp
// Bad: a `TimeProvider` injected only to read the current time
/// <summary>
/// Writes audit entries to the audit store.
/// </summary>
public sealed class AuditWriter(IAuditStore store, TimeProvider timeProvider)
{
    /// <summary>
    /// Saves an entry for the action, stamped with the current UTC time.
    /// </summary>
    /// <param name="action">The action that the entry records.</param>
    /// <param name="cancellationToken">The token that cancels the save.</param>
    /// <returns>A task that completes when the store has the entry.</returns>
    public Task WriteAsync(string action, CancellationToken cancellationToken)
    {
        var entry = new AuditEntry { Action = action, CreatedAt = timeProvider.GetUtcNow() };
        return store.SaveAsync(entry, cancellationToken);
    }
}

// Good: the class reads the current time directly
/// <summary>
/// Writes audit entries to the audit store.
/// </summary>
public sealed class AuditWriter(IAuditStore store)
{
    /// <summary>
    /// Saves an entry for the action, stamped with the current UTC time.
    /// </summary>
    /// <param name="action">The action that the entry records.</param>
    /// <param name="cancellationToken">The token that cancels the save.</param>
    /// <returns>A task that completes when the store has the entry.</returns>
    public Task WriteAsync(string action, CancellationToken cancellationToken)
    {
        var entry = new AuditEntry { Action = action, CreatedAt = DateTimeOffset.UtcNow };
        return store.SaveAsync(entry, cancellationToken);
    }
}
```

A test controls time in one of three ways. None of the three ways needs a clock abstraction.

The first way is values relative to now. Build the arrangement from offsets of `DateTime.UtcNow`,
as in the first example of this section. When the code stamps the current time, read the clock
before the act and after the act. Then assert that the stamp is between the two reads.
`Assert.InRange` includes the two ends of the range:

```csharp
[Fact]
public async Task Write_WithAction_StampsCurrentTime()
{
    // Arrange
    const string action = "order-approved";
    var store = new FakeAuditStore();
    var sut = new AuditWriter(store);
    var before = DateTimeOffset.UtcNow;

    // Act
    await sut.WriteAsync(action, CancellationToken.None);
    var after = DateTimeOffset.UtcNow;

    // Assert
    Assert.InRange(store.LastSaved.CreatedAt, before, after);
}
```

The second way is the instant as a parameter. Read the signature before deciding how the test
controls time. When the method already takes the
instant as a parameter (`DateOnly day`, `DateTime asOf`), the test passes it and nothing is
injected. A `day ?? DateOnly.FromDateTime(DateTime.UtcNow)` fallback that every production caller
bypasses is the thing to remove (make the parameter required, and let the test that covered the
fallback go with it), never a reason to add a clock beside the parameter:

```csharp
// Good: the method takes the instant; the test passes it
var yesterday = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(-1));
var report = sut.Create(items, yesterday);

// Bad: a clock abstraction added beside a parameter that already carries the instant
var sut = new ReportBuilder(new FakeTimeProvider(DateTimeOffset.UtcNow.AddDays(-1)));
```

When a test needs an exact instant or a boundary (the end of a month, a leap day, an exact expiry,
a timeout arm), the method that holds the logic takes the instant or the duration as a parameter.
The production caller passes `DateTime.UtcNow`, and the test passes the exact value:

```csharp
var isExpired = TokenPolicy.IsExpired(token.ExpiresAtUtc, DateTime.UtcNow);
```

```csharp
[Fact]
public void IsExpired_AtExpiryInstant_ReturnsTrue()
{
    // Arrange
    var expiresAtUtc = DateTime.UtcNow.AddHours(1);

    // Act
    var isExpired = TokenPolicy.IsExpired(expiresAtUtc, nowUtc: expiresAtUtc);

    // Assert
    Assert.True(isExpired);
}
```

The third way is a tolerance assertion. When the expected value is an offset from now, compare the
two values with a tolerance. The tolerance is a named `static readonly TimeSpan`:

```csharp
private static readonly TimeSpan ClockTolerance = TimeSpan.FromSeconds(5);

[Fact]
public void CreateToken_WithDefaultLifetime_ExpiresInOneHour()
{
    // Arrange
    var sut = BuildSut();
    var expectedExpiry = DateTimeOffset.UtcNow.AddHours(1);

    // Act
    var token = sut.CreateToken();

    // Assert
    Assert.Equal(expectedExpiry, token.ExpiresAt, ClockTolerance);
}
```

`Assert.InRange` and the tolerance overload of `Assert.Equal` are on the xUnit v3 page
([Assert](https://api.xunit.net/v3/3.2.2/Xunit.Assert.html)). In an xUnit v2 project, make sure
that each one compiles before you rely on it.

Three notes apply to these tests:

- A value that went through a store can lose precision. Truncate the lower bound the same way, or
  use the tolerance form.
- `DateTime` comparison ignores `Kind`
  ([DateTime.CompareTo](https://learn.microsoft.com/en-us/dotnet/api/system.datetime.compareto)).
  Assert `DateTimeKind.Utc` on a `DateTime` stamp, or use `DateTimeOffset`.
- Keep relative values far from a boundary such as midnight.

A new `TimeProvider` is for two cases only (Hard Rule 14). The first case is a distributed system
that works under NTP. The second case is a complex multi-time-zone system where a few extension
methods on `DateTime` are not enough. A case applies only when the repository or the user states
it. For a timer, a delay, or a framework API that takes a `TimeProvider`, ask the user before you
add one.

A class that already has a clock injected uses that clock, and its test fakes that clock. Never
add a clock for `UtcNow` alone, and never remove a clock that exists. For a `TimeProvider`, the
fake is `FakeTimeProvider` from the package `Microsoft.Extensions.TimeProvider.Testing`
([FakeTimeProvider](https://learn.microsoft.com/en-us/dotnet/api/microsoft.extensions.time.testing.faketimeprovider)).

A fixed literal date is right only
when that exact value is the behavior under test (a leap-day boundary, the precise input from a
regression); extract it to a `static readonly` field whose name states the reason:

```csharp
private static readonly DateTime LeapDayBoundary = new(2024, 2, 29);
```

## Test helpers

Place helper methods, fakes, and data generators at the bottom of the test file within a region. Dependencies are satisfied with hand-rolled fakes implementing the interfaces (never Moq):

```csharp
#region Test Helpers

private static OrderService BuildSut(IOrderRepository repository = null)
{
    return new OrderService(
        repository ?? new FakeOrderRepository(),
        NullLogger<OrderService>.Instance);
}

private sealed class FakeOrderRepository : IOrderRepository
{
    private readonly List<Order> _savedOrders = [];

    public IReadOnlyList<Order> SavedOrders => _savedOrders;

    public Task SaveAsync(Order order, CancellationToken cancellationToken)
    {
        _savedOrders.Add(order);
        return Task.CompletedTask;
    }
}

#endregion
```

Fakes stay minimal: implement only what the tests exercise, expose captured state through simple properties, and let the test assert on that state with native `Assert`. For `ILogger<T>`, use `NullLogger<T>.Instance` unless log output is the behavior under test.

## Project structure

- Mirror the production folder structure in `*.Tests` projects; never flatten every test file into the project root (Hard Rule 11).
- Example: `src/MyApp.Domain/Services/OrderService.cs` -> `tests/MyApp.Domain.Tests/Services/OrderServiceTests.cs`
- This holds when you scaffold the test project yourself. An empty project has no folders to copy, which is exactly when files end up at the root by default; create the mirrored folders (`Services/`, and so on) as you add each test file instead.

## Coverage & quality

- Target **90%+** code coverage (but consider ROI -- don't test trivial getters/setters)
- Always run `dotnet test` before handoff and report what it shows. A red test is fixed in the code or reported red; it is never skipped, deleted, or loosened to make the run pass (`brain/knowledge/testing.md` ⛔ Hard Rule 2)
- Every new feature or bug fix must include corresponding tests

## Test-weakening tells

`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3 govern any change to an existing test, and
`brain/knowledge/review-heuristics.md` §Testing ("Test integrity") lists the moves. In xUnit they
look like this, on a line the diff adds or changes:

- `Skip` set on `[Fact]` or `[Theory]`, or on a `TheoryDataRow`.
- `SkipWhen` or `SkipUnless` on the attribute (xUnit v3; each names a static bool property).
- `Assert.Skip`, `Assert.SkipWhen`, or `Assert.SkipUnless` in the test body (xUnit v3).
- An `[InlineData]` row or a `TheoryData` entry removed.
- A filter on the `dotnet test` command that the baseline didn't have: a `--filter-not-*` or
  narrower `--filter-*` switch on an MTP repo, a VSTest `--filter` expression on a v2 repo (both
  in the MTP section below), or a single project where the baseline ran the solution.
- `--cov-threshold` or `--exclude` passed to the quality gate where the baseline had none.
  `--skip-mutants` at handoff is this skill's own documented flow and is no tell.

Each is a ledger entry with a disposition and a ground, or it doesn't happen. Reference: the
skip assertions and attribute properties at <https://xunit.net/docs/getting-started/v3/whats-new>.

## xUnit v3 and Microsoft.Testing.Platform repos

xUnit v2 projects run on VSTest, the long-time default `dotnet test` engine. xUnit v3 projects build
self-executing test hosts on Microsoft.Testing.Platform (MTP), and the two engines share the
`dotnet test` command without sharing its argument surface. Detect the engine before choosing flags:
an MTP repo references `xunit.v3` packages and usually opts into the .NET 10 SDK's MTP mode of
`dotnet test` via `global.json`:

```json
{
  "test": {
    "runner": "Microsoft.Testing.Platform"
  }
}
```

On an MTP repo:

- Run tests with plain `dotnet test`, one project or solution per invocation. The documented forms
  are `dotnet test --project <csproj>`, `--solution <sln>`, and `--test-modules <dll glob>`;
  arguments for the test host itself go after `--`. Unrecognized tokens interleaved with recognized
  options can change meaning (a documented parser quirk), so one stray flag can break an otherwise
  working run.
- Read the exit code before diagnosing: exit 5 means the command-line arguments were invalid; exit 8
  means zero tests were discovered. The console can print a "zero tests ran" banner on an exit-5
  run, so the banner alone proves nothing. Treat exit 5 as an invocation bug: strip every flag,
  retry bare `dotnet test` on one project, then add flags back one at a time. Never conclude the
  runner or the v3 migration is broken from a single failing invocation, and never bypass
  `dotnet test` by running the built host with `dotnet exec <dll>`: that skips restore and build and
  can execute stale code.
- VSTest-era flags don't carry over: no `--collect:"XPlat Code Coverage"`, no `--settings`, no
  VSTest `--filter` syntax. xUnit v3 filters with its own switches: `--filter-class`,
  `--filter-method`, `--filter-namespace`, `--filter-trait` (each with a `--filter-not-*` twin),
  and `--filter-query` for the v3 query language, as in
  `dotnet test -- --filter-query /[category=fast]`.
- Coverage under MTP comes from an MTP extension, never the coverlet data collector. Two are
  documented: `Microsoft.Testing.Extensions.CodeCoverage`
  (`dotnet test -- --coverage --coverage-output-format cobertura`; formats `coverage`, `xml`,
  `cobertura`) and `coverlet.MTP` (`dotnet test -- --coverlet --coverlet-output-format lcov`;
  formats `json`, `lcov`, `opencover`, `cobertura`, `teamcity`).
- `coverlet.collector` (SKILL.md §15) is a VSTest data collector with no role under MTP.
  `Microsoft.NET.Test.Sdk` and `xunit.runner.visualstudio` are optional on an MTP-only project,
  and xUnit.net recommends leaving them in place because VSTest mode and IDE test runners still
  need them. Removing them is its own decision, never a side effect of other work.
- The new-code quality gate below assumes the VSTest collector; on an MTP repo, produce the lcov
  file with `coverlet.MTP` (`--coverlet-output-format lcov`) and hand it to the gate via
  `--lcov-file`.

Reference: the two `dotnet test` modes and the migration list at
<https://learn.microsoft.com/en-us/dotnet/core/testing/unit-testing-with-dotnet-test>, exit codes at
<https://learn.microsoft.com/en-us/dotnet/core/testing/microsoft-testing-platform-troubleshooting>,
xUnit v3 switches and package guidance at
<https://xunit.net/docs/getting-started/v3/microsoft-testing-platform>, the query filter language at
<https://xunit.net/docs/query-filter-language>, and the coverage extensions at
<https://learn.microsoft.com/en-us/dotnet/core/testing/microsoft-testing-platform-code-coverage>.

## New-code quality gate

`scripts/csharp_quality_gate.py` in this skill folder gates the lines a branch adds, diffing the
merge base against the working tree so uncommitted work is checked too. It runs a file-size check
and two tool-backed gates:

- A **file-size phase** grades new and cap-crossing production files against the per-language tiers
  in `brain/knowledge/coding-general.md` §3 (C#: warn at 700 lines, fail at the 1,500 cap). It
  keeps test files warn-only, skips generated `.Designer.cs` files outright, folds in untracked
  `.cs` files as new, and needs only git and the filesystem, so it runs first and reports even
  where dotnet is absent. New files and pre-existing files a change pushes to the cap fail; an
  already-oversized file only warns, with a message to route new code into a new file. See
  `brain/knowledge/coding-general.md` §3 for the tiers and the split-don't-refactor policy.
- `dotnet test` with the coverlet collector (`--collect:"XPlat Code Coverage;Format=lcov"`)
  answers quantity: which added lines execute under tests. The script intersects the lcov output
  with the added lines and enforces a threshold, default 90% of new coverable lines.
- Stryker.NET (`dotnet stryker --since:<merge-base>`) answers quality: it mutates only the changed
  code and fails when the scoped mutation score drops below 100, meaning the code could be broken
  without any test noticing.

The threshold is a detection signal: do not add tests only
to move the number. A failing gate means "look at what is untested and decide", never "pad until
green". The decision is between writing the missing test and reporting the gap to the user;
lowering `--cov-threshold` or adding an `--exclude` to pass is a weakening move that needs a
ledger entry and a ground (`brain/knowledge/testing.md` ⛔ Hard Rule 3).

The two halves run at different times. While iterating, after each fix, and at handoff, run only
the coverage half (`--skip-mutants`). The mutation half is the last step of a medium or large
change, never part of each round: offer it once, in the final handoff of a full-work task
(`brain/knowledge/task-workflows.md`, "Choosing a workflow") after the review has come back clean,
and don't raise it on a lightweight change unless the user asks. Clean means APPROVED, or CONCERNS
resting only on findings marked for the user. The handoff carries one line beside its Verify
block, `mutation: not run: <reason>` (for the offer, `offered, waiting for the user`); a run after
the user's yes replaces that line with the gate's own result. It runs only on the user's yes and
on committed work. The commit follows `brain/knowledge/coding-general.md` §9: it is the user's
unless they granted it, and it is never made just to satisfy the gate. Then run the gate without
`--skip-mutants`. A surviving mutant is fixed with a test or a code change, which is a new diff:
the verify gate and the review run on it again.

### Install

The script is Python 3, standard library only. The coverlet collector is already on every test
project per SKILL.md section 15 (`coverlet.collector` plus `Microsoft.NET.Test.Sdk`), so only
Stryker installs once per machine:

```bash
dotnet tool install -g dotnet-stryker
```

A repo-local install (`dotnet new tool-manifest` then `dotnet tool install dotnet-stryker`) works
too; the gate runs it as `dotnet stryker` either way. Stryker itself needs the .NET 10 runtime or
newer, whatever the target app targets.

The install is the user's act either way: when Stryker is missing, hand the user the command
instead of running it yourself (`coding-general.md` ⛔ Hard Rule 7).

### Running the gate

Run it from anywhere inside the target repo; `<skill-set>` is the folder this skill set lives in,
the one holding `skills/`:

```bash
python <skill-set>/skills/csharp/scripts/csharp_quality_gate.py
```

The base ref defaults to `origin/HEAD`, then `main`, then `master`; `--base <ref>` overrides it.
`--skip-mutants` runs only the coverage gate (the file-size phase always runs), for quick
iteration. `--cov-threshold <pct>` and the repeatable `--exclude <glob>` adjust the coverage policy
(test/tests/`*.Tests` path segments and `*Tests.cs` / `*.Designer.cs` basenames are excluded by
default, case-insensitively). `--exclude` also drops a file from the file-size gate; the size gate
already skips `*.Designer.cs`, so point `--exclude` at other generated trees, for example
`--exclude Migrations/*` for EF Core migrations.
`--test-target <path>` is handed to `dotnet test` and defaults to `.`, which requires a project or
solution file at the repo root; point it at your solution or test project otherwise.
`--lcov-file <path>` consumes a pre-generated lcov file instead of running `dotnet test`.
`--stryker-dir <path>` is the directory the gate runs `dotnet stryker` from; Stryker requires the
test project directory. `--stryker-solution <path>` switches to full-solution mutation scope
instead: the gate runs Stryker from the solution file's directory with `--solution`, and the flag
cannot be combined with `--stryker-dir`.

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | all gates pass |
| 2 | coverage gate failed |
| 3 | mutation gate failed |
| 4 | file-size gate failed (a new or cap-crossing production file hit the 1,500-line cap) |
| 64 | usage error |
| 70 | an underlying tool ran and failed: broken build, failing test run, no completed report |
| 78 | environment not ready: tool missing, not a git repo, base ref unresolvable |

All phases run and report before the process exits; when several fail the precedence is 2
(coverage) > 3 (mutation) > 4 (file size). Codes 2, 3, and 4 mean the new code is undertested or
oversized; 70 means the build or suite is broken. A CI consumer should keep those remediation
paths separate.

### Runtime and caveats

- Mutation testing runs a build plus a test run per mutant: minutes, not seconds, even scoped with
  `--since`. Iterate with `--skip-mutants`; the full gate waits for the user's yes and committed work.
- The gate assumes the VSTest runner, the current `dotnet test` default; the coverlet collector is
  a VSTest data collector, so a repo switched to Microsoft.Testing.Platform via `global.json`
  needs the `--lcov-file` escape hatch (see "xUnit v3 and Microsoft.Testing.Platform repos" above).
- The collector writes `coverage.info` into a per-run subfolder of the results directory with
  absolute source paths; the gate finds it by lcov grammar, not by name, and normalizes the paths.
- A changed `.cs` file with no coverage record at all counts as fully uncovered rather than being
  dropped from the ratio: in .NET that shape usually means no test project references the file's
  project, so the collector never saw it. The one carve-out is files whose type declarations are
  all interfaces, enums, or delegates; they compile to no method bodies, emit no coverage record,
  and are reported as non-coverable instead. The carve-out keys on type declarations, not member
  bodies, so an interface file carrying C# 8 default or static member implementations inside an
  unreferenced project is still classified non-coverable; when such a file matters, reference its
  project from a test project so the collector instruments it.
- Stryker's `--since` documentation promises scoping to "code changes" without stating the
  granularity; treat it as at least file-level. Whether uncommitted working-tree changes are
  covered by `--since` is unverified, so the gate warns up front on a dirty tree: the mutation
  verdict is only trustworthy once the user has committed the work.
- A single Stryker run from one test project directory mutates only the production projects that
  test project references. On a branch that changes more than one project the gate warns and
  points at `--stryker-solution`, which analyzes the whole solution.
- The gate pins Stryker's thresholds on the command line (`--break-at 100` and friends); CLI
  values override a repo-local `stryker-config.json`.
- Mutation verdicts come from Stryker's exit code plus the presence of its JSON report under the
  gate's output directory (`reports/mutation-report.json` in current Stryker); the report is an
  existence signal, never parsed. Survivors are read from the cleartext output streamed above.
- Untracked files are invisible to `git diff` and so to both gates. The preflight warning names
  them; making them visible takes a git write (a commit, or `git add -N <file>`), which is the
  user's to run, so ask them first.
- Child-process output streams to stderr raw and unsanitized, by design; only the script's own
  report on stdout strips control sequences from echoed source lines.
- When the gate exits 2, 3, or 70, the temp directory (test results, Stryker output) is retained and its path printed.
  Delete it freely once inspected; CI runners should clean these up between runs.

### Trust boundary

Running the gate builds and runs the target repo's code: MSBuild tasks, analyzers, and tests all
execute on your machine, and the repo under test produces the very data the gate judges it by.
The gate's checks defend against careless code, not hostile code. Point it only at a repo you
would run `dotnet test` in; for untrusted code, use an isolated environment.
