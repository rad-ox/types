# Ownership, Lifetime, Error Atomicity, and Time/Budget Invariants

This document specifies the memory, lifecycle, error-atomicity, and time/resource contracts for `rad-ox/types` under both **V default GC** and **`-gc none`** (target: 0 leaks under GCC ASan + LSan + UBSan, to be verified across all suites and examples in Phase 4).

V does not provide static affine/move-only ownership or automatic RAII destructors. Therefore, `rad-ox/types` enforces deterministic lifecycle through explicit single-owner contracts, non-owning `*View` read types, idempotent `destroy()`/`close()` methods, ref-counted shared state where live handles outlive owner close, and sanitizer-verified tests.

---

## 1. Dual-Mode Memory Contract (GC Default & `-gc none`)

Every public type falls into one of three ownership categories:

| Category | Examples | Cleanup required under `-gc none` | Copy rule |
|---|---|---|---|
| **Value (no heap)** | `PositiveInt`, `Range[T]`, `Bounded[T]`, `Validated[T]` (for value `T`), `Limit`, `Limits`, `Cost`, `Instant`, `Timestamp`, `SystemClock`, `MonotonicClock`, `MonotonicClockRef`, `Deadline`, `TimingSample`, `Code`, `FieldView`, `ViolationView`, `EntryView` | None | Freely copyable (except `Quota`, which is non-copyable atomic state passed by `&Quota` / `mut Quota`) |
| **Single-owner heap value** | `TypedId[T]`, `NonEmptyString`, `NonEmptyArray[T]`, `Field`, `StructuredError`, `ErrorGroup`, `Violation`, `Report`, `ValidationContext`, `Entry`, `RawEntries`, `Snapshot`, `ExecutionProfile`, `TimingReport` | Call `destroy()` (or `errors.destroy_error(err)` for `IError`) once owned use ends | **Single owner only:** do **not** destroy shallow copies; use `.clone()` to create an independent owner |
| **Shared-state handle** | `Budget` + `Lease`, `Context` + `Cancel` + `CancellationRegistration`, `ManualClock`, `Watcher` | Close lifecycle handle (`close()` / `cancel()`) and call `destroy()` on owning handles; internal heap state is freed when `ref_count == 0` | **Single owner per handle:** do not shallow-copy handles (V cannot enforce move-only statically) |

### Normative `-gc none` Invariants (Pinned to V 0.5.3)

1. **`IError` cleanup:** In V 0.5.3, `unsafe { err.free() }` executes `v_free(ie->_object)` only and does **not** dispatch to a concrete struct's `.free()` method.
   - For simple errors built with `error_with_code('literal', code)` (used in root `types`) or `errors.new_literal(code, cat, 'literal')`, the string is a static literal (`is_lit = 1`), so both `errors.destroy_error(err)` and `unsafe { err.free() }` free the box with 0 leaks.
   - For `StructuredError` carrying owned messages, `[]Field`, or wrapped `cause` chains, callers under `-gc none` **must** call `errors.destroy_error(err)` (which deep-frees owned message, fields, and recursive causal chain, then frees the box once). Never pass `error_sentinel`.
   - `wrap` and `ErrorGroup.add` take ownership only of `StructuredError` or static-literal `MessageError`; foreign custom `IError` types owning private heap buffers must not be blindly adopted.
2. **Mutex cleanup:** In V 0.5.3, `sync.Mutex` is `@[heap]`. Every mutex inside shared-state structs is allocated via `sync.new_mutex()` and released via `mtx.destroy(); unsafe { free(mtx) }` when the owning state's reference count reaches 0.
3. **Zero hidden `vlib` / interface-boxing leaks:**
   - `context.background()` dispatches inline to `time.sys_mono_now()` without interface boxing (`memdup`), achieving genuine 0 heap allocations.
   - Custom clocks pass borrowed `context.MonotonicClockRef` (function pointer + borrowed `voidptr`, 0 allocations); callers must keep the backing `ManualClock` alive until every derived `Context`/`Cancel` is destroyed.
   - `clock.parse` parses RFC3339 via a pure byte-level parser preserving `offset_minutes`, `offset_kind` (`utc_z`, `fixed_offset`, `unknown_local`), and `frac_digits` inline (zero `&Location` leak).
   - `config.Watcher` owns deep copies of `SourceSpec` sum-type variants and `Schema` strings inside a single `&WatcherState` pointer (zero interface-box leaks, zero dangling caller borrows).
   - `NonEmptyArray[T].destroy()` clears `len` before freeing (`a.items.clear(); unsafe { a.items.free() }`) so V 0.5.3's specialized `[]string.free()` frees only backing storage and never frees caller-owned `string` elements.
4. **Borrowed views vs owned clones:**
   - Read accessors returning `string` (`value()`, `key()`, `origin_of()`, `get_string()`, `find_string()`) and `*View` structs (`FieldView`, `ViolationView`, `EntryView`) are **non-owning borrows** without `destroy()` methods. Never free them; never use them after the owner's `destroy()`.
   - Methods named `clone()`, `format_rfc3339()`, `format_rfc3339_utc()`, `format_safe()`, `format_redacted()`, `snapshot()` return **independent owned values** that the caller must release under `-gc none`.
5. **Idempotence of `destroy()` and `close()` on the single owner:**
   - Every `destroy()` zeros pointers, lengths, capacities, and flags after releasing resources so repeated `destroy()` calls on the same owner variable are safe no-ops.
   - Same-owner idempotence does **not** make destroying two shallow copies safe.

---

## 2. Shared-State Handles, Aliasing, and Teardown Boundaries

### `Budget` and `Lease` (`types.resources`)
- `Lease` is a small opaque single-owner value token `(state_ptr, slot, generation, amount)` with **0 per-lease heap allocation**.
- Each active `Lease` increments `BudgetState.ref_count` on `acquire()` and decrements it on its single logical release (`lease.close()`):
  - Repeated `l.close(); l.close()` on the **same `Lease` variable** is strictly idempotent (`l` is zeroed on the first call).
  - Calling `lease.close()` after `budget.close()` or `budget.destroy()` is **100% safe** for the single logical `Lease` owner because that unclosed `Lease` keeps `BudgetState` alive until `lease.close()` runs.
  - **Honest aliasing boundary:** semantic copying of `Lease` is forbidden by contract. While `BudgetState` is still alive (e.g., before `budget.destroy()` drops the last reference), closing an accidental copy `l2.close()` is generation-checked and returns quota at most once. Closing a stale alias copy **after** both `budget.destroy()` and the original `lease.close()` have already freed `BudgetState` is undefined (dangling pointer; cannot be checked in V without GC or a global handle registry).
- **Hierarchical locking order:** Ancestor chains (fixed ceiling `max_hierarchy_depth = 32`) are collected leaf-to-root on the stack and locked strictly **root-to-leaf** before verifying/reserving, then unlocked leaf-to-root.

### `Context`, `Cancel`, and `CancellationRegistration` (`types.context`)
- Parent and child `Context` nodes share ref-counted `ContextState`.
- `Context.destroy()` drops the handle's ref-count without detaching a live node that still has an active `Cancel` or living child; parent unlinking and memory release occur when `ref_count == 0`.
- Calling `cancel.cancel()` transitions `done = true` under lock, marks pending callbacks `.queued`, collects them, and invokes each outside the lock (transitioning `.queued -> .executing -> .empty`).
- `CancellationRegistration.close()` unregisters `.registered` or `.queued` callbacks before they execute; if another thread is currently executing the callback (`.executing`), `close()` waits until the callback returns so `user_data` can be safely freed afterward. If invoked reentrantly from inside its own executing callback (matching `sync.thread_id()`), `close()` returns immediately without deadlocking.
- Custom clock callbacks in `evaluate_state()` and `remaining()` execute outside `ContextState.mtx` with a pinned reference, preventing lock-inversion deadlocks if a clock callback inspects the context.
- `transition_done()` propagates across arbitrarily deep child trees iteratively (zero recursion stack overflow).
- No background timer threads are spawned: deadlines are evaluated cooperatively against `MonotonicClockRef` / `time.sys_mono_now()` on `check()`, `is_done()`, `cause_code()`, and `remaining()`.

---

## 3. Error Atomicity Matrix

| Module | Operation | State on Error |
|---|---|---|
| `types` | All constructors (`id`, `positive`, `non_empty`, `non_empty_string`, `range`, `bounded`, `validated`) | No value produced; no leaked heap allocations |
| `types` | `NonEmptyArray.set`, `NonEmptyArray.push` | Unchanged on out-of-bounds / uninitialized / overflow |
| `types.errors` | `ErrorGroup.add(err)` | Unchanged when full (`Code.limit_exceeded`); **caller retains ownership of rejected `err`** |
| `types.validate` | `Report.add`, `Report.add_error` | Existing violations list unchanged when full (`err_report_full`); `truncated` set to `true` |
| `types.validate` | `ValidationContext.step`, `enter` | Rejected step (`err_step_limit_exceeded`) or depth (`err_depth_limit_exceeded`) leaves path stack unchanged |
| `types.resources` | `Quota.try_acquire`, `Quota.release` | Atomic CAS: counter completely unchanged on false or error |
| `types.resources` | `Budget.acquire`, `Budget.try_acquire` | All ancestor and local `used` and `active_leases` unchanged on failure (all-or-nothing rollback) |
| `types.context` | `with_cancel`, `with_deadline`, `with_timeout`, `on_cancel` | Parent state unchanged on invalid options/timeout, nil callback, or capacity limit |
| `types.clock` | `ManualClock.advance(delta)` | Preflights both monotonic and wall arithmetic before mutating; both unchanged on negative delta or overflow |
| `types.config` | `Watcher.reload`, `Watcher.wait_change` | Last valid `Snapshot` and `version` preserved completely untouched on any source/parse/validation/cancel error |
| `types.realtime` | `measure`, `measure_with_budget`, `summarize_samples` | No partial `TimingReport` leaked; temporary scratch and reserved memory lease released immediately on error |

---

## 4. Time Domains and Resource Budgets

1. **Wall clock vs monotonic clock:**
   - Civil time (`clock.Timestamp`, `clock.SystemClock`) carries explicit `TimeSource`, `offset_minutes`, `offset_kind` (`utc_z`, `fixed_offset`, `unknown_local`), and `frac_digits`. Wall clocks may jump (NTP) and must never measure elapsed durations or enforce timeouts.
   - Monotonic `Instant` carries a `domain_id` (`0` = OS system monotonic, unique `>0` per `ManualClock`), rejecting cross-clock `elapsed()` or `Deadline` checks with `err_clock_domain_mismatch`.
2. **Resource accounting honesty:**
   - `resources.Budget` enforces application-level reservations (`sum(active_leases) <= hard`); OS-level hard enforcement (cgroups, `rlimit`) is external.
   - `resources.Cost` explicitly tags `.measured`, `.estimated`, or `.unavailable` (returning `none` when unavailable).
   - `realtime.measure_with_budget` reserves checked actual bytes (`iterations * (sizeof(TimingSample) + sizeof(u64))`) and retains the `Lease` inside `TimingReport` until `TimingReport.destroy()` releases it.
3. **Realtime timing honesty:**
   - `TimingReport.is_wcet_certified()` always returns `false`: observed quantiles/maxima are never WCET proof. Target HIL validation is mandatory before making real-time promises.
