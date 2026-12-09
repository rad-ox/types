# Support

## Documentation

- [README.md](../README.md) — module overview, quick start, and layout.
- [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/testing.md](../docs/testing.md) — local verification and standards.
- [docs/architecture.md](../docs/architecture.md) and [docs/modules/](../docs/modules/types.md) — design and module specs.
- [SECURITY.md](SECURITY.md) and [CHANGELOG.md](../CHANGELOG.md) — security reporting and release history.

## Local Diagnostics

```sh
v version
python3 tools/check_imports.py
python3 tools/test.py --list
python3 tools/test.py --format --vet
```

## Getting Help

- **Bugs and API feedback:** Search the [issue tracker](https://github.com/radoxv/base/issues)
  before opening an issue. Include the version, OS/architecture, `v version`,
  and a minimal reproduction.
- **Security:** Do not open a public issue. Follow [SECURITY.md](SECURITY.md).
- **Sponsoring:** Support development through [GitHub Sponsors](https://github.com/sponsors/rad-ox).
