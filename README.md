# base

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![V 0.5.3](https://img.shields.io/badge/V-0.5.3-5d87bf.svg)
[![8 submodules](https://img.shields.io/badge/submodules-8-2ea44f.svg)](#modules)
[![GitHub Sponsors](https://img.shields.io/badge/Sponsor-rad--ox-ea4aaa?logo=githubsponsors)](https://github.com/sponsors/rad-ox)

Zero-dependency foundation library for predictable, resource-bounded **V** systems.

- **Zero external runtime dependencies** — pure V 0.5.3 `vlib` with an enforced acyclic internal DAG.
- **Fail-closed semantics** — uninitialized zero values, missing bounds, unset policies, and cross-clock mismatches fail explicitly instead of silently falling back to hidden defaults.
- **Dual memory mode (GC default & `-gc none`)** — verified **0 leaks** under GCC ASan/LSan/UBSan (`make lsan`) and **0 data races** under ThreadSanitizer (`make tsan`).
- **Honest guarantees** — application-level budgets do not claim OS isolation; observed timing reports always return `is_wcet_certified() == false`.

## Installation

Add `radoxv/base` to your `v.mod`:

```v
Module {
	name: 'my_app'
	version: '0.1.0'
	dependencies: ['https://github.com/radoxv/base']
}
```

Or install directly into `VMODULES`:

```sh
v install https://github.com/radoxv/base
```

Import only the submodules you need (`import base.types`, `import base.errors`, `import base.resources`, …).

## Quick Start

```v
module main

import time
import base.context as bctx
import base.errors
import base.resources
import base.types

struct ServiceTag {}

fn main() {
	mut svc := types.id[ServiceTag]('telemetry-ingest-01') or { panic(err) }
	defer {
		svc.destroy()
	}

	port := types.bounded[int](8080, 1, 65535) or { panic(err) }
	port_val := port.value() or { panic(err) }

	mut root := bctx.background()
	mut ctx, mut cancel := bctx.with_timeout_bounded(mut root, 50 * time.millisecond, 4,
		4) or { panic(err) }
	defer {
		cancel.close()
		ctx.destroy()
	}

	mut budget := resources.new_budget(resources.BudgetOptions{
		limits:            resources.Limits{
			soft: resources.finite_limit(4096)
			hard: resources.finite_limit(8192)
		}
		max_active_leases: 4
	}) or { panic(err) }
	defer {
		budget.destroy()
	}

	mut lease := budget.acquire(1024) or {
		msg := errors.format_safe(err)
		errors.destroy_error(err)
		panic(msg)
	}
	defer {
		lease.close()
	}

	ctx.check() or { panic(err) }
	line := '${svc.value()}:${port_val} reserved=${budget.used()}'
	defer {
		unsafe { line.free() }
	}
	println(line)
}
```

See the runnable examples for complete patterns (both verified with 0 leaks under `-gc none`):
- [`examples/basic/main.v`](examples/basic/main.v) — minimal `base.types` usage
- [`examples/e2e/main.v`](examples/e2e/main.v) — full 8-submodule pipeline (`config` → `types` → `validate` + `errors` → `clock` + `context` → `resources` → `realtime`)

## Modules

Root module `base.v` (`import base`) exposes `base.version` alongside eight symmetric submodules:

| Module | Import | Responsibility | Internal imports |
|---|---|---|---|
| [`types`](docs/modules/types.md) | `import base.types` | Verified domain value types (`TypedId[T]`, `PositiveInt`, `NonEmptyString`, `NonEmptyArray[T]`, `Range[T]`, `Bounded[T]`, `Validated[T]`) | none |
| [`errors`](docs/modules/errors.md) | `import base.errors` | Structured `IError`, semantic `Code` categories, policy-driven secret redaction (`Field`, `RedactionPolicy`), causal `wrap`, bounded `ErrorGroup`, `format_safe` | none |
| [`validate`](docs/modules/validate.md) | `import base.validate` | Boundary `Violation`/`ViolationView`, bounded `Report`, `Rule[T]`, metered `ValidationContext`, `run_with_context`, `CrossFieldRule[T]` | `base.types`, `base.errors` |
| [`resources`](docs/modules/resources.md) | `import base.resources` | Explicit `Limit`/`Limits`, `Cost`, atomic `Quota`, hierarchical `Budget` with all-or-nothing rollback, opaque single-owner `Lease` | `base.errors` |
| [`context`](docs/modules/context.md) | `import base.context` *(alias `as bctx` alongside vlib `context`)* | Zero-alloc `background()`, monotonic deadlines (child never extends parent), idempotent `Cancel`, non-negative `remaining()`, reentrancy-safe `CancellationRegistration` | `base.errors` |
| [`clock`](docs/modules/clock.md) | `import base.clock` | Separated civil `SystemClock`, domain-tagged `Instant`/`MonotonicClock`, non-regressing `ManualClock`, offset/precision-preserving RFC3339 `Timestamp`, context-aware `sleep`/`wait_until` | `base.errors`, `base.context` |
| [`config`](docs/modules/config.md) | `import base.config` | Explicit-precedence `SourceSpec`/`Source` (`memory`, `file`, `env`, `args`), fail-closed `Schema` & field helpers, redacted immutable `Snapshot`, atomic `Watcher` | `base.errors`, `base.validate`, `base.context` |
| [`realtime`](docs/modules/realtime.md) | `import base.realtime` | Fail-closed `ExecutionProfile`, domain-checked `Deadline`, bounded `TimingReport`, `measure`/`measure_with_budget` + zero-closure `*_with_data` variants (0 `bench` dependency; `is_wcet_certified()` always `false`) | `base.errors`, `base.clock`, `base.context`, `base.resources` |

## Documentation

- [Architecture & Acyclic DAG](docs/architecture.md) · [ADRs & Language Constraints](docs/adr/README.md)
- [Ownership, Lifetime (`-gc none`), Error Atomicity, Time & Budgets](docs/ownership-lifetime.md)
- [Mathematical Laws & Compliance Suites](docs/laws.md) · [API Design Standard](docs/api-design.md)
- [Behaviour Contracts (DRIFT)](docs/contract.md) · [Verification Strategy](docs/testing.md) · [Governance](docs/governance.md) · [Evidence](docs/evidence.md)

## Verification & Development

Verified baseline: **V 0.5.3** (`.v-version`, `tools/v-commit`), **`vlint` 0.3.0** (`vlint.toml` policy v2), and **DRIFT 0.14.1** (`tools/drift/revision`, 8 contracts / 75 cases).

```sh
export V_C_ERROR_BUG_REPORT_DISABLED=1
make check             # full gate: imports, ext-probe, fmt, vet, test, lsan, tsan, lint, drift, provenance
```

<details>
<summary>Individual verification targets</summary>

```sh
make check-imports     # enforce acyclic internal DAG and strict vlib-only allow-list
make check-docs        # verify version parity, Markdown links, DRIFT counts, and Quick Start V snippet
make ext-probe         # verify external VMODULES consumer imports (GC default and -gc none)
make fmt               # verify V formatting
make vet               # reject any v vet diagnostic
make test              # run all 16 unit/law suites + examples (GC default)
make lsan              # run all test suites + examples under -gc none + ASan/LSan/UBSan (0 leaks)
make tsan              # run concurrent suites under -gc none + ThreadSanitizer (0 races)
make lint              # run vlint policy check (gc_none = true, v_version = 0.5.3)
make drift-check       # validate .drift/ config, profile, and 8 approved contracts
make drift-gate        # execute tools/drift/tests/ bridge suite + contract mutants and run drift gate
make bridge-provenance # verify SHA-256 digests of vendored tools/drift/bridges/drift_v
```

</details>

GitHub Actions CI uses the organization-wide reusable workflow in [`radoxv/.github`](https://github.com/radoxv/.github) (`v-library-ci.yml`): docs-only PRs run `check_docs.py` + `CHANGELOG.md` checks in seconds without spinning up native/sanitizer jobs, while code PRs run Linux/Windows tests, `ext-probe`, `lsan`, `tsan`, the latest `vlint` release compatible with policy v2, and `bridge-provenance` under a single `ci-gate`.

## Community & Support

- [Contributing](https://github.com/radoxv/.github/blob/main/CONTRIBUTING.md) · [Code of Conduct](https://github.com/radoxv/.github/blob/main/CODE_OF_CONDUCT.md)
- [Support](https://github.com/radoxv/.github/blob/main/SUPPORT.md) · [Security Reporting](.github/SECURITY.md) · [Changelog](CHANGELOG.md)
- Sponsor development on GitHub Sponsors: [rad-ox](https://github.com/sponsors/rad-ox)

## License

MIT License ([`LICENSE`](LICENSE)).

