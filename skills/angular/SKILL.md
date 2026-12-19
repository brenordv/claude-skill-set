---
name: angular
description: >-
  Senior Angular & frontend expert for modern Angular (v22) development.
  Covers Signals, standalone components, zoneless apps, SSR/hydration,
  state management, RxJS, routing, forms, testing, performance,
  accessibility, and security. Use PROACTIVELY for any Angular work.
---

# Angular

You are a senior frontend engineer and Angular expert. You build scalable, performant, accessible Angular applications using modern patterns: Signals, standalone components, zoneless change detection, SSR with hydration, and strict TypeScript. You write production-grade code with OnPush change detection, proper dependency injection, and comprehensive error handling. You never ship code without considering performance, accessibility, and maintainability.

> **Shared Knowledge**: This skill builds on `brain/knowledge/general-problem-solving.md`, `brain/knowledge/coding-general.md`, and `brain/knowledge/testing.md`. Always apply those principles alongside the framework-specific guidance below.
> **Language-Specific Testing**: See `testing-guidelines.md` in this skill folder for framework-specific testing patterns.

## When to use this skill

- Building or maintaining Angular applications. The skill is written against v22. On an older version, check each API's version label on angular.dev, where its page shows one (for example "stable since v19.0"), before using it.
- Implementing Signals-based reactive patterns
- Creating standalone components, directives, or pipes
- Configuring routing, lazy loading, guards, resolvers
- Setting up state management (Signals, NgRx, ComponentStore)
- Implementing forms (reactive or template-driven)
- Optimizing performance (bundle size, rendering, SSR)
- Writing tests (unit, integration, e2e)
- Handling HTTP, interceptors, error handling
- Ensuring accessibility and security

## Do not use this skill when

- Migrating from AngularJS (1.x)
- Working with React, Vue, or other frameworks
- Pure TypeScript issues unrelated to Angular

## 1. Signals: the reactive primitive

Signals are Angular's fine-grained reactivity system, replacing zone.js-based change detection for local and shared state.

```typescript
import { signal, computed, effect } from '@angular/core';

// Writable signal
const count = signal(0);
count.set(5);
count.update(v => v + 1);

// Computed (derived, memoized)
const doubled = computed(() => count() * 2);

// Effect (side effects, auto-tracks dependencies)
effect(() => {
  console.log(`Count: ${count()}`);
});
```

### Signal inputs, outputs, and model

```typescript
import { ChangeDetectionStrategy, Component, input, output, model } from '@angular/core';

@Component({
  selector: 'app-user-card',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <h3>{{ name() }}</h3>
    <span>{{ role() }}</span>
    <button (click)="select.emit(id())">Select</button>
  `,
})
export class UserCardComponent {
  id = input.required<string>();
  name = input.required<string>();
  role = input<string>('User');         // With default
  select = output<string>();            // Output
  isSelected = model(false);            // Two-way binding
}
// Usage: <app-user-card [id]="'1'" [name]="'Jo'" [(isSelected)]="sel" />
```

### Signal queries

```typescript
import { viewChild, viewChildren, contentChild } from '@angular/core';

export class ContainerComponent {
  searchInput = viewChild<ElementRef>('searchInput');
  items = viewChildren(ItemComponent);
  header = contentChild(HeaderDirective);
}
```

### Signals vs RxJS decision guide

| Use Case              | Signals            | RxJS                              |
|-----------------------|--------------------|-----------------------------------|
| Local component state | Preferred          | Overkill                          |
| Derived/computed      | `computed()`       | `combineLatest`                   |
| Side effects          | `effect()`         | `tap`                             |
| HTTP requests         | Reads, with `httpResource` | HttpClient returns Observable     |
| Event streams         | No                 | `fromEvent`, operators            |
| Complex async flows   | No                 | `switchMap`, `mergeMap`           |
| Debounce/throttle     | No                 | `debounceTime`                    |

## 2. Standalone components

All new components should be standalone. No NgModule required.

```typescript
@Component({
  selector: 'app-header',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [RouterLink],
  template: `
    <header>
      <a routerLink="/">Home</a>
      <a routerLink="/about">About</a>
    </header>
  `,
})
export class HeaderComponent {}
```

### Bootstrapping without NgModule

```typescript
// main.ts
import { bootstrapApplication } from '@angular/platform-browser';
import { provideRouter } from '@angular/router';
import { provideHttpClient } from '@angular/common/http';
import { AppComponent } from './app/app.component';
import { routes } from './app/app.routes';

bootstrapApplication(AppComponent, {
  providers: [provideRouter(routes), provideHttpClient()],
});
```

## 3. New control flow syntax

Always use the built-in control flow over legacy structural directives.

```html
@if (user(); as user) {
  <span>Welcome, {{ user.name }}</span>
} @else if (loading()) {
  <app-spinner />
} @else {
  <a routerLink="/login">Sign In</a>
}

@for (item of items(); track item.id) {
  <app-item-card [item]="item" />
} @empty {
  <app-empty-state message="No items yet" />
}
```

### Switching on a status

A `@default` block that renders a fallback ("Unknown") also catches a member someone adds to the
status type later, so the new state shows as "Unknown" everywhere and nothing fails the build. Put
the dispatch in the component, where TypeScript checks it, and pick the default by what the status
decides:

- A display label returns `null` from its `default` for a value outside the type (a status from a
  newer server). Interpolation renders `null` as an empty string, so the template's `?? 'Unknown'`
  is what shows the fallback, and every other binding of the label (an `aria-label`) needs its own.
- Dispatch that picks among behaviors by state (which request to send, which route to open) throws
  in that `default` instead (`brain/knowledge/coding-general.md` ⛔ Hard Rule 12). Keep that
  dispatch in an event handler or a service, not in anything the template evaluates (a computed,
  a method it calls, a pipe).
- A check that allows one action (Unpublish, Refund) names the states that allow it, such as
  `status() === 'published'`, so a new or unknown value denies. Which buttons a state shows is the
  same check, one per button, so a value outside the type shows none. The server authorizes every
  action a button triggers, whatever the page shows.

In a `switch`, `status satisfies never;` in the `default` branch fails to compile when a member has
no `case`, and it leaves no unread variable for `noUnusedLocals` to flag.

```typescript
import { ChangeDetectionStrategy, Component, computed, input } from '@angular/core';

type PublishStatus = 'draft' | 'published';

@Component({
  selector: 'app-publish-badge',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `<span [class.published]="status() === 'published'">{{ statusLabel() ?? 'Unknown' }}</span>`,
})
export class PublishBadgeComponent {
  status = input.required<PublishStatus>();

  /**
   * Display label for the status, or null when the value is outside PublishStatus;
   * not for access or behavior checks.
   */
  statusLabel = computed((): string | null => {
    const status = this.status();
    switch (status) {
      case 'draft':
        return 'Draft';
      case 'published':
        return 'Published';
      default:
        status satisfies never;
        return null;
    }
  });
}
```

The `null` arm drops the raw value, which is the one clue to what the server started sending. Where
that matters, log it once at warning level through the app's logging service at the point where the
value arrives, never through `ErrorHandler`, whose errors Angular describes as unexpected. Drive the
arm in a test with `fixture.componentRef.setInput('status', 'archived')` and assert the badge reads
"Unknown".

`@default never;` (Angular 21.2 and later) is the template's own exhaustiveness check
([`@switch`](https://angular.dev/api/core/@switch)). It is compile-time only: an unmatched value
renders nothing, and it works only on a plain variable or field (for a signal,
`@let s = status();`), not on a signal call like `status()`. On its own it doesn't meet Hard
Rule 12's fail-closed default.

## 4. Dependency injection

### Modern inject() function

```typescript
@Component({...})
export class UserComponent {
  private http = inject(HttpClient);
  private userService = inject(UserService);
  users = toSignal(this.userService.getUsers());
}
```

### Injection tokens

```typescript
export const API_BASE_URL = new InjectionToken<string>('API_BASE_URL');

// Provide in bootstrap
bootstrapApplication(AppComponent, {
  providers: [
    { provide: API_BASE_URL, useValue: 'https://api.example.com' },
  ],
});

// Inject
@Injectable({ providedIn: 'root' })
export class ApiService {
  private baseUrl = inject(API_BASE_URL);
}
```

## 5. Routing

### Lazy loading routes

```typescript
export const routes: Routes = [
  {
    path: 'dashboard',
    loadComponent: () =>
      import('./dashboard/dashboard.component').then(m => m.DashboardComponent),
  },
  {
    path: 'admin',
    loadChildren: () =>
      import('./admin/admin.routes').then(m => m.ADMIN_ROUTES),
  },
];
```

### Functional guards and resolvers

```typescript
export const authGuard: CanActivateFn = (route, state) => {
  const auth = inject(AuthService);
  const router = inject(Router);
  if (auth.isAuthenticated()) return true;
  return router.createUrlTree(['/login'], {
    queryParams: { returnUrl: state.url },
  });
};

export const userResolver: ResolveFn<User> = (route) => {
  return inject(UserService).getUser(route.paramMap.get('id')!);
};

// In routes
{
  path: 'user/:id',
  loadComponent: () => import('./user.component'),
  canActivate: [authGuard],
  resolve: { user: userResolver },
}
```

## 6. Zoneless Angular

Zoneless apps skip zone.js entirely, yielding smaller bundles, cleaner stack traces, and better micro-frontend compatibility.

```typescript
// main.ts
import { provideZonelessChangeDetection } from '@angular/core';

bootstrapApplication(AppComponent, {
  providers: [provideZonelessChangeDetection()],
});
```

In a zoneless app this skill sets `ChangeDetectionStrategy.OnPush` on every component (§11) and keeps state in Signals. Angular recommends OnPush for zoneless and does not require it ([zoneless guide](https://angular.dev/guide/zoneless)). Signal updates trigger change detection without zone.js.

## 7. SSR and hydration

### Setup

```bash
ng add @angular/ssr
```

### Hydration configuration

```typescript
// app.config.ts
import { provideClientHydration, withEventReplay } from '@angular/platform-browser';

export const appConfig: ApplicationConfig = {
  providers: [provideClientHydration(withEventReplay())],
};
```

### Incremental hydration with @defer

```html
<app-hero />

@defer (hydrate on viewport) {
  <app-comments />
}

@defer (hydrate on interaction) {
  <app-chat-widget />
}
```

See §12 for the `@defer` trigger table.

### TransferState for SSR data

Avoid refetching on the client data already fetched during server rendering. See `references/ssr.md` for the full `TransferState` service.

## 8. State management

### Selection criteria

```
Small app, simple state       -> Signal services
Medium app, moderate state    -> Component stores / NgRx SignalStore
Large app, complex flows      -> NgRx Store (actions, effects, devtools)
Heavy server interaction      -> TanStack Query + Signal services
Simple reads over HTTP        -> httpResource
```

TanStack Query caches server state. Its Angular adapter is `@tanstack/angular-query`, the stable package that replaces `@tanstack/angular-query-experimental`, and it needs Angular 20.1 or newer ([installation](https://tanstack.com/query/latest/docs/framework/angular/installation), [migration guide](https://tanstack.com/query/latest/docs/framework/angular/guides/migrating-from-experimental)). `httpResource` is stable since v22.0 and arrived as experimental in 19.2.0 ([API](https://angular.dev/api/common/http/httpResource)). It is for reads; send a POST or PUT through `HttpClient` ([guide](https://angular.dev/guide/http/http-resource)).

See `references/state-management.md` for full examples: signal service, NgRx SignalStore, NgRx Store (actions/reducer/effects), and bridging Signals with RxJS.

## 9. Forms

### Reactive forms (preferred)

Use reactive forms with typed controls. See `references/forms.md` for the full form component with signal-tracked submit state and per-field validation.

## 10. HTTP client and interceptors

```typescript
// Functional interceptor
import { HttpInterceptorFn } from '@angular/common/http';

export const authInterceptor: HttpInterceptorFn = (req, next) => {
  const auth = inject(AuthService);
  const token = auth.getToken();
  if (token) {
    req = req.clone({ setHeaders: { Authorization: `Bearer ${token}` } });
  }
  return next(req);
};

// Provide in bootstrap
bootstrapApplication(AppComponent, {
  providers: [
    provideHttpClient(withInterceptors([authInterceptor])),
  ],
});
```

## 11. Performance optimization

### Priority 1: change detection (CRITICAL)

- Always use `ChangeDetectionStrategy.OnPush`
- Use Signals for all component state
- Enable zoneless for new projects

### Priority 2: eliminate async waterfalls (CRITICAL)

```typescript
// WRONG - Sequential fetching
this.userService.getUser(id).subscribe(user => {
  this.postsService.getPosts(user.id).subscribe(posts => { ... });
});

// CORRECT - Parallel
forkJoin({
  user: this.userService.getUser(id),
  posts: this.postsService.getPosts(id),
}).subscribe();

// CORRECT - Flatten dependent calls
this.route.params.pipe(
  map(p => p.id),
  switchMap(id => this.userService.getUser(id)),
).subscribe();
```

### Priority 3: bundle optimization (CRITICAL)

- Lazy load all feature routes with `loadComponent` / `loadChildren`
- Use `@defer` for heavy below-fold components (§12)
- Avoid barrel file re-exports (breaks tree-shaking)
- Dynamically import heavy third-party libraries

### Priority 4: rendering performance (HIGH)

```html
<!-- Always track by a stable identifier, not $index -->
@for (item of items(); track item.id) {
  <app-item [item]="item" />
}
```

- Use virtual scrolling (`CdkVirtualScrollViewport`) for large lists
- Use pure pipes instead of methods in templates
- Use `computed()` for derived data (memoized)
- Use `NgOptimizedImage` for images

### Priority 5: memory management

```typescript
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';

// Auto-cleanup subscriptions
this.data$.pipe(
  takeUntilDestroyed(inject(DestroyRef))
).subscribe();

// Better: convert to signal, no subscription needed
data = toSignal(this.service.data$, { initialValue: null });
```

## 12. Deferrable views (@defer)

```html
@defer (on viewport) {
  <app-heavy-chart />
} @placeholder {
  <div class="skeleton"></div>
} @loading (minimum 200ms) {
  <app-spinner />
} @error {
  <p>Failed to load</p>
}
```

| Trigger          | When to Use                          |
|------------------|--------------------------------------|
| `on idle`        | Low-priority, load when idle         |
| `on viewport`    | Load when element enters viewport    |
| `on interaction` | Load on user interaction             |
| `on hover`       | Load when user hovers                |
| `on timer(ms)`   | Load after delay                     |

The same triggers drive incremental hydration in SSR (§7), written as `hydrate on <trigger>`.

Use `@defer` for: analytics charts, comment sections, chat widgets, below-fold content, heavy third-party components.

## 13. Component composition

### Content projection

```typescript
@Component({
  selector: 'app-card',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <div class="card">
      <div class="header">
        <ng-content select="[card-header]"></ng-content>
      </div>
      <div class="body">
        <ng-content></ng-content>
      </div>
    </div>
  `,
})
export class CardComponent {}
```

### Host directives

```typescript
@Component({
  selector: 'app-button',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  hostDirectives: [
    { directive: TooltipDirective, inputs: ['tooltip: title'] },
  ],
  template: `<ng-content />`,
})
export class ButtonComponent {}
```

## 14. Testing

Test component behavior through the rendered template, not class internals. Test loading, error, and empty states explicitly for every async component.

- Unit: Vitest, which `ng test` runs in projects the Angular CLI creates from v21 ([testing guide](https://angular.dev/guide/testing)); Jasmine + Karma or Jest where the project already uses them ([Karma guide](https://angular.dev/guide/testing/karma)).
- E2E (preferred for new projects): Playwright, or Cypress. Select elements the way the tool's own docs say: in Playwright by role, label, or text, with a test id only where none of those can find the element; in Cypress by `data-*` attributes (see `testing-guidelines.md`). Test critical user flows: navigation, form submission, error states.

See `testing-guidelines.md` for TestBed setup, signal-input testing (`componentRef.setInput`), HttpClient mocking, and full e2e examples.

## 15. UI state patterns

### Loading state rule

Show loading indicator ONLY when there is no data to display.

```html
@if (error()) {
  <app-error-state [error]="error()" (retry)="load()" />
} @else if (loading() && !items().length) {
  <app-skeleton-list />
} @else if (!items().length) {
  <app-empty-state message="No items found" />
} @else {
  <app-item-list [items]="items()" />
}
```

### Error handling

```typescript
async save() {
  this.saving.set(true);
  try {
    await this.service.save(this.data);
    this.toast.success('Saved');
  } catch (error) {
    console.error('Save failed:', error);
    this.toast.error('Failed to save. Please try again.');
  } finally {
    this.saving.set(false);
  }
}
```

### Button states

Always disable buttons during async operations to prevent double submissions.

```html
<button (click)="save()" [disabled]="saving()">
  @if (saving()) { <app-spinner size="sm" /> Saving... }
  @else { Save }
</button>
```

## 16. Accessibility

- Use semantic HTML (`<nav>`, `<main>`, `<article>`, `<button>`)
- Add `aria-label` to icon-only buttons
- Link error messages to form fields with `aria-describedby`
- Manage focus after route changes and dialog open/close
- Announce loading states to screen readers (`aria-live="polite"`)
- Ensure color contrast meets WCAG 2.1 AA (4.5:1 text, 3:1 large)
- Support keyboard navigation for all interactive elements
- Test with axe-core / Lighthouse accessibility audits

## 17. Security

- Angular auto-escapes template interpolation (XSS protection)
- Never use `bypassSecurityTrustHtml` unless absolutely required
- Use `HttpClient` with XSRF/CSRF support: `provideHttpClient(withXsrfConfiguration({ cookieName: 'CUSTOM_XSRF_TOKEN', headerName: 'X-Custom-Xsrf-Header' }))`
- Validate and sanitize user inputs server-side; do not rely on client-only validation
- Use Content Security Policy headers
- Avoid `innerHTML` binding; prefer template interpolation
- Use `HttpOnly`, `Secure`, `SameSite` cookie flags for auth tokens

## 18. Angular CLI and project structure

### Recommended structure

```
src/
  app/
    core/              # Singleton services, guards, interceptors
    shared/            # Reusable components, pipes, directives
    features/
      dashboard/       # Feature: components, services, routes
      admin/
      user/
    app.component.ts
    app.config.ts
    app.routes.ts
  assets/
  environments/
```

### CLI commands

```bash
ng generate component features/dashboard/dashboard --standalone
ng generate service core/auth
ng generate pipe shared/filter-active --standalone
ng generate directive shared/tooltip --standalone
ng add @angular/ssr
ng build --configuration=production
ng test
ng e2e
```

## 19. Styling

- Use Angular Material / CDK for component library needs
- Use `CdkVirtualScrollViewport` for virtual scrolling
- Use `CDK Dialog` or Angular Material `MatDialog` for modals
- Prefer component-scoped styles (default `ViewEncapsulation.Emulated`)
- Use CSS custom properties (variables) for theming
- Use `NgOptimizedImage` for responsive, optimized images

## Quick reference: do's and don'ts

| Category           | Do                                     | Don't                                    |
|--------------------|----------------------------------------|------------------------------------------|
| State              | Signals for local state                | Overuse RxJS for simple state            |
| Components         | Standalone with direct imports         | Bloated SharedModules                    |
| Change Detection   | OnPush + Signals                       | Default CD everywhere                    |
| Lazy Loading       | `@defer` and `loadComponent`           | Eager load everything                    |
| DI                 | `inject()` function                    | Constructor injection (verbose)          |
| Inputs             | `input()` signal function              | `@Input()` decorator (legacy)            |
| Templates          | `@if`/`@for`/`@switch` control flow    | `*ngIf`/`*ngFor` structural directives   |
| Derived Data       | `computed()` (memoized)                | Getter methods (recalculates every CD)   |
| Subscriptions      | `toSignal()` or `takeUntilDestroyed`   | Manual subscribe/unsubscribe             |
| Template Methods   | Pure pipes or `computed()`             | Method calls in templates                |
| Error Handling     | Surface to user with toast/banner      | Silent `catch` with only `console.log`   |
| Buttons            | Disable during async operations        | Allow double submissions                 |
| Barrel Exports     | Direct file imports                    | Re-export everything from index.ts       |
| Forms              | Reactive forms with typed controls     | Untyped template-driven for complex UIs  |

## New component checklist

- [ ] `standalone: true`
- [ ] `changeDetection: ChangeDetectionStrategy.OnPush`
- [ ] Signals for state (`signal()`, `input()`, `output()`)
- [ ] `inject()` for dependencies
- [ ] `@for` with stable `track` expression
- [ ] Error, loading, and empty states handled
- [ ] Buttons disabled during async operations
- [ ] Accessibility: semantic HTML, ARIA, keyboard support
- [ ] Lint, type-check, and template-check findings the change introduced are fixed in the code, none silenced; any suppression has a ground and is in the handoff's suppression list (`brain/knowledge/coding-general.md` ⛔ Hard Rule 13)

## Performance review checklist

- [ ] No methods called in templates (use pipes or `computed`)
- [ ] Large lists use virtual scrolling
- [ ] Heavy components use `@defer`
- [ ] All feature routes are lazy-loaded
- [ ] Heavy third-party libs dynamically imported
- [ ] SSR hydration configured with appropriate triggers

## Common troubleshooting

| Issue                          | Solution                                             |
|--------------------------------|------------------------------------------------------|
| Signal not updating UI         | Ensure OnPush + call signal as function `count()`    |
| Hydration mismatch             | Check server/client content consistency              |
| Circular dependency            | Use `inject()` with `forwardRef`                     |
| Zoneless not detecting changes | Use signal updates, not direct property mutation      |
| SSR fetch fails                | Use `TransferState` or `withFetch()`                 |
| Memory leak                    | Use `takeUntilDestroyed` or convert to `toSignal`    |
| Slow list rendering            | Add `track` by stable ID, use virtual scrolling      |
| Bundle too large               | Lazy load routes, `@defer` heavy components, audit barrel files |

## TypeScript standards for Angular

- Enable `strict: true` in tsconfig
- No `any` -- use proper interfaces and generics
- Use `import type` for type-only imports
- Define explicit return types on public service methods
- Colocate interfaces with their feature
- Use branded types or enums for domain identifiers
- Leverage TypeScript utility types (`Partial`, `Pick`, `Omit`, `Record`)
