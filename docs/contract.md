# Behaviour Contracts and DRIFT Assurance

DRIFT schema `0.3` is the sole authoritative source for approved behavioural contracts (pinned CLI `0.14.1`, pinned source revision in `tools/drift/revision`). `README.md` and `docs/modules/*.md` explain the API; they never override approved contracts.

## Contract Plan (8 Modules)

All contracts use the typed `types-api@1` profile (`.drift/profiles/types-api@1.toml`, drafted alongside the contracts for owner review), where:
- `when.operation`, `when.input`, `when.int_input`, `when.int_arg`, `when.int_limit`, `when.text_arg`, `when.flag` describe the deterministic scenario and parameters;
- `then.ok`, `then.int_output`, `then.int_secondary`, `then.bool_output`, `then.text_output`, `then.items` record the concrete expected projection;
- `then.error_code` records the stable local decimal error code as text (`""` on success) — never fragile diagnostic prose.

| Contract file | Module | Code binding | Core verified properties |
|---|---|---|---|
| `.drift/contracts/base-types.toml` | `base.types` | `types/**` | Checked constructors, mutation preservation, overflow guards, NaN/Inf rejection, zero-value fail-closed |
| `.drift/contracts/base-errors.toml` | `base.errors` | `errors/**` | Stable codes + semantic categories, policy-driven secret redaction, 3-level cause preservation, bounded `ErrorGroup` atomicity |
| `.drift/contracts/base-validate.toml` | `base.validate` | `validate/**` | Fail-closed zero `Report`, deterministic order, truncation preserving first items, distinct step/depth error codes, cross-field diagnostics |
| `.drift/contracts/base-resources.toml` | `base.resources` | `resources/**` | Explicit `Limit`/`Limits`, atomic `Quota` conservation, hierarchical `Budget` rollback, single-owner idempotent `Lease` release |
| `.drift/contracts/base-context.toml` | `base.context` | `context/**` | Fail-closed zero `Context`, monotonic deadline clamping, non-negative `remaining()`, idempotent `Cancel`, reentrant-safe `CancellationRegistration` |
| `.drift/contracts/base-clock.toml` | `base.clock` | `clock/**` | Explicit source, independent wall/mono checks, `ManualClock` non-regression, RFC3339 offset (`+HH:MM`, `Z`, `-00:00`) + `frac_digits` round-trip, epoch verification |
| `.drift/contracts/base-config.toml` | `base.config` | `config/**` | Explicit source precedence + reversal, fail-closed missing/unknown/ambiguous keys, policy redaction, atomic `Watcher` reload preserving values + provenance + version |
| `.drift/contracts/base-realtime.toml` | `base.realtime` | `realtime/**` | Fail-closed `ExecutionProfile`, domain-checked `Deadline` slack/overrun (exact `-max_i64`), deterministic quantile/miss `TimingReport`, `is_wcet_certified() == false` |

## Governance Rules

- All 8 contracts in `.drift/contracts/base-*.toml` require current owner approval and verification via `make drift-check` and `make drift-gate`.
- **Owner-only approval:** contract changes require explicit owner approval (`drift approve`); never fabricate `tools/drift/cli.sha256`, event shards, or receipts.
- **No production dependency on DRIFT:** `tools/check_imports.py` fails if any production source imports `drift_v`.
- `verified` covers only declared predicates under the pinned bridge protocol; `killed` measures contract-mutant sensitivity, not implementation mutation score. See `docs/governance.md` and `docs/evidence.md`.

