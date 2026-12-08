# Architecture — `rad-ox/types`

`rad-ox/types` is the zero-dependency root repository of the V6 ecosystem (`repo_cohort == "types"`). It provides eight foundational modules with **0 external runtime dependencies** (only V 0.5.3 `vlib`) and a strictly acyclic internal import DAG.

## 1. Repository Layout

Root-level V module layout (`v.mod` with `name: 'types'` at repo root alongside `types.v` and 7 submodule directories) guarantees identical import paths (`import types`, `import types.errors`, ...) both inside the repository and from external `VMODULES` consumers (verified by `make ext-probe`).

```text
types.v                     # Layer 0: root module `types` (domain value types)
errors/                     # Layer 0: `types.errors` (structured IError, codes, fields, cause, group)
validate/                   # Layer 1: `types.validate` (boundary Violation, Report, Rule, ValidationContext, CrossFieldRule)
resources/                  # Layer 1: `types.resources` (Limit/Limits, Cost, Quota, hierarchical Budget, opaque Lease)
context/                    # Layer 1: `types.context` (monotonic Context, Cancel, MonotonicClockRef, CancellationRegistration)
clock/                      # Layer 2: `types.clock` (SystemClock, MonotonicClock, ManualClock, RFC3339 Timestamp)
config/                     # Layer 2: `types.config` (SourceSpec/Source, Schema, immutable Snapshot, atomic Watcher)
realtime/                   # Layer 3: `types.realtime` (ExecutionProfile, Deadline, TimingReport, measure — no bench dep)
docs/
  api-design.md             # Design Standard 0.2 (canonical baseline)
  architecture.md           # This document
  ownership-lifetime.md     # GC default & -gc none ownership, error atomicity, time/budget invariants
  laws.md                   # Mathematical laws and compliance suites per module
  contract.md               # DRIFT 0.3 assurance boundary
  testing.md                # Verification strategy
  modules/                  # Per-module public API & invariant specifications (8 files)
.drift/
  config.toml               # Unapproved area config (owner-sealed separately)
  profiles/types-api@1.toml # Typed domain profile (unapproved draft)
  contracts/types-*.toml    # 8 unapproved draft behavioural contracts
vlint.toml                  # Fail-closed vlint policy (gc_none = true, v_version = "0.5.3")
examples/                   # Minimal compilable usage examples
tools/                      # Dev-only audit/test scripts (never imported in production)
```

## 2. Acyclic Internal Import DAG

Production runtime imports flow strictly downward from higher layers to lower layers and are enforced by an explicit allow-list in `python3 tools/check_imports.py` (disallowed imports or cycles fail exit 1):

```text
Layer 3:  types.realtime ──► types.clock, types.context, types.resources, types.errors
Layer 2:  types.clock    ──► types.context, types.errors
          types.config   ──► types.validate, types.context, types.errors
Layer 1:  types.validate ──► types, types.errors
          types.resources──► types.errors
          types.context  ──► types.errors
Layer 0:  types          ──► (vlib: math)
          types.errors   ──► (vlib only)
```

### Runtime vs Dev Import Separation

| Relation kind | Modules / artifacts | Enters runtime DAG? |
|---|---|---|
| `runtime_import` | Internal edges shown above + audited `vlib` (`math`, `os`, `sync`, `sync.stdatomic`, `time`) | Yes |
| `test_import` | `*_test.v` files across repo root and submodules | No (test build only) |
| `tool` | `tools/*.py`, `vlint`, `drift` | No |
| `concept` | Registry conceptual links (e.g. `realtime -> bench`) | No |

## 3. Key Architectural Decisions

### A. Breaking `context <-> clock` with zero heap boxing
`types.clock` depends on `types.context` for context-aware waiting (`sleep`, `wait_until`). To let `types.context` evaluate monotonic deadlines against both system time and deterministic `clock.ManualClock` without importing `types.clock` **and** without V 0.5.3 interface boxing (`memdup`) leaks under `-gc none`:
- `types.context.background()` reads `time.sys_mono_now()` inline with **0 heap allocations**.
- Custom/simulated clocks pass a zero-allocation borrowed `context.MonotonicClockRef` (`now_fn fn (voidptr) u64`, `user_data voidptr`, `domain_id u64`). Both `clock.MonotonicClock.monotonic_source()` and `clock.ManualClock.monotonic_source()` return `context.MonotonicClockRef` without introducing an import cycle.

### B. Clean `realtime` boundary with zero `bench` dependency
In the conceptual V6 registry (`V_Ecosistema_Industriale_v6_registry.json`), `realtime` has `owner: "resources"`, `disposition: "feature"`, and conceptual link `bench`. Packaging decision in `rad-ox/types`:
- `realtime` is packaged as dedicated submodule `types.realtime` (keeping `types.resources` free of clock/timing dependencies while depending downward on `types.clock`, `types.context`, `types.resources`, and `types.errors`).
- `types.realtime` has **0 import of `bench`**. Future `bench` sits downstream and imports `types.realtime`.
- `TimingReport.is_wcet_certified()` unconditionally returns `false`.

### C. Measured `vlib` gaps justifying new APIs (Design Standard 0.2 Rule 1)
All modules follow native-first (`?T`, `!T`, `IError`, `[]T`, `time.Duration`, `time.Time`). New APIs exist only where pinned V 0.5.3 `vlib` has verified gaps against the contract or `-gc none` 0-leak requirement:
1. **`types.context` vs `vlib/context` (explicit native-first exception):** `vlib/context.with_deadline` uses wall clock (`time.now()`), spawns unstoppable `time.sleep` background threads, lacks `remaining()` and `CancellationRegistration.close()`, and leaks under `-gc none`. Importing both vlib `context` and `types.context` in the same file requires an explicit alias (`import types.context as tctx`).
2. **`types.clock.parse` vs `vlib/time.parse_rfc3339`:** `vlib/time.parse_rfc3339` allocates an unfreeable `&Location` for non-UTC offsets under `-gc none`. `types.clock.Timestamp` stores `offset_minutes`, `offset_kind` (including `-00:00` as `.unknown_local`), and `frac_digits` inline as private value fields with a pure byte-level RFC3339 parser/formatter.
3. **`types.config` vs `vlib/toml`:** `vlib/toml` constructs heap ASTs without deterministic `destroy()` for `-gc none`. `types.config` provides a strict, bounded, zero-leak parser for flat/sectioned key-value files (`[section]`, strings, integers, booleans, comments) with explicit precedence and fail-closed schema validation. Full arbitrary TOML belongs in the downstream `codec` cohort.

### D. Mechanism vs Policy Separation
No module embeds hidden policy defaults:
- `ErrorGroup`, `validate.Report`, `ValidationContext`, `context.ContextOptions`, `resources.BudgetOptions`, `config.Schema`, and `config.LoadOptions` all require explicit positive bounds.
- `resources.Limit`, `resources.Cost`, `clock.TimeSource`, `config.ValueType`, `realtime.MemoryMode`, `realtime.SchedulingClass`, and `realtime.ClockDomain` use `.unset` / `.unavailable` zero values that fail closed.
- `errors.secret_field(key, policy)` and `config.Snapshot.format_redacted(replacement)` require explicit caller-supplied redaction policy/replacement text (no hard-coded `"[REDACTED]"`).
- `config` requires explicit source order, explicit `Schema` without fallback values, and rejects unknown/ambiguous keys by default (`allow_unknown = false`).
- `realtime.ExecutionProfile` and `MeasureOptions` fail closed on missing target, OS, memory mode, scheduling class, or iteration count.

## 4. Module Specifications
- [types](modules/types.md) · [errors](modules/errors.md) · [validate](modules/validate.md) · [resources](modules/resources.md)
- [context](modules/context.md) · [clock](modules/clock.md) · [config](modules/config.md) · [realtime](modules/realtime.md)
- [Ownership & Lifetime](ownership-lifetime.md) · [Mathematical Laws](laws.md) · [API Design Standard](api-design.md)

