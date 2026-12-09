# Verification Strategy — `radoxv/base`

Verification separates fast native tests, `-gc none` sanitizer leak checks, static policy linting, import-DAG auditing, and owner-controlled DRIFT gates.

## Verification Gates

| Command | Scope | Pass criterion |
|---|---|---|
| `make check-imports` (`python3 tools/check_imports.py`) | `base.v` and production `.v` files across the eight submodules and `examples/` | 0 import cycles, 0 `drift_v` production imports, only internal DAG + `vlib` |
| `make check-docs` (`python3 tools/check_docs.py --check-snippets`) | `v.mod`, `base.v`, `.v-version`, `vlint.toml`, `.github/workflows/ci.yml`, `README.md`, `CHANGELOG.md`, `docs/`, `.github/` | Version/SHA-256/DRIFT count parity, 0 broken internal Markdown links, README Quick Start snippet compiles under `-W -gc none`; on PRs also enforces `CHANGELOG.md` update unless `skip-changelog` label is present |
| `make fmt` | `base.v`, all eight submodule directories, and `examples/` | 0 formatting diffs (`v fmt -verify`) |
| `make vet` | `base.v`, all eight submodule directories, and `examples/` | 0 diagnostics (empty stdout/stderr) |
| `make test` (`python3 tools/test.py`) | Native `*_test.v` files across all submodules + `examples/**/main.v` (GC default) | All unit, boundary, negative, model, and law tests pass; examples exit 0 |
| `make lsan` | Every `*_test.v` and `examples/*/main.v` compiled directly with `-nocache -gc none -cc gcc -cflags '-O0 -fsanitize=address,leak,undefined'` | **0 leaks** (`LSAN_OPTIONS=exitcode=23`), 0 ASan/UBSan findings |
| `make tsan` | Concurrent test suites (`resources`, `context`, `config`, `clock`) compiled with `-nocache -gc none -cc gcc -cflags '-O0 -fsanitize=thread'` | 0 ThreadSanitizer data-race findings (`TSAN_OPTIONS=halt_on_error=1`) |
| `make lint` | `vlint check-config` + `vlint --config vlint.toml .` (`gc_none = true`, `v_version = "0.5.3"`) | 0 errors (and target 0 warnings) |
| `make drift-check` | `.drift/` config, profile, and 8 module contracts | `drift check .drift` passes with 0 findings |

## Test Categories Required per Module

Every module ships both focused unit/boundary/negative tests (`<module>_test.v`) and mathematical law / model tests (`<module>_laws_test.v`):

1. **Boundary & negative inputs:** zero values (`Struct{}`), negative/zero capacities, `i64`/`u64` overflow boundaries, `NaN`/`Inf`, invalid UTF-8, malformed RFC3339 dates (e.g., Feb 29 non-leap year, offset `24:00`), unknown/duplicate config keys, closed handles.
2. **Error atomicity:** every mutating operation that fails must leave observable state identical to pre-call state.
3. **Independent oracles & state-aware model testing:** fixed-seed deterministic sequences with widened/reference models (never reusing the SUT's guard expression as oracle) covering empty, interior, boundary, and rejected states, plus explicit coverage counters.
4. **Mathematical laws (see `docs/laws.md`):** boundedness, conservation (`initial == used + remaining`), idempotence (`close`/`cancel`/`destroy`), monotonicity (`ManualClock`, `Context` deadlines, `Snapshot` version), round-trip (`Timestamp.parse`/`format_rfc3339`), order-preservation (`ErrorGroup`, `validate.Report`), and quantile ordering (`min <= p50 <= p95 <= p99 <= max`).
5. **Concurrency & aliasing:** multi-thread contention on `Quota` and `Budget`, aliased `Lease.close()` races, `Lease.close()` after `Budget.close()` and `Budget.destroy()`, and `CancellationRegistration.close()` synchronization.
6. **Memory lifecycle under `-gc none`:** every test cleans up all owned values and errors so `make lsan` proves 0 leaked bytes across both success and error paths.

## Claim Boundaries

- Native unit/property tests with fixed seeds are fast falsification, not exhaustive proof.
- Observed timing maxima/p99 in `base.realtime` tests are **not** WCET guarantees.
- Ordinary CI is not the protected DRIFT release gate; see `docs/governance.md` and `docs/evidence.md`.

