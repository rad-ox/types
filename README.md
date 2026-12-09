# types

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![V 0.5.3](https://img.shields.io/badge/V-0.5.3-5d87bf.svg)
[![8 modules](https://img.shields.io/badge/modules-8-2ea44f.svg)](#modules)
[![GitHub Sponsors](https://img.shields.io/badge/Sponsor-rad--ox-ea4aaa?logo=githubsponsors)](https://github.com/sponsors/rad-ox)

Zero-dependency V foundation library: domain types, structured errors, boundary
validation, resource budgets, monotonic context, clocks, typed config, and
realtime timing profiles.

Target baseline: **V 0.5.3** (`.v-commit`), **GC default and `-gc none`**
(0 leaks verified on Linux x86-64 via `make lsan`), **`vlint` 0.2.0**
(`vlint.toml`), and **DRIFT 0.14.1** schema `0.3` (`.drift-revision`).

## Modules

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
make check-imports     # enforce acyclic internal DAG and strict vlib-only allow-list
make ext-probe         # verify external VMODULES consumer imports (GC default and -gc none)
make fmt               # verify V formatting
make vet               # reject any v vet diagnostic
make test              # run all unit, law, and model tests + examples (GC default)
make lsan              # run all module tests + examples under -gc none + ASan/LSan/UBSan (0 leaks)
make lint              # run vlint policy check (gc_none = true, v_version = 0.5.3)
make drift-check       # validate .drift/ config, profile, and 8 approved contracts
make drift-gate        # execute drift_tests/ bridge suite + contract mutants and run drift gate
make bridge-provenance # verify SHA-256 digests of vendored bridges/drift_v
make check             # run all checks end-to-end
```

GitHub Actions CI runs native checks on Linux and Windows plus Linux `ext-probe`, `lsan`, and `bridge-provenance`.

## Documentation

- [Architecture & Acyclic DAG](docs/architecture.md)
- [Ownership, Lifetime (`-gc none`), Error Atomicity, Time & Budgets](docs/ownership-lifetime.md)
- [Mathematical Laws & Compliance Suites](docs/laws.md)
- [API Design Standard](docs/api-design.md)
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

## Support and contributions

- [Contributing](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md)
- [Support](SUPPORT.md) and [security reporting](SECURITY.md)
- [Changelog](CHANGELOG.md)

## Sponsor

Support development on GitHub Sponsors: [https://github.com/sponsors/rad-ox](https://github.com/sponsors/rad-ox).

## License

MIT License ([`LICENSE`](LICENSE)).

