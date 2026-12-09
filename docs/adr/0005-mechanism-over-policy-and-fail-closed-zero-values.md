# ADR 0005: Mechanism Over Policy and Fail-Closed Zero Values

- **Status:** Accepted
- **Date:** 2026-12-09
- **Nature:** Deliberate design choice

## Context

V initializes every struct to all-zero fields (`Struct{}`) without constructors. In general-purpose libraries, zero values are often silently interpreted as defaults (e.g., `0` meaning "unlimited", empty redaction string defaulting to `"[REDACTED]"`, unset timezone defaulting to local time, or missing capacity growing unboundedly).

In resource-bounded and high-reliability systems, silent defaults hide bugs and conflate "unset/uninitialized" with valid domain values (`0`, `unlimited`, `UTC`).

## Decision

1. **Fail-closed zero values:** Domain types and enums with safety/policy semantics use `.unset` / `.unavailable` / `valid == false` as their zero value (`Limit{}`, `Cost{}`, `Context{}`, `Timestamp{}`, `Deadline{}`, `ExecutionProfile{}`, `ValueType.unset`, `Bounded[T]{}`, `Validated[T]{}`, `Report{}`).
2. **Explicit bounds and policies:** Operations requiring capacities, timeouts, redaction strings, source precedence, or execution profiles reject zero/missing values instead of embedding hidden library defaults.
3. **Honest non-certification:** `TimingReport.is_wcet_certified()` unconditionally returns `false`; `Budget` documents that accounting is application-level, not OS cgroups/rlimit.

## Consequences

- **Positive:** Eliminates silent misconfiguration, unbounded growth, accidental secret leakage, and conflation of `0` with `missing`/`unlimited`.
- **Negative:** Higher call-site verbosity and adoption friction compared to convention-over-configuration libraries (for example, passing `ContextOptions` on every `with_cancel`/`with_timeout`, or assembling `Schema` + `LoadOptions` + `SourceSpec` for small configs).
- **Evolution path:** Future ergonomic improvements should add explicit, self-documenting constructors or named caller-visible helpers **without** making zero values silently valid or hiding policy inside the library.
