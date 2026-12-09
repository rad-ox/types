# Module `base.realtime` (P2 — Layer 3)

- **Import:** `import base.realtime`
- **Directory:** `realtime/` (`module realtime`)
- **Runtime imports:** `base.errors`, `base.clock`, `base.context`, `base.resources`, `time` (vlib). **Zero dependency on `bench`.**
- **Canonical owner of:** `MemoryMode`, `SchedulingClass`, `ClockDomain`, `ExecutionProfile`, `Deadline`, `MeasureOptions`, `TimingSample`, `TimingReport`, `measure`, `measure_with_budget`, `summarize_samples`.

Provides explicit execution profiles, domain-checked local monotonic deadlines, and bounded observed timing reports. **Observed p99 and max are NEVER WCET certification** (`TimingReport.is_wcet_certified()` unconditionally returns `false`); real target HIL validation is required before making hard real-time claims.

## Error Codes (`8000..8099`)

| Constant | Code | Meaning |
|---|---|---|
| `err_invalid_profile` | `8001` | Empty `target`/`os_name` or `.unset` `MemoryMode`/`SchedulingClass` |
| `err_invalid_deadline` | `8002` | `.unset` `ClockDomain`, invalid `Instant`, `budget <= 0`, or uninitialized `Deadline{}` |
| `err_invalid_options` | `8003` | `iterations <= 0`, `warmup_iterations < 0`, invalid `profile`, `deadline_budget <= 0`, invalid `src`, or nil `workload` |
| `err_deadline_missed` | `8004` | Strict deadline check failed (`check`) |
| `err_budget_exceeded` | `8005` | Supplied `resources.Budget` rejected checked sample+scratch byte reservation |
| `err_workload_failed` | `8006` | Measured workload callback returned an error |
| `err_empty_samples` | `8007` | Empty sample slice passed to `summarize_samples` |
| `err_overflow` | `8008` | Arithmetic overflow computing target deadline, iteration sum, or byte reservation |
| `err_clock_domain_mismatch` | `8009` | `Instant` domain does not match `Deadline` domain |

## Public Types & Operations

### `ExecutionProfile` (Private Fields, Fail-Closed)
- `MemoryMode { unset, gc_default, gc_none }`, `SchedulingClass { unset, best_effort, soft_deadline, periodic_observed }`.
- `new_profile(target, os_name, memory_mode, scheduling)!`, `new_profile_with_notes(..., notes)!`, `validate()!`, read accessors (`target()`, `os_name()`, `memory_mode()`, `scheduling()`, `notes()`), `clone()`, `destroy()`.

### `Deadline` (Private Fields, Domain-Checked Monotonic)
- `ClockDomain { unset, monotonic_local, monotonic_manual }`.
- `new_deadline(domain, start clock.Instant, budget time.Duration) !Deadline` — rejects `.unset` domain, invalid `start`, or `budget <= 0` (`err_invalid_deadline`), mismatches between `domain` and `start.domain_id()` (`err_clock_domain_mismatch`), and `u64` overflow (`err_overflow`).
- `is_missed(now) !bool`, `overrun_ns(now) !u64`, `slack_ns(now) !i64` (exact `-max_i64` at `over == max_i64`; saturates to `min_i64` for `over > max_i64`), `check(now) !` — all fail closed on zero-value `Deadline{}` or cross-domain `Instant`.

### `TimingReport` & Unified Measurement
- `MeasureOptions { iterations, warmup_iterations, deadline_budget, profile }` — fails closed on invalid fields; clock domain is derived automatically from `src.domain_id()` (`0` = `.monotonic_local`, `>0` = `.monotonic_manual`).
- `TimingReport` (private fields — impossible to forge `wcet_certified`):
  - `is_wcet_certified() bool` (**always `false`**)
  - `domain()`, `profile_target()`, `budget_ns()`, `sample_count()`, `miss_count()`, `min_ns()`, `p50_ns()`, `p95_ns()`, `p99_ns()`, `max_ns()`, `jitter_ns()` (`max_ns - min_ns`), `sample_at(i) ?TimingSample`, `destroy()` (frees cloned profile, samples, and releases any retained `resources.Lease`!).
- `summarize_samples(profile, domain, budget_ns, durations_ns) !TimingReport` — pure deterministic nearest-rank quantile reducer; clones `profile` on success; does not mutate `durations_ns`.
- `measure(opts, src context.MonotonicClockRef, workload fn (int) !) !TimingReport` & `measure_with_data(opts, src, user_data voidptr, workload WorkloadFn) !TimingReport` — works identically with `clock.MonotonicClock.monotonic_source()` and `clock.ManualClock.monotonic_source()` (`measure_with_data` threads caller state with 0 closure allocations under `-gc none`).
- `measure_with_budget(opts, src context.MonotonicClockRef, mut budget resources.Budget, workload fn (int) !) !TimingReport` & `measure_with_budget_and_data(opts, src, mut budget, user_data voidptr, workload WorkloadFn) !TimingReport` — reserves checked actual byte cost `iterations * (sizeof(TimingSample) + sizeof(u64))` and retains the `resources.Lease` inside `TimingReport` until `TimingReport.destroy()` (releasing immediately on error).

## Architectural Boundary with `bench`
`base.realtime` has **0 import of `bench`**. Downstream benchmarking tools import `base.realtime` and consume `TimingReport` to emit reports or DRIFT measurement bundles.
