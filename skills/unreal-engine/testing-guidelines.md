# Unreal Engine testing guidelines

Engine-specific testing patterns for Unreal Engine projects. These complement the general testing principles in `brain/knowledge/testing.md`.

## Automation Framework

### FAutomationTestBase

The core testing framework in Unreal Engine:

```cpp
IMPLEMENT_SIMPLE_AUTOMATION_TEST(FDamageCalculationTest,
    "Game.Combat.DamageCalculation",
    EAutomationTestFlags::ApplicationContextMask | EAutomationTestFlags::ProductFilter)

bool FDamageCalculationTest::RunTest(const FString& Parameters)
{
    // Arrange
    FDamageParams Params;
    Params.BaseDamage = 100.f;
    Params.DamageMultiplier = 1.5f;

    // Act
    float Result = UDamageCalculator::CalculateDamage(Params);

    // Assert
    TestEqual(TEXT("Damage should be base * multiplier"), Result, 150.f);

    return true;
}
```

### Complex Automation Tests

```cpp
IMPLEMENT_COMPLEX_AUTOMATION_TEST(FInventorySystemTest,
    "Game.Inventory.AddRemoveItems",
    EAutomationTestFlags::ApplicationContextMask | EAutomationTestFlags::ProductFilter)

void FInventorySystemTest::GetTests(TArray<FString>& OutBeautifiedNames,
                                     TArray<FString>& OutTestCommands) const
{
    OutBeautifiedNames.Add(TEXT("Add Single Item"));
    OutTestCommands.Add(TEXT("AddSingle"));

    OutBeautifiedNames.Add(TEXT("Add Stack Overflow"));
    OutTestCommands.Add(TEXT("AddOverflow"));
}

bool FInventorySystemTest::RunTest(const FString& Parameters)
{
    FInventory Inventory(/* MaxStackSize */ 10);

    if (Parameters == TEXT("AddSingle"))
    {
        Inventory.AddItem(TEXT("Potion"), 1);
        TestEqual(TEXT("One item should be stored"), Inventory.GetItemCount(TEXT("Potion")), 1);
    }
    else if (Parameters == TEXT("AddOverflow"))
    {
        Inventory.AddItem(TEXT("Potion"), 11);
        TestEqual(TEXT("Stack should stop at its limit"), Inventory.GetItemCount(TEXT("Potion")), 10);
    }
    return true;
}
```

## Functional Tests

For gameplay verification in a live world context:

```cpp
UCLASS()
class AFunctionalTest_PlayerSpawn : public AFunctionalTest
{
    GENERATED_BODY()

public:
    virtual void StartTest() override
    {
        Super::StartTest();

        APlayerCharacter* Player = GetWorld()->SpawnActor<APlayerCharacter>();
        if (!AssertIsValid(Player, TEXT("Player should spawn"), this))
        {
            FinishTest(EFunctionalTestResult::Failed, TEXT("Player did not spawn"));
            return;
        }
        AssertTrue(Player->IsAlive(), TEXT("Player should be alive"), this);

        FinishTest(EFunctionalTestResult::Succeeded, TEXT("Player spawn test passed"));
    }
};
```

## Unit tests for pure C++ logic

Test pure C++ logic without engine dependencies where possible:

```cpp
IMPLEMENT_SIMPLE_AUTOMATION_TEST(FPathfindingTest,
    "Game.AI.Pathfinding.BasicPath",
    EAutomationTestFlags::ApplicationContextMask | EAutomationTestFlags::ProductFilter)

bool FPathfindingTest::RunTest(const FString& Parameters)
{
    FGridGraph Graph(10, 10);
    TArray<FIntPoint> Path = Graph.FindPath(FIntPoint(0, 0), FIntPoint(9, 9));

    TestTrue(TEXT("Path should not be empty"), Path.Num() > 0);
    TestEqual(TEXT("Path should end at target"), Path.Last(), FIntPoint(9, 9));

    return true;
}
```

## Blueprint testing via an Automation Test

```cpp
IMPLEMENT_SIMPLE_AUTOMATION_TEST(FBlueprintFunctionTest,
    "Game.Blueprints.UtilityFunctions",
    EAutomationTestFlags::ApplicationContextMask | EAutomationTestFlags::ProductFilter)

bool FBlueprintFunctionTest::RunTest(const FString& Parameters)
{
    UBlueprint* BP = LoadObject<UBlueprint>(nullptr,
        TEXT("/Game/Blueprints/BP_GameUtilities.BP_GameUtilities"));
    TestNotNull(TEXT("Blueprint should load"), BP);
    if (BP == nullptr)
    {
        return false;
    }

    UObject* CDO = BP->GeneratedClass->GetDefaultObject();
    TestNotNull(TEXT("Blueprint CDO should be valid"), CDO);

    return true;
}
```

## Network testing

Test with multiple PIE (Play In Editor) instances:

- Use dedicated multiplayer test maps
- Verify property replication with authority checks
- Test RPC execution on server vs client

## Gauntlet for CI/CD

Gauntlet enables running automation tests from the command line for CI/CD integration:

```bash
# Run from Engine/Build/BatchFiles under the engine root. On Windows the script is RunUAT.bat.

# Run a test in the editor
./RunUAT.sh RunUnreal -test=UE.EditorAutomation -runtest=Game.Combat.DamageCalculation -project=<path to uproject> -build=editor

# Run it in a packaged game
./RunUAT.sh RunUnreal -test=UE.TargetAutomation -runtest=Game.Combat.DamageCalculation -project=<path to uproject> -build=<path to packaged game>

# Run it on a target device
./RunUAT.sh RunUnreal -test=UE.TargetAutomation -runtest=Game.Combat.DamageCalculation -project=<path to uproject> -build=<path to packaged game> -platform=<platform> -device=<ip>:<platform>
```

## Performance tests

Capture performance metrics with the `PerfFilter` automation flag and latent commands: one loads the map, one waits for streaming to finish, and one captures frame-time stats over N frames. Then assert the frame time stays within budget.

## Test-weakening tells

`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3 govern any change to an existing test, and
`brain/knowledge/review-heuristics.md` §Testing ("Test integrity") lists the moves. In Unreal
they look like this, on a line the diff adds or changes:

- Automation Spec: an `x` prefix on `It`, `Describe`, `BeforeEach`, or `AfterEach`. `xIt`
  disables the spec, and `xDescribe` disables everything inside it.
- A `RunTest` that returns `true` early, or a parameter branch emptied in a complex test.
- A narrower `-runtest` on the Gauntlet command than the baseline's, or a different `-test` node.

This list is short. Of the engine's own switches, the spec prefixes and the Gauntlet options are
from Epic's documentation; the middle bullet describes the test code shown in this file. A test
flag, config entry, or expected-error call that keeps a test from running or failing is the same
move under the generic catalog. Each is a ledger entry with a disposition and a ground, or it
doesn't happen. Reference:
[Automation Spec](https://dev.epicgames.com/documentation/en-us/unreal-engine/automation-spec-in-unreal-engine)
and
[Running Gauntlet tests](https://dev.epicgames.com/documentation/en-us/unreal-engine/running-gauntlet-tests-in-unreal-engine).

## Key principles

- Use `IMPLEMENT_SIMPLE_AUTOMATION_TEST` for straightforward tests
- Use `IMPLEMENT_COMPLEX_AUTOMATION_TEST` for parameterized/data-driven tests
- Use Functional Tests for in-world gameplay verification
- Test pure C++ logic separately from engine-dependent code
- Use Gauntlet for CI/CD pipeline integration
- Always include performance tests for rendering and gameplay systems
- Use meaningful test paths (e.g., "Game.Combat.DamageCalculation") for organization
