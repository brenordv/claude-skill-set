# Angular testing guidelines

Framework-specific testing patterns for Angular applications. These complement the general testing principles in `brain/knowledge/testing.md`.

## Unit testing (Vitest, Jasmine + Karma, or Jest)

### TestBed configuration

```typescript
beforeEach(async () => {
  await TestBed.configureTestingModule({
    imports: [MyStandaloneComponent], // standalone components go in imports
  }).compileComponents();
});
```

### ComponentFixture and detectChanges

```typescript
let fixture: ComponentFixture<MyComponent>;
let component: MyComponent;

beforeEach(() => {
  fixture = TestBed.createComponent(MyComponent);
  component = fixture.componentInstance;
  fixture.detectChanges(); // triggers ngOnInit
});
```

### Testing signal components

```typescript
// Signal inputs via componentRef.setInput
it('should render the title from signal input', () => {
  fixture.componentRef.setInput('title', 'Hello World');
  fixture.detectChanges();
  expect(fixture.nativeElement.textContent).toContain('Hello World');
});

// Testing signal values
it('should increment the counter', () => {
  component.increment();
  expect(component.count()).toBe(1);
});
```

### Change detection and async without zone.js

As of angular.dev v22, TestBed is zoneless by default, even when zone.js is loaded.
`provideZonelessChangeDetection()` in the TestBed providers is optional, and
`provideZoneChangeDetection()` puts one test back on zones
([zoneless guide](https://angular.dev/guide/zoneless)). In tests:

- After setting an input or triggering a change, `await fixture.whenStable()` and let Angular
  schedule change detection as it does in the app. The guide says to avoid
  `fixture.detectChanges()` when possible: it forces a run Angular might not have scheduled, so
  a component that forgot to notify Angular still passes.
- `fixture.detectChanges()` stays in suites that already use it, and in a zone-based TestBed,
  where `whenStable()` alone runs no change detection. The guide says converting existing suites
  is likely not worth the effort.
- Autodetect is on by default with zoneless change detection and off with zones
  ([utility APIs](https://angular.dev/guide/testing/utility-apis)). `fixture.autoDetectChanges()`
  turns it on in a zone-based test; the `autoDetectChanges(boolean)` overload is deprecated
  ([ComponentFixture](https://angular.dev/api/core/testing/ComponentFixture)).
- `fakeAsync` relies on zone.js, and angular.dev no longer recommends it. Use the runner's fake
  timers: in Vitest, `vi.useFakeTimers()`, then `await vi.runAllTimersAsync()`, then
  `vi.useRealTimers()`
  ([component scenarios](https://angular.dev/guide/testing/components-scenarios)). A suite that
  still uses `fakeAsync`, `flush`, or `waitForAsync` runs under Vitest with
  `zone.js/plugins/vitest-patch` in the test polyfills
  ([Vitest migration guide](https://angular.dev/guide/testing/migrating-to-vitest)).

### Testing services with HttpClient

```typescript
beforeEach(() => {
  TestBed.configureTestingModule({
    providers: [DataService, provideHttpClient(), provideHttpClientTesting()],
  });
  service = TestBed.inject(DataService);
  httpMock = TestBed.inject(HttpTestingController);
});

afterEach(() => {
  httpMock.verify();
});
```

`provideHttpClient()` goes before `provideHttpClientTesting()`, which overwrites parts of it, and the reverse order can break the tests ([HTTP testing guide](https://angular.dev/guide/http/testing)). `verify()` fails the test when a request is still outstanding.

### Testing reactive forms

```typescript
it('should validate required fields', () => {
  component.form.controls['email'].setValue('');
  expect(component.form.valid).toBe(false);
  
  component.form.controls['email'].setValue('user@example.com');
  expect(component.form.controls['email'].valid).toBe(true);
});
```

## E2E testing

- **Playwright** (preferred) or Cypress for end-to-end tests
- In Playwright, locate by role, label, or text first; use `getByTestId` only when none of those can find the element ([Playwright locators](https://playwright.dev/docs/locators))
- In Cypress, select by `data-*` attributes such as `data-cy`, and use `cy.contains()` when the text itself is what the test should fail on ([Cypress best practices](https://docs.cypress.io/app/core-concepts/best-practices))
- Test loading, error, and empty states explicitly

```typescript
// Playwright example
test('should display items after loading', async ({ page }) => {
  await page.goto('/items');
  await expect(page.getByRole('progressbar')).toBeVisible();
  await expect(page.getByRole('list')).toBeVisible();
  await expect(page.getByRole('progressbar')).not.toBeVisible();
});

test('should show empty state when no items', async ({ page }) => {
  await page.goto('/items?empty=true');
  await expect(page.getByText(/no items/i)).toBeVisible();
});
```

## Test-weakening tells

`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3 govern any change to an existing test, and
`brain/knowledge/review-heuristics.md` §Testing ("Test integrity") lists the moves. In this stack
they look like this, on a line the diff adds or changes:

- Vitest: `test.skip` / `it.skip`, `describe.skip`, `test.skipIf`, `test.runIf`, the
  `describe.skipIf` / `.runIf` forms, or `skip()` called on the test context.
- Vitest: `test.only` or `describe.only` left in, so only the marked tests run. `--allowOnly`
  defaults to off when `process.env.CI` is set; turning it on is the same move.
- Vitest: `test.todo` or `describe.todo` replacing one that had a body, or `test.fails`, which
  passes when the test fails.
- Vitest snapshots: `-u` / `--update`, or `u` pressed in watch mode, which rewrites the stored
  snapshot to the current output.
- Vitest command or config: `-t` / `--testNamePattern`, `--exclude` or `exclude`,
  `--passWithNoTests`, `--retry` or a `retry` option (default 0), a raised `testTimeout`,
  `--dangerouslyIgnoreUnhandledErrors`, `expect.requireAssertions` turned off, lower
  `coverage.thresholds`, a new `coverage.exclude` entry, or a `v8 ignore` or `istanbul ignore`
  comment hint.
- `ng test`: `--filter`, `--exclude`, or `--coverage-exclude`.
- Jasmine: `xit` or `xdescribe` (reported pending, never executed), or `pending()` called in a
  spec, which makes its expectation results ignored.
- Jasmine: `fit` or `fdescribe` left in. When anything is focused, only the focused specs run.
- Jest: `test.skip` / `it.skip` / `xit` / `xtest`, `describe.skip` / `xdescribe`, `test.only` /
  `fit`, `describe.only` / `fdescribe`, `test.todo` replacing a test that had a body, or
  `test.failing`.
- Jest command or config: `-t` / `--testNamePattern`, `testPathIgnorePatterns`,
  `--passWithNoTests`, `-u` / `--updateSnapshot`, `jest.retryTimes`, a lower `coverageThreshold`,
  or a new `coveragePathIgnorePatterns` entry.
- Playwright: `test.skip`, `test.fixme`, `test.fail` (the test passes only if it fails),
  `test.slow` (triples the timeout), `test.only`, and the `test.describe.skip` / `.fixme` /
  `.only` forms.
- Playwright command or config: `--grep` / `grep`, `--grep-invert` / `grepInvert`,
  `testIgnore`, `--retries` / `retries`, `-u` / `--update-snapshots`, `--pass-with-no-tests`, or
  `forbidOnly` turned off.

Each is a ledger entry with a disposition and a ground, or it doesn't happen. Reference:
Vitest's [test API](https://vitest.dev/api/test), [describe API](https://vitest.dev/api/describe),
[CLI](https://vitest.dev/guide/cli), [snapshot guide](https://vitest.dev/guide/snapshot),
[coverage config](https://vitest.dev/config/coverage), and
[coverage guide](https://vitest.dev/guide/coverage); Angular's
[`ng test`](https://angular.dev/cli/test);
Jasmine's [global API](https://jasmine.github.io/api/edge/global); Jest's
[globals](https://jestjs.io/docs/api), [CLI](https://jestjs.io/docs/cli),
[configuration](https://jestjs.io/docs/configuration), and
[`jest.retryTimes`](https://jestjs.io/docs/jest-object); Playwright's
[annotations](https://playwright.dev/docs/test-annotations),
[CLI](https://playwright.dev/docs/test-cli), and
[TestConfig](https://playwright.dev/docs/api/class-testconfig).

## Key principles

- After setting inputs or triggering changes: `await fixture.whenStable()` in a zoneless TestBed, `fixture.detectChanges()` in a zone-based one or where a suite already uses it
- Mock time with the runner's fake timers (`vi.useFakeTimers()` in Vitest); `fakeAsync` + `tick` only in suites that still run on zone.js
- Test component behavior through the template (rendered output), not just class methods
- Test loading, error, and empty states explicitly for every async component
- Never select by CSS class or DOM structure; follow the e2e tool's own locator guidance (E2E testing above)
