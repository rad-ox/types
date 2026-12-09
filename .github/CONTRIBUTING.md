# Contributing to base

Bug fixes, API improvements, tests, and documentation are welcome. For bug
reports or proposals, use the [issue tracker](https://github.com/radoxv/base/issues).
Keep pull requests focused and include what changed, why, and which checks you
ran. Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).

## Local Validation

### Standard (no DRIFT CLI required)

```sh
export V_C_ERROR_BUG_REPORT_DISABLED=1
make check-imports
make ext-probe
make fmt
make vet
make test
make lsan
make bridge-provenance
```

`python3 tools/test.py --format --vet` runs formatting, vet, unit/law tests,
and examples. `v vet` must emit no diagnostics, even when its exit status is
zero.

### Full contract-gated suite (requires DRIFT and vlint)

```sh
make check
```

To opt in to the merge driver selected for DRIFT TOML files in
[`.gitattributes`](../.gitattributes), configure it in your clone:

```sh
git config merge.drift.driver "drift merge %O %A %B"
```

## Engineering Standards

- Keep zero external runtime dependencies (`v.mod`) and preserve the acyclic
  internal DAG enforced by `tools/check_imports.py`.
- Keep policy explicit and fail closed. Do not embed hidden defaults for bounds,
  redaction text, config precedence, or profiles.
- Preserve `-gc none` ownership and lifetime discipline. Release owned
  allocations on error paths as well as success paths, and verify `make lsan`
  reports 0 leaks on Linux.
- Update documentation, changelog, and relevant DRIFT contracts when public
  behaviour changes.

## License of Contributions

By submitting a patch or pull request, you agree to license your contribution
under the [MIT License](../LICENSE).
