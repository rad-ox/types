# Support

- [README](README.md) for setup, the example, and the project layout.
- [Contributing](CONTRIBUTING.md) and [testing](docs/testing.md) for verification.
- [API design](docs/api-design.md) and [architecture](docs/architecture.md) for implementation context.
- [Publication](docs/oss-publishing.md) and [release checklist](docs/release.md) for maintainers.

For local diagnostics, run:

```sh
v version
python3 tools/check_imports.py
python3 tools/test.py --list
python3 tools/test.py --format --vet
```

Search the [issue tracker](https://github.com/rad-ox/types/issues) before
opening an issue. Include the project version, OS/architecture, V version and
revision, and the smallest reproduction with sanitized logs. Do not report
vulnerabilities publicly; follow [SECURITY.md](SECURITY.md).

Optional: [Sponsor project maintenance](https://github.com/sponsors/rad-ox).
