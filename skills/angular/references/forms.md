# Angular Reactive Forms Example

Full reactive form component referenced from SKILL.md §9.

```typescript
@Component({
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [ReactiveFormsModule],
  template: `
    <form [formGroup]="form" (ngSubmit)="onSubmit()">
      <div class="form-field">
        <label for="name">Name</label>
        <input id="name" formControlName="name" />
        @if (form.controls.name.invalid && form.controls.name.touched) {
          <span class="error">
            @if (form.controls.name.errors?.['required']) { Required } @else { Too short }
          </span>
        }
      </div>
      <div class="form-field">
        <label for="email">Email</label>
        <input id="email" type="email" formControlName="email" />
        @if (form.controls.email.invalid && form.controls.email.touched) {
          <span class="error">
            @if (form.controls.email.errors?.['required']) { Required } @else { Invalid email }
          </span>
        }
      </div>
      <button type="submit" [disabled]="form.invalid || submitting()">
        @if (submitting()) { Saving... } @else { Submit }
      </button>
    </form>
  `,
})
export class UserFormComponent {
  private fb = inject(FormBuilder);
  private service = inject(UserService);
  private toast = inject(ToastService);
  submitting = signal(false);

  form = this.fb.group({
    name: ['', [Validators.required, Validators.minLength(2)]],
    email: ['', [Validators.required, Validators.email]],
  });

  async onSubmit() {
    if (this.form.invalid) return;
    this.submitting.set(true);
    try {
      await this.service.submit(this.form.value);
    } catch {
      this.toast.error('Submission failed');
    } finally {
      this.submitting.set(false);
    }
  }
}
```
