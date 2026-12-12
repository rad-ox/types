# Module `base.validate` (P0 — Layer 2)

- **Import:** `import base.validate`
- **Directory:** `validate/` (`module validate`)
- **Runtime imports:** `base.types`, `base.errors`.
- **Canonical owner of:** `Violation`, `ViolationView`, `Report`, `Rule[T]`, `ValidationLimits`, `ValidationContext`, `CrossFieldRule[T]`.

Validates data at system boundaries and aggregates structured diagnostics without library-side mutation of input. Does **not** redefine `base.types.Bounded`, `base.types.Range`, or `base.types.Validated`.

## Error Codes (`3000..3099`)

| Constant | Code | Meaning |
|---|---|---|
| `err_invalid_limit` | `3001` | Non-positive `max_violations`, `max_steps`, or `max_depth` |
| `err_validation_failed` | `3002` | Boundary validation produced one or more violations |
| `err_report_full` | `3003` | `Report` reached `max_violations` (sets `truncated = true`, leaves existing items unchanged) |
| `err_invalid_path` | `3004` | Empty path/segment, invalid UTF-8, control/NUL byte, or `.` inside a `ValidationContext.enter()` segment |
| `err_step_limit_exceeded` | `3005` | `ValidationContext.step()` reached `max_steps` |
| `err_depth_limit_exceeded` | `3006` | `ValidationContext.enter()` reached `max_depth` |
| `err_uninitialized` | `3007` | Operation attempted on zero-value or post-`into_report()` `Report`/`ValidationContext` |
| `err_nil_rule` | `3008` | Nil `Rule[T]` or nil `CrossFieldRule[T].check_fn` |

## Public Types & Operations

| Type / Operation | Preconditions & Invariants | Ownership & Costs |
|---|---|---|
| `Violation` / `ViolationView` · `new_violation(path, code, message)!` | Private fields preserve validated non-empty UTF-8 `path` free of control/NUL bytes. `message` must never include raw secrets. | `Violation` owns cloned strings (`destroy()` on single owner). `ViolationView` is a non-owning read view returned by `Report.at(i)`. |
| `Report` · `new_report(max_violations int) !Report` | Explicit `max_violations > 0`. Zero value `Report{}` has `is_valid() == false` (fail closed). `add` / `add_error` preserve deterministic order; at cap, mark `truncated = true`, leave items unchanged, and return `err_report_full` (`3003`). `is_valid()` iff `initialized && len() == 0 && !truncated`. `to_error() ?IError` returns `none` when valid. | Single owner. `add_error` borrows `err` (caller retains ownership). `at(i) ?ViolationView` prevents accidental double-free. `destroy()` frees every `Violation` and backing slice. |
| `Rule[T]` · `check[T](value, rule, max_violations)!`, `check_all[T](value, rules, max_violations)!` | `pub type Rule[T] = fn (T, mut Report) !`. Rejects nil rules with `err_nil_rule`. Stops cleanly on `err_report_full` preserving `truncated = true`. | Returns owned `Report`. |
| `ValidationLimits` & `ValidationContext` · `new_context(limits)!`, `run_with_context[T](value, limits, check_fn)!` | Requires `max_violations > 0`, `max_steps > 0`, `max_depth > 0`. `enter(segment)!` rejects `.` inside `segment` (`err_invalid_path`) and depth `>= max_depth` (`err_depth_limit_exceeded`). `leave()` frees popped segment. `step()!` enforces metered work (`err_step_limit_exceeded`). `into_report() !Report` transfers report and marks `vc` uninitialized. Prefer `run_with_context` in functions returning `!Report` under `-gc none` so `ValidationContext` lifecycle is managed with 0 leaks. | Single owner; `destroy()` frees `path` (`[]string.free()`) and unextracted `report` cleanly without double-free. |
| `CrossFieldRule[T]` · `check_cross_field[T](value, rules, limits)!` | Rejects nil `check_fn` with `err_nil_rule`; charges one metered step per rule before invocation. | Returns owned `Report`; frees context buffers on error or return. |
| Boundary adapters reusing `base.types` | `check_range[T]`, `check_positive`, `check_non_empty_string` | Delegates directly to `base.types` predicates without duplicating domain types. |

## Concurrency
`Violation`, `Report`, and `ValidationContext` are single-owner and not thread-safe.
