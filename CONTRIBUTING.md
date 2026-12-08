# Contributing

## Local verification

**Native checks** need V and Python, not the DRIFT CLI.

```sh
export V_C_ERROR_BUG_REPORT_DISABLED=1
make fmt vet          # v fmt -verify and v vet
python3 tools/check_imports.py
python3 tools/test.py  # native tests and examples
```

`python3 tools/test.py --format --vet` runs the same native checks as CI,
except for the separate import audit. `v vet` must emit no diagnostics, even
when its exit status is zero.

**Full DRIFT contract gate:** follow [testing](docs/testing.md) and
[governance](docs/governance.md) to install and authenticate the pinned CLI,
prepare the contract, obtain owner approval, and run `bash ci/run-drift.sh pilot`
or `bash ci/run-drift.sh release` as appropriate. Do not approve on someone
else's behalf. Once the trusted CLI is installed, configure the local merge driver:

```sh
git config merge.drift.driver "drift merge %O %A %B"
```

## Engineering standards

- Keep changes small, prefer native V/vlib and preserve zero external runtime
  dependencies. Explain contract changes and add regressions before optimizing.
- Fail closed on invalid input or missing required evidence; preserve negative
  cases and independently review unsafe/FFI and concurrency changes.
- For manual-memory builds, document allocation ownership and lifetimes, and
  run `make lsan` (ASan/LSan/UBSan) on supported Linux toolchains.
- Update documentation and changelog when behavior changes. Keep `v.mod`, any
  binary's `--version`, and the release tag in parity.
- Before pushing, check Git authorship and use a personal GitHub `noreply`
  address where appropriate, not a corporate address. Never include credentials,
  private paths, or personal data in fixtures, logs, or commit history.

By submitting a contribution, you confirm that you have the right to submit it
and license it under the project's [MIT license](LICENSE).
