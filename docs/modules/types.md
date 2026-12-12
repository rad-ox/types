# Module `base.types` (P0 — Layer 1)

- **Import:** `import base.types`
- **File:** `types/types.v` (`module types`), a submodule under the `base.v` root.
- **Runtime imports:** `base.errors` and `math` (vlib). No dependency on `base.validate`.
- **Canonical owner of:** `TypedId[T]`, `PositiveInt`, `NonEmptyString`, `NonEmptyArray[T]`, `Range[T]`, `Bounded[T]`, `Validated[T]`.

Does not reinvent V's native `?T`, `!T`, or `IError`.

## Error Codes (`1000..1099`)

| Constant | Code | Meaning |
|---|---|---|
| `err_invalid_input` | `1001` | Malformed input (e.g., control byte or NUL in `TypedId`, invalid UTF-8 in `NonEmptyString`) |
| `err_empty_input` | `1002` | Empty string or empty slice where non-empty is required |
| `err_non_positive` | `1003` | Integer `<= 0` passed to `positive()` |
| `err_out_of_bounds` | `1004` | Value outside `[min, max]` or invalid index |
| `err_invalid_range` | `1005` | `lo > hi` in `range()` or `min > max` in `bounded()` |
| `err_nan_or_inf` | `1006` | `NaN` or `±Inf` passed to `range()` or `bounded()` |
| `err_validation_failed` | `1007` | Predicate failed in `validated()`, or uninitialized zero value accessed |
| `err_overflow` | `1008` | Checked integer arithmetic overflow |

Errors created by `base.types` use `errors.new_literal` with category `.invalid_input` and static literal messages. Callers under `-gc none` release them with `errors.destroy_error(err)`. `validated_with()` propagates caller-supplied rule errors unchanged.

## Public Types & Operations

| Type / Operation | Preconditions & Invariants | Zero Value | Ownership & Cost |
|---|---|---|---|
| `TypedId[T]` · `id[T](raw string) !TypedId[T]` | Phantom domain tag `T` prevents implicit conversion across domains (e.g. `TypedId[User]` ≠ `TypedId[Order]`). Rejects empty strings, NUL (`0x00`), ASCII control bytes (`< 0x20` or `0x7f`), and invalid UTF-8. Clones `raw`. | `TypedId[T]{}` has `is_valid() == false`, `value() == ''`. | Single owner of owned `raw`; `value()` returns borrowed view O(1); `clone()` allocates; `destroy()` frees `raw` idempotently. |
| `PositiveInt` · `positive(value i64) !PositiveInt` | `value > 0`. `value() i64` returns `0` on zero value (unambiguously outside `> 0`), while `checked_value() !i64` fails closed with `err_validation_failed` on zero value (matching `Bounded[T].value() !T` and `Validated[T].value() !T`). `checked_add(other) !PositiveInt` checks `i64` overflow before adding. | `PositiveInt{}` has `val == 0`, `is_valid() == false`. | Value type, 0 heap allocation, O(1). |
| `NonEmptyString` · `non_empty_string(text string) !NonEmptyString` | Valid UTF-8 with `len_bytes() >= 1`. Explicitly defines length as both **UTF-8 bytes** (`len_bytes()`) and **Unicode scalar values / runes** (`len_runes()`) — **not** UAX #29 extended grapheme clusters. Clones `text`. Also provides `non_empty_trimmed_string(text string) !NonEmptyString` requiring at least one non-ASCII-whitespace byte. | `NonEmptyString{}` has `is_valid() == false`, `len_bytes() == 0`. | Single owner; `value()` returns borrowed view; `clone()` allocates; `destroy()` frees `raw` idempotently. |
| `NonEmptyArray[T]` · `non_empty[T](items []T) !NonEmptyArray[T]`, `non_empty_from_first[T](first T, rest []T) !NonEmptyArray[T]` | Always `len() >= 1` once constructed. **No method can empty a valid `NonEmptyArray[T]`** (`set(index, val) !`, `push(val) !`, `copy_into(mut dst) !int`). `first() ?T`, `last() ?T`, `at(index) ?T` return `none` on zero value or OOB. | `NonEmptyArray[T]{}` has `len() == 0`, `is_valid() == false`. | Owns backing slice only (shallow copy of `T`). `destroy()` clears `len` before freeing (`a.items.clear(); unsafe { a.items.free() }`) so even `NonEmptyArray[string]` never frees caller-owned elements. |
| `Range[T]` · `range[T](lo T, hi T) !Range[T]` | Half-open `[lo, hi)` over numeric ordered types with `lo <= hi`. Rejects `NaN` and `±Inf` for `f32`/`f64`. `is_empty()` iff `lo == hi`. `contains(v)` iff `lo <= v && v < hi`. `overlaps(other)` and `intersect(other) ?Range[T]` obey half-open interval algebra (empty ranges intersect to `none`). Free function `span_i64(r Range[i64]) !i64` computes checked width. | `Range[T]{}` has `lo == 0, hi == 0` (valid empty half-open range `[0, 0)`). | Value type, 0 heap allocation, O(1). |
| `Bounded[T]` · `bounded[T](value T, min T, max T) !Bounded[T]` | Closed `[min, max]` with `min <= value && value <= max`. Rejects `NaN` and `±Inf` for `f32`/`f64`, rejects `min > max`. Immutable: `value() !T` and `with_value(next) !Bounded[T]` fail closed on zero value. | `Bounded[T]{}` has `is_valid() == false` (fail closed!). | Value type, 0 heap allocation, O(1). |
| `Validated[T]` · `validated[T](value T, rule fn (T) bool) !Validated[T]`, `validated_with[T](value T, rule fn (T) !) !Validated[T]` | Wraps a value only after non-nil `rule` succeeds; private field prevents unvalidated mutation. Does not carry rule identity at the type level (use `TypedId[Tag]` for nominal tagging). `value() !T` fails closed with `err_validation_failed` on zero value (`valid == false`). | `Validated[T]{}` has `valid == false` (fail closed!). | Value wrapper (inherits `T`'s ownership); O(rule). |

## Concurrency
All types are single-owner values without interior mutability (except `NonEmptyArray[T]` mutation via `mut` receiver, which requires external synchronization).
