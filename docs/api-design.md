# API Design Guidelines — `rad-ox/types`

Concise design rules and review checklist for public APIs in `rad-ox/types`.
Approved behavioural guarantees live in `.drift/contracts/types-*.toml`; this
document defines conventions for evolving the library consistently.

## 1. Core Principles

1. **Native first.** Prefer V and `vlib` primitives (`[]T`, `map`, `string`, `?T`,
   `!T`, `IError`, `time.Duration`, `time.Time`) before introducing wrapper types.
   Only introduce a custom type where pinned V 0.5.3 `vlib` lacks required
   semantics or leaks under `-gc none`.
2. **Concrete types before interfaces.** Add an interface only when there are at
   least two real implementations/consumers or an explicit external boundary.
   Keep interfaces small and consumer-owned.
3. **Mechanism over policy.** Never hide project defaults inside library code.
   Require explicit positive bounds, redaction policies, source precedence, and
   execution profiles; fail closed when unset or invalid.
4. **Fail-closed zero values.** Struct zero values (`Struct{}`), `.unset`, and
   `.unavailable` states must be detectable and rejected rather than silently
   treated as valid defaults.
5. **Visible costs and lifetimes.** Document allocations, copies, locking,
   blocking, precision, and ownership transfer. Every owning type or handle must
   have an explicit, idempotent cleanup path (`close()` / `destroy()`) verified
   leak-free under `-gc none` (`make lsan`).
6. **Error atomicity.** A failing mutating operation must leave observable state
   identical to pre-call state.
7. **Zero external runtime dependencies.** Only V 0.5.3 `vlib` and strictly
   downward internal imports are permitted (`python3 tools/check_imports.py`).

## 2. Public Naming Conventions

Use English identifiers: `snake_case` for functions/fields and `PascalCase` for
types. Avoid generic filler suffixes (`Manager`, `Helper`, `Service`, `Base`,
`Impl`) unless technically accurate.

| Verb / Name | Meaning | Avoid using for |
| --- | --- | --- |
| `new` / `new_x` | Construct a local value or object | Starting background threads or network I/O |
| `open` | Acquire an external or OS-backed handle | Allocating a plain struct or array |
| `close` | End handle access (idempotent) | Implicit flush/commit without documentation |
| `destroy` | Release owned memory/resources (idempotent under `-gc none`) | Partial reset |
| `acquire` / `release` | Reserve or return quota/lease | Generic ownership transfer |
| `reset` | Return to a reusable initial state | Destroying the handle |
| `get` / `at` / `find` | Key lookup / indexed access / optional search | Hidden network fetches or auto-insertion |
| `contains` / `has_x` / `is_x` | Pure predicate | Mutating state |
| `len` / `cap` | Element count / reserved capacity | Byte size (use `size_bytes`) |
| `try_x` | Non-blocking attempt | Any fallible function that may block |

## 3. Absence, Errors, and Codes

- Use `?T` for ordinary absence (e.g., missing lookup key) and `!T` for failure
  conditions. Do not conflate I/O or validation failures with "not found".
- Define stable local integer error codes (`err_*`) and semantic categories
  (`types.errors.Code`). Tests and DRIFT contracts assert on stable codes rather
  than fragile diagnostic prose.
- Redact secrets only through an explicit caller-provided policy or replacement
  string — never hard-code redaction literals.

## 4. API Review Checklist

Before adding or changing a public symbol:

- [ ] Native V/`vlib` option considered first; any new type justifies its gap.
- [ ] Zero value fails closed and boundary/overflow inputs are rejected cleanly.
- [ ] Mutation preserves observable state on error (error atomicity).
- [ ] Ownership, borrowing, and `-gc none` cleanup (`close`/`destroy`) are explicit and verified with `make lsan` (0 leaks).
- [ ] Internal import DAG stays acyclic (`make check-imports`) and `v.mod` stays zero-dependency.
- [ ] Unit tests, law tests, module docs (`docs/modules/*.md`), and DRIFT contracts are updated consistently.
