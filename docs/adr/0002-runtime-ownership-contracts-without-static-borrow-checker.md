# ADR 0002: Runtime Ownership Contracts Without Static Borrow Checking

- **Status:** Accepted
- **Date:** 2026-12-09
- **Nature:** Language constraint + engineering trade-off

## Context

Unlike Rust, V does not provide static affine/move-only types, borrow lifetimes, or automatic RAII destructors. Any value struct (including `Lease`, `Budget`, `Context`, `TypedId[T]`) can be shallow-copied by callers at the language level.

A key example is `base.resources.Lease`: it represents one active resource reservation with zero per-lease heap allocation.

## Decision

Enforce deterministic lifecycle via explicit runtime and contract boundaries rather than pretending V offers static borrow guarantees:

1. **Three explicit ownership categories:** pure values (freely copyable), single-owner heap values (`destroy()` + `.clone()`), and ref-counted shared-state handles (`Budget`/`Lease`, `Context`/`Cancel`, `ManualClock`, `Watcher`).
2. **Non-owning `*View` read types** (`FieldView`, `ViolationView`, `EntryView`) have no `destroy()` method, preventing accidental frees on borrowed slices.
3. **Ref-counted shared state + generational slots:**
   - Each active `Lease` holds a reference on `BudgetState`, so `lease.close()` after `budget.close()` or `budget.destroy()` is safe for the single logical owner.
   - Each `LeaseSlot` carries a monotonic `generation`, so closing an accidental shallow copy while `BudgetState` is still alive returns quota at most once.
   - Repeated `close()` / `destroy()` on the same owner variable is strictly idempotent.
4. **Honest aliasing boundary:** We explicitly do **not** introduce a global lock-protected handle registry to catch stale alias copies used after both `budget.destroy()` and the original `lease.close()` have freed `BudgetState`. That boundary is documented in `docs/ownership-lifetime.md` and `resources/resources.v`.

## Alternatives Considered

- **Global handle table / generational arena:** Would catch post-free stale alias copies at runtime, at the cost of global mutable state, cross-budget lock contention, and unbounded table lifecycle management. Rejected because it contradicts local, zero-global-state resource accounting.
- **Require GC only:** Would eliminate post-free dangling pointers at the cost of abandoning `-gc none` embedded/deterministic targets. Rejected by project scope.

## Consequences

- **Positive:** Zero per-lease allocation, zero global state, safe out-of-order teardown for conforming callers, and honest documentation of the exact UB boundary.
- **Negative:** Single-owner rules remain a caller contract, not a compiler error. Mitigated through `vlint`, `make lsan` (ASan/LSan/UBSan), and `make tsan` (ThreadSanitizer).
