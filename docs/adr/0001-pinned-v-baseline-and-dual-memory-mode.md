# ADR 0001: Pinned V 0.5.3 Baseline and Dual GC / `-gc none` Memory Mode

- **Status:** Accepted
- **Date:** 2026-12-09
- **Nature:** Language constraint + architectural baseline

## Context

`radoxv/base` targets both standard V applications (default GC) and deterministic/embedded/systems workloads compiled with `-gc none` (0 leaked bytes verified under GCC ASan/LSan/UBSan).

Because V is pre-1.0, low-level runtime and `vlib` memory semantics vary across compiler versions. Under V 0.5.3 (`c53fad0`):

1. `unsafe { err.free() }` on an `IError` frees only the boxed wrapper (`v_free(ie->_object)`) and does not dispatch to a concrete struct's `.free()` method.
2. `sync.Mutex` is `@[heap]` and must be explicitly destroyed and freed (`mtx.destroy(); unsafe { free(mtx) }`) when shared state reaches `ref_count == 0`.
3. `[]string.free()` frees every element string in the slice; freeing backing storage without freeing caller-owned strings requires clearing `len` before freeing (`items.clear(); unsafe { items.free() }`).
4. Interface boxing uses `memdup` and can leak under `-gc none` if boxed across handle boundaries.

## Decision

1. Pin the verified compiler baseline explicitly in `.v-version` (`0.5.3`) and `tools/v-commit` (`c53fad0...`), and verify it in CI.
2. Require every heap-owning public type to provide an explicit, idempotent `destroy()` (or `errors.destroy_error(err)` for `IError`) verified leak-free via `make lsan`.
3. Document compiler-specific `-gc none` assumptions in `docs/ownership-lifetime.md` and enforce static guardrails via `vlint.toml` (`gc_none = true`, `v_version = "0.5.3"`).

## Consequences

- **Positive:** Deterministic 0-leak behavior under `-gc none`, reproducible builds, and no silent regressions from compiler drift.
- **Negative:** Upgrading to future V versions (`0.5.4+`) requires re-verifying `make lsan`, `make tsan`, and `vlint` rules; callers under `-gc none` bear explicit cleanup boilerplate (`defer { x.destroy() }`, `errors.destroy_error(err)`).
- **Reversibility:** Pinning is updated per compiler upgrade PR once `make check` passes on the new version.
