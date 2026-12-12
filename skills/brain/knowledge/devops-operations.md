# DevOps & operations best practices

These guidelines apply to infrastructure, scripting, monitoring, and operational skills.

## 1. Scripting standards

- **Always use a shebang**: `#!/bin/bash` or appropriate interpreter.
- **Quote variables**: Prevent word splitting and glob expansion.
- **Use absolute paths**: Avoid errors from unexpected working directories. Build them from a variable or the script's own location, never from a path that identifies your machine or user (`machine-privacy.md`).
- **Validate inputs**: Check arguments exist and are valid before proceeding.
- **Fail fast**: Use `set -euo pipefail` for strict error handling in bash.
- **Idempotency**: Scripts should be safe to run multiple times without side effects.
- **Test in non-production first**: Always validate in a safe environment.

## 2. Monitoring & observability

### Three pillars

| Pillar | Purpose | Key Tools |
|--------|---------|-----------|
| **Logs** | Structured event records | ELK, Loki, CloudWatch |
| **Metrics** | Numeric measurements over time | Prometheus, Grafana, Datadog |
| **Traces** | Request flow across services | Jaeger, Tempo, X-Ray |

### SLI/SLO discipline

- Define Service Level Indicators (measurable signals of user experience).
- Set Service Level Objectives (targets for those indicators).
- Alert on SLO burn rate, not individual errors.
- Maintain error budgets, and let the budget decide when reliability work comes before features. Rate every reliability or observability problem found as critical when it takes the system outside the project's expectations (`project-expectations.md`) or will exhaust the error budget before a follow-up could land, and as a follow-up otherwise. A critical problem is fixed in the current work, or the handoff says plainly that it is open and why. Follow-ups are listed for later and never block. The rating never replaces or lowers a security rating (`security.md`) or a code review's scale (`code-review.md`), and a failing test or verify gate is never a follow-up.

### Alerting principles

- Alert on symptoms (user-facing impact), not causes.
- Every alert must be actionable; if there's nothing to do, remove it.
- Reduce noise: group, deduplicate, route to the right team.
- Include runbook links in alert notifications.

## 3. Troubleshooting methodology

1. **Gather information**: System state, recent changes, error messages.
2. **Form hypothesis**: Based on evidence, not assumptions.
3. **Test hypothesis**: One change at a time.
4. **Verify resolution**: Confirm the fix, monitor stability.
5. **Document**: Root cause, fix, prevention plan.

## 4. Automation principles

- **Automate repetitive tasks**: Backups, deployments, monitoring checks.
- **Version control scripts**: Treat infrastructure-as-code like application code.
- **Log execution**: Track what ran, when, and the result.
- **Graceful degradation**: Scripts should handle partial failures without leaving systems in broken states.
- **Secrets handling**: Never store credentials in scripts; use secret managers.

## 5. Reliability

- **Redundancy**: Eliminate single points of failure.
- **Backups**: Automate, test restores regularly.
- **Change management**: Track what changed, when, and by whom.
- **Rollback plans**: Always have a way to revert changes.
- **Capacity planning**: Monitor trends, plan for growth.

## 6. Security in operations

- **Principle of least privilege**: Minimal permissions for scripts and services.
- **Audit trails**: Log administrative actions.
- **Patch management**: Keep systems updated; automate where possible.
- **Network segmentation**: Isolate sensitive systems.
- **Secure communication**: SSH keys over passwords, TLS for all traffic.
