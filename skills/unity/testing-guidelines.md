# Unity Testing Guidelines

Engine-specific testing patterns for Unity projects. These complement the general testing principles in `brain/knowledge/testing.md`.

## Test Modes

### Edit Mode Tests (Pure Logic)

No scene required. Use for testing classes that don't depend on MonoBehaviour lifecycle:

```csharp
[Test]
public void CalculateDamage_WithCriticalHit_DoublesBaseDamage()
{
    // Arrange
    var calculator = new DamageCalculator();

    // Act
    var result = calculator.Calculate(baseDamage: 50, isCritical: true);

    // Assert
    Assert.AreEqual(100, result);
}
```

### Play Mode Tests (Runtime Behavior)

For testing MonoBehaviour lifecycle, physics, coroutines, and scene interactions. Configure
serialized-private fields through a public test hook, never through public fields. The
`yield return null` waits one frame for events to process:

```csharp
[UnityTest]
public IEnumerator PlayerHealth_TakeDamage_TriggersDeathAtZero()
{
    // Arrange
    const int lethalDamage = 10;
    var go = new GameObject();
    var health = go.AddComponent<PlayerHealth>();
    health.Initialize(maxHealth: 100, currentHealth: lethalDamage);

    // Act
    health.TakeDamage(lethalDamage);
    yield return null;

    // Assert
    Assert.IsTrue(health.IsDead);

    Object.Destroy(go);
}
```

## Assembly Isolation

- Test assemblies reference production assemblies (not the other way around)
- Create separate assembly definitions: `MyGame.Tests.EditMode.asmdef` and `MyGame.Tests.PlayMode.asmdef`
- Reference only the assemblies you are testing

## Assertions

Use NUnit assertions (Unity's built-in test framework):

```csharp
Assert.AreEqual(expected, actual);
Assert.IsTrue(condition);
Assert.IsNotNull(obj);
Assert.That(value, Is.InRange(0f, 1f));
Assert.Throws<ArgumentException>(() => method.Call(invalidArg));
```

## Testing ScriptableObject Data Integrity

Load the assets via Addressables (never `Resources.Load` in production):

```csharp
[UnityTest]
public IEnumerator WeaponData_AllWeapons_HavePositiveDamage()
{
    // Act
    var handle = Addressables.LoadAssetsAsync<WeaponData>("Weapons", null);
    yield return handle;

    // Assert
    foreach (var weapon in handle.Result)
    {
        Assert.IsTrue(weapon.Damage > 0,
            $"Weapon '{weapon.name}' has non-positive damage: {weapon.Damage}");
    }

    Addressables.Release(handle);
}

[UnityTest]
public IEnumerator LevelConfig_ProgressionOrder_IsSequential()
{
    // Act
    var handle = Addressables.LoadAssetsAsync<LevelConfig>("Levels", null);
    yield return handle;

    var levels = handle.Result.OrderBy(l => l.LevelIndex).ToArray();

    // Assert
    for (var i = 0; i < levels.Length - 1; i++)
    {
        Assert.IsTrue(levels[i].Difficulty <= levels[i + 1].Difficulty,
            $"Level {levels[i].LevelIndex} difficulty exceeds next level");
    }

    Addressables.Release(handle);
}
```

## Testing Component Interactions

Use mock GameObjects to test component relationships. Configure the serialized-private id through
a public test hook, never through a public field:

```csharp
[UnityTest]
public IEnumerator PickupItem_OnTriggerEnter_AddsToInventory()
{
    // Arrange
    const string itemId = "health_potion";
    var player = new GameObject();
    player.AddComponent<BoxCollider>().isTrigger = false;
    var inventory = player.AddComponent<Inventory>();
    var rb = player.AddComponent<Rigidbody>();

    var pickup = new GameObject();
    pickup.AddComponent<BoxCollider>().isTrigger = true;
    var item = pickup.AddComponent<PickupItem>();
    item.Initialize(itemId);

    // Act
    pickup.transform.position = player.transform.position;

    yield return new WaitForFixedUpdate();

    // Assert
    Assert.IsTrue(inventory.HasItem(itemId));

    Object.Destroy(player);
    Object.Destroy(pickup);
}
```

## Performance Considerations

- Profile tests to ensure they don't introduce frame budget issues
- Play Mode tests run in a real game loop -- keep them fast
- Avoid tests that require many frames unless testing time-dependent behavior
- Clean up all created GameObjects with `Object.Destroy()`

## Test-weakening tells

`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3 govern any change to an existing test, and
`brain/knowledge/review-heuristics.md` §Testing ("Test integrity") lists the moves. In Unity they
look like this, on a line the diff adds or changes:

- `[Ignore("...")]` on a test or fixture; on a fixture it ignores every test inside.
- `[Explicit]`: the test runs only when selected by name, so a normal run leaves it out.
- `[Retry(n)]` on a failing test.
- `[UnityPlatform]` with an `include` or `exclude` list that drops the platform CI runs on.
- `LogAssert.ignoreFailingMessages = true`, which stops unexpected error logs from failing the
  test.
- Command line: a `-testFilter` or `-testCategory` the baseline didn't have (both negate with
  `!`), or a `-testPlatform` that drops Edit Mode or Play Mode.

Each is a ledger entry with a disposition and a ground, or it doesn't happen. Reference: NUnit's
[Ignore](https://docs.nunit.org/articles/nunit/writing-tests/attributes/ignore.html),
[Explicit](https://docs.nunit.org/articles/nunit/writing-tests/attributes/explicit.html), and
[Retry](https://docs.nunit.org/articles/nunit/writing-tests/attributes/retry.html) attributes;
the Unity Test Framework's
[UnityPlatform](https://docs.unity3d.com/Packages/com.unity.test-framework@1.4/manual/reference-attribute-unityplatform.html),
[command line](https://docs.unity3d.com/Packages/com.unity.test-framework@1.4/manual/reference-command-line.html),
and [LogAssert](https://docs.unity3d.com/Packages/com.unity.test-framework@1.4/manual/reference-custom-assertion.html)
pages.

## Key Principles

- Use Edit Mode tests for pure logic (faster, no scene overhead)
- Use Play Mode tests only when you need MonoBehaviour lifecycle or physics
- Always clean up instantiated GameObjects after tests
- Test ScriptableObject data integrity to catch configuration errors
- Keep test assemblies separate from production assemblies
- Avoid testing Unity engine behavior -- focus on your game logic
