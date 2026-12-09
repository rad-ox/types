# ADR 0003: Native-First Exceptions for `base.context`, `base.clock.parse`, and `base.config`

- **Status:** Accepted
- **Date:** 2026-12-09
- **Nature:** Measured `vlib` gap

## Context

The V6 Design Standard (`docs/api-design.md`) mandates **native first**: reuse V and `vlib` primitives (`?T`, `!T`, `IError`, `[]T`, `time.Duration`, `time.Time`, `vlib/context`, `vlib/toml`) unless pinned `vlib` has verified semantic or `-gc none` gaps.

## Decision

Keep `?T`, `!T`, `IError`, `[]T`, `time.Duration`, and `time.Time` native, and introduce custom implementations **only** for three measured V 0.5.3 `vlib` gaps:

1. **`base.context` instead of `vlib/context`:** `vlib/context.with_deadline` relies on wall clock (`time.now()`), spawns unstoppable `time.sleep` background threads, lacks `remaining()` and `CancellationRegistration.close()` quiescence, and leaks under `-gc none`.
   - Trade-off: co-importing both `context` and `base.context` requires an explicit alias (`import base.context as bctx`).
   - Cycle break: `base.context` accepts a zero-allocation borrowed `MonotonicClockRef` (`fn (voidptr) u64` + `voidptr` + `domain_id`) so `base.clock` can depend on `base.context` without creating an import cycle or interface-boxing leaks.
2. **`base.clock.parse` instead of `vlib/time.parse_rfc3339`:** `vlib/time.parse_rfc3339` allocates an unfreeable `&Location` for non-UTC offsets under `-gc none` and does not preserve RFC3339 `-00:00` (`unknown_local`) or exact fractional-digit precision. `Timestamp` stores these inline as value fields with a pure byte-level parser.
3. **`base.config` parser instead of `vlib/toml`:** `vlib/toml` allocates heap AST nodes without deterministic `destroy()` for `-gc none`. `FileSource` provides a strict, bounded, zero-leak parser for flat/sectioned key-value files; full arbitrary TOML remains out of scope (belongs in downstream `codec`).

## Consequences

- **Positive:** 0 leaks under `-gc none`, deterministic monotonic deadlines without background threads, and acyclic internal DAG (`make check-imports`).
- **Negative:** Users familiar with `vlib/context` must use `import base.context as bctx` when mixing both; `FileSource` intentionally rejects complex TOML constructs (nested inline tables, arrays of tables).
- **Reversibility:** If future V `vlib` fixes these semantics and `-gc none` ownership cleanly, internal adapters can delegate without breaking contracts.
