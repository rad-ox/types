# `rad-ox/types`

Zero-dependency root foundation for the V6 ecosystem (`repo_cohort == "types"`).
Target baseline: **V 0.5.3** (`.v-commit`), **GC default + `-gc none` (0 leaks verified locally on Linux x86-64 via `make lsan`)**, **`vlint` 0.2.0** (`vlint.toml`), and **DRIFT 0.14.1** schema `0.3` (`.drift-revision`).

## Modules (8 surfaces, 0 external runtime dependencies)

Root-level V module layout (`v.mod` at repo root alongside `types.v` and 7 submodule directories) so both in-repo tests/examples and external `VMODULES` consumers import `types` and `types.<submodule>` identically.

| Priority | Module | Import | Responsibility | Internal imports |
|---|---|---|---|---|
| P0 | `types` | `import types` | Verified domain value types (`TypedId[T]`, `PositiveInt`, `NonEmptyString`, `NonEmptyArray[T]`, `Range[T]`, `Bounded[T]`, `Validated[T]`) | none |
| P0 | `errors` | `import types.errors` | Structured `IError` errors, semantic `Code` categories (`category_of`), policy-driven secret redaction (`Field`, `RedactionPolicy`), `wrap`/causal chain, bounded `ErrorGroup` | none |
| P0 | `validate` | `import types.validate` | Boundary `Violation`/`ViolationView`, fail-closed bounded `Report`, `Rule[T]`, metered `ValidationContext`, `CrossFieldRule[T]` | `types`, `types.errors` |
| P0 | `resources` | `import types.resources` | Explicit `Limit`/`Limits`, `Cost`, atomic `Quota`, hierarchical `Budget` with atomic rollback, opaque single-owner `Lease` | `types.errors` |
| P1 | `context` | `import types.context` (alias `as tctx` if co-imported with vlib `context`) | Monotonic deadline `Context` (zero-alloc `background()`, child never extends parent), idempotent `Cancel`, non-negative `remaining()`, reentrancy-safe `CancellationRegistration` | `types.errors` |
| P1 | `clock` | `import types.clock` | Separated civil `SystemClock`, domain-tagged `Instant`/`MonotonicClock`, non-regressing `ManualClock`, offset+precision-preserving RFC3339 `Timestamp`, context-aware `sleep`/`wait_until` | `types.errors`, `types.context` |
| P2 | `config` | `import types.config` | Explicit-precedence `SourceSpec`/`Source` (`MemorySource`, `FileSource`, `EnvSource`, `ArgsSource`), fail-closed `Schema`, policy-redacted immutable `Snapshot`, atomic `Watcher` (`open_watcher`, `reload`, `wait_change`) | `types.errors`, `types.validate`, `types.context` |
| P2 | `realtime` | `import types.realtime` | Fail-closed `ExecutionProfile`, domain-checked monotonic `Deadline`, bounded `TimingReport` & `measure`/`measure_with_budget` (0 dependency on `bench`; `is_wcet_certified()` always `false`) | `types.errors`, `types.clock`, `types.context`, `types.resources` |

## Quick Start

```sh
export V_C_ERROR_BUG_REPORT_DISABLED=1
make check-imports   # enforce acyclic internal DAG and strict vlib-only allow-list
make ext-probe       # verify external VMODULES consumer imports (GC default and -gc none)
make fmt             # verify V formatting
make vet             # reject any v vet diagnostic
make test            # run all unit, law, and model tests + examples (GC default)
make lsan            # run all module tests + examples under -gc none + ASan/LSan/UBSan (0 leaks)
make lint            # run vlint policy check (gc_none = true, v_version = 0.5.3)
make drift-check     # validate .drift/ config, profile, and 8 approved contracts
make drift-gate      # execute drift_tests/ bridge suite + contract mutants and run drift gate
make bridge-provenance # verify SHA-256 digests of vendored bridges/drift_v
make check           # run all checks end-to-end
```

Verification status: all 8 modules, 16 unit/law suites, `examples/basic/main.v`, and 8 DRIFT bridge suites (64 cases) pass `make check` locally on Linux x86-64 (`check-imports`, `ext-probe`, `fmt`, `vet`, `test`, `lsan` at 0 leaks, `lint` at 0 errors/warnings, `drift-check`, `drift-gate` `8/8` green, and `bridge-provenance`). GitHub Actions CI runs the 3-OS native matrix plus Linux `ext-probe`, `lsan`, and `bridge-provenance`.

## Documentation

- [Architecture & Acyclic DAG](docs/architecture.md)
- [Ownership, Lifetime (`-gc none`), Error Atomicity, Time & Budgets](docs/ownership-lifetime.md)
- [Mathematical Laws & Compliance Suites](docs/laws.md)
- [API Design Standard 0.2](docs/api-design.md)
- [Behaviour Contracts (DRIFT)](docs/contract.md) · [Verification Strategy](docs/testing.md) · [Governance](docs/governance.md) · [Evidence](docs/evidence.md)
- Module specifications:
  [types](docs/modules/types.md) ·
  [errors](docs/modules/errors.md) ·
  [validate](docs/modules/validate.md) ·
  [resources](docs/modules/resources.md) ·
  [context](docs/modules/context.md) ·
  [clock](docs/modules/clock.md) ·
  [config](docs/modules/config.md) ·
  [realtime](docs/modules/realtime.md)

## DRIFT Governance & Verification

`.drift/config.toml`, `.drift/profiles/types-api@1.toml`, and all 8 contracts in `.drift/contracts/types-*.toml` are owner-approved (`drift status .drift`: `8/8 current`, 64 cases) and verified via `make drift-gate` using the vendored bridge `bridges/drift_v/` (`make bridge-provenance`).

For hardened signed approvals, protected CI workflows, and owner-authenticated CLI digests (`ci/drift-cli.sha256`), follow `docs/governance.md` and `docs/evidence.md`.

## License & Community

MIT License ([LICENSE](LICENSE)). See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), [SUPPORT.md](SUPPORT.md), and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

