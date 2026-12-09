## Summary & linked issue

<!-- Explain what changed and why. Link related issues (e.g. Fixes #123) and call out any intentional behaviour changes. -->

## Affected surface

- [ ] `base` (root module, `base.v`)
- [ ] `base.types`
- [ ] `base.errors`
- [ ] `base.validate`
- [ ] `base.resources`
- [ ] `base.context`
- [ ] `base.clock`
- [ ] `base.config`
- [ ] `base.realtime`
- [ ] Build, Tools & CI (`Makefile`, `tools/`, `.github/`)
- [ ] DRIFT Contracts (`.drift/`, `tools/drift/tests/`)
- [ ] Documentation (`*.md`, `docs/`)

## Engineering & Compatibility Checklist

- [ ] Zero external runtime dependencies and acyclic DAG preserved (`make check-imports`).
- [ ] Fail-closed defaults and error atomicity preserved.
- [ ] Manual-memory safety under `-gc none` verified (`make lsan` passes with 0 leaks on Linux).
- [ ] `v fmt -verify` and `v vet` produce no diagnostics.
- [ ] Docs and DRIFT contracts updated where behaviour changed (no weakened tests or unapproved contract edits).
- [ ] *(Recommended on green PRs)* Test-adequacy review considered with [Countergreen](https://github.com/rad-ox/countergreen) before merge.

## Local validation

```bash
make check-imports
make check-docs
make ext-probe
make fmt
make vet
make test
make lsan
make tsan
make bridge-provenance
# When DRIFT and vlint are available:
make check
```

## License

- [ ] I confirm that this contribution is submitted under the MIT License as set out in [LICENSE](../LICENSE) and [CONTRIBUTING.md](https://github.com/radoxv/.github/blob/main/CONTRIBUTING.md).
