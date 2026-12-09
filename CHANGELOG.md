# Changelog

User-visible changes, newest release first.

## 0.1.0 — 2026-12-08

Initial open-source release under the MIT License.

- `types`: verified domain value types (`TypedId[T]`, `PositiveInt`, `NonEmptyString`, `NonEmptyArray[T]`, `Range[T]`, `Bounded[T]`, `Validated[T]`).
- `types.errors`: structured `IError` values, semantic `Code` categories, policy-driven field redaction, causal wrapping, and bounded `ErrorGroup`.
- `types.validate`: boundary `Violation`/`ViolationView`, fail-closed bounded `Report`, `Rule[T]`, metered `ValidationContext`, and `CrossFieldRule[T]`.
- `types.resources`: explicit `Limit`/`Limits`, `Cost`, atomic `Quota`, hierarchical `Budget` with rollback, and single-owner `Lease`.
- `types.context`: zero-allocation monotonic `Context`, idempotent `Cancel`, `MonotonicClockRef`, and reentrancy-safe `CancellationRegistration`.
- `types.clock`: civil `SystemClock`, domain-tagged `MonotonicClock`, non-regressing `ManualClock`, offset/precision-preserving RFC3339 `Timestamp`, and context-aware `sleep`/`wait_until`.
- `types.config`: explicit-precedence `SourceSpec`/`Source` (`memory`, `file`, `env`, `args`), fail-closed `Schema`, redacted immutable `Snapshot`, and atomic `Watcher` (`open_watcher`, `reload`, `wait_change`).
- `types.realtime`: fail-closed `ExecutionProfile`, domain-checked `Deadline`, bounded `TimingReport`, and `measure`/`measure_with_budget`.
- Verified under V 0.5.3 (GC default and `-gc none` with 0 leaks under ASan/LSan/UBSan), `vlint` policy checks, and 8 DRIFT behaviour contracts.
