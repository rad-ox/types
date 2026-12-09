# base

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![V 0.5.3](https://img.shields.io/badge/V-0.5.3-5d87bf.svg)
[![8 modules](https://img.shields.io/badge/modules-8-2ea44f.svg)](#modules)
[![GitHub Sponsors](https://img.shields.io/badge/Sponsor-rad--ox-ea4aaa?logo=githubsponsors)](https://github.com/sponsors/rad-ox)

Zero-dependency V foundation library: domain types, structured errors, boundary
validation, resource budgets, monotonic context, clocks, typed config, and
realtime timing profiles.

Target baseline: **V 0.5.3** (`.v-commit`), **GC default and `-gc none`**
(0 leaks verified on Linux x86-64 via `make lsan`), **`vlint` 0.2.1**
(`vlint.toml`), and **DRIFT 0.14.1** schema `0.3` (`.drift-revision`).

## Modules

The `radoxv/base` repository contains `v.mod` and the `base.v` root module alongside eight sibling submodule directories. In-repo tests and examples use the same `import base.<submodule>` paths as external consumers with `base/` directly under a `VMODULES` entry.

| Priority | Module | Import | Responsibility | Internal imports |
|---|---|---|---|---|
| P0 | `types` | `import base.types` | Verified domain value types (`TypedId[T]`, `PositiveInt`, `NonEmptyString`, `NonEmptyArray[T]`, `Range[T]`, `Bounded[T]`, `Validated[T]`) | none |
| P0 | `errors` | `import base.errors` | Structured `IError` errors, semantic `Code` categories (`category_of`), policy-driven secret redaction (`Field`, `RedactionPolicy`), `wrap`/causal chain, bounded `ErrorGroup` | none |
| P0 | `validate` | `import base.validate` | Boundary `Violation`/`ViolationView`, fail-closed bounded `Report`, `Rule[T]`, metered `ValidationContext`, `CrossFieldRule[T]` | `base.types`, `base.errors` |
| P0 | `resources` | `import base.resources` | Explicit `Limit`/`Limits`, `Cost`, atomic `Quota`, hierarchical `Budget` with atomic rollback, opaque single-owner `Lease` | `base.errors` |
| P1 | `context` | `import base.context` (alias `as bctx` if co-imported with vlib `context`) | Monotonic deadline `Context` (zero-alloc `background()`, child never extends parent), idempotent `Cancel`, non-negative `remaining()`, reentrancy-safe `CancellationRegistration` | `base.errors` |
| P1 | `clock` | `import base.clock` | Separated civil `SystemClock`, domain-tagged `Instant`/`MonotonicClock`, non-regressing `ManualClock`, offset+precision-preserving RFC3339 `Timestamp`, context-aware `sleep`/`wait_until` | `base.errors`, `base.context` |
| P2 | `config` | `import base.config` | Explicit-precedence `SourceSpec`/`Source` (`MemorySource`, `FileSource`, `EnvSource`, `ArgsSource`), fail-closed `Schema`, policy-redacted immutable `Snapshot`, atomic `Watcher` (`open_watcher`, `reload`, `wait_change`) | `base.errors`, `base.validate`, `base.context` |
| P2 | `realtime` | `import base.realtime` | Fail-closed `ExecutionProfile`, domain-checked monotonic `Deadline`, bounded `TimingReport` & `measure`/`measure_with_budget` (0 dependency on `bench`; `is_wcet_certified()` always `false`) | `base.errors`, `base.clock`, `base.context`, `base.resources` |

## Quick Start

```sh
export V_C_ERROR_BUG_REPORT_DISABLED=1
make check-imports     # enforce acyclic internal DAG and strict vlib-only allow-list
make ext-probe         # verify external VMODULES consumer imports (GC default and -gc none)
make fmt               # verify V formatting
make vet               # reject any v vet diagnostic
make test              # run all unit, law, and model tests + examples (GC default)
make lsan              # run all module tests + examples under -gc none + ASan/LSan/UBSan (0 leaks)
make tsan              # run concurrent module suites under -gc none + ThreadSanitizer (0 races)
make lint              # run vlint policy check (gc_none = true, v_version = 0.5.3)
make drift-check       # validate .drift/ config, profile, and 8 approved contracts
make drift-gate        # execute drift_tests/ bridge suite + contract mutants and run drift gate
make bridge-provenance # verify SHA-256 digests of vendored bridges/drift_v
make check             # run all checks end-to-end
```

GitHub Actions CI runs native checks on Linux and Windows plus Linux `ext-probe`, `lsan`, `tsan`, pinned `vlint 0.2.1`, and `bridge-provenance`.

## Documentation

- [Architecture & Acyclic DAG](docs/architecture.md) · [ADRs & Language Constraints](docs/adr/README.md)
- [Ownership, Lifetime (`-gc none`), Error Atomicity, Time & Budgets](docs/ownership-lifetime.md)
- [Mathematical Laws & Compliance Suites](docs/laws.md)
- [API Design Standard](docs/api-design.md)
- [Behaviour Contracts (DRIFT)](docs/contract.md) · [Verification Strategy](docs/testing.md) · [Governance](docs/governance.md) · [Evidence](docs/evidence.md)
- Examples: [minimal (`examples/basic`)](examples/basic/main.v) · [end-to-end 8-module pipeline (`examples/e2e`)](examples/e2e/main.v)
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

The 8 contracts in `.drift/contracts/base-*.toml` declare 75 cases and use `.drift/config.toml` and the unchanged `.drift/profiles/types-api@1.toml` profile. Check current owner approval with `drift status .drift` and verify the contracts with `make drift-gate`, using the vendored bridge `bridges/drift_v/` (`make bridge-provenance`).

## Support and contributions

- [Contributing](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md)
- [Support](SUPPORT.md) and [security reporting](SECURITY.md)
- [Changelog](CHANGELOG.md)

## Sponsor

Support development on GitHub Sponsors: [https://github.com/sponsors/rad-ox](https://github.com/sponsors/rad-ox).

## License

MIT License ([`LICENSE`](LICENSE)).

