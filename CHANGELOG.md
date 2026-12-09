# Changelog

User-visible changes, newest release first.

## [Unreleased]

- Renamed `rad-ox/types` to `radoxv/base`. The `base.v` root groups eight sibling submodules: `base.types`, `base.errors`, `base.validate`, `base.resources`, `base.context`, `base.clock`, `base.config`, and `base.realtime`. Update import paths and use `import base.context as bctx` when also importing vlib `context`.
- Refined API ergonomics with checked value access, bounded context constructors, and schema field helpers.
- Added `examples/e2e`, which composes all eight submodules in one pipeline.
- Added `make tsan` for concurrent module suites and integrated ThreadSanitizer and pinned `vlint 0.2.1` checks into Linux CI.

## 0.1.0 — 2026-12-08

Initial open-source release under the MIT License, before the rename above. Domain value types were exposed by the root module; the remaining seven modules were submodules of that root.

- `types`: verified domain value types (`TypedId[T]`, `PositiveInt`, `NonEmptyString`, `NonEmptyArray[T]`, `Range[T]`, `Bounded[T]`, `Validated[T]`).
- `errors`: structured `IError` values, semantic `Code` categories, policy-driven field redaction, causal wrapping, and bounded `ErrorGroup`.
- `validate`: boundary `Violation`/`ViolationView`, fail-closed bounded `Report`, `Rule[T]`, metered `ValidationContext`, and `CrossFieldRule[T]`.
- `resources`: explicit `Limit`/`Limits`, `Cost`, atomic `Quota`, hierarchical `Budget` with rollback, and single-owner `Lease`.
- `context`: zero-allocation monotonic `Context`, idempotent `Cancel`, `MonotonicClockRef`, and reentrancy-safe `CancellationRegistration`.
- `clock`: civil `SystemClock`, domain-tagged `MonotonicClock`, non-regressing `ManualClock`, offset/precision-preserving RFC3339 `Timestamp`, and context-aware `sleep`/`wait_until`.
- `config`: explicit-precedence `SourceSpec`/`Source` (`memory`, `file`, `env`, `args`), fail-closed `Schema`, redacted immutable `Snapshot`, and atomic `Watcher` (`open_watcher`, `reload`, `wait_change`).
- `realtime`: fail-closed `ExecutionProfile`, domain-checked `Deadline`, bounded `TimingReport`, and `measure`/`measure_with_budget`.
- Verified under V 0.5.3 (GC default and `-gc none` with 0 leaks under ASan/LSan/UBSan), `vlint` policy checks, and 8 DRIFT behaviour contracts.
