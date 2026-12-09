# Release checklist

1. Pin V version (`.v-version`, `tools/v-commit`) and DRIFT revision (`tools/drift/revision`). Run native CI, examples, and Linux ASan/LSan/UBSan (`make lsan`).
2. Verify all 8 DRIFT contracts are current and green (`make drift-check`, `make drift-gate`) and bridge checksums pass (`make bridge-provenance`).
3. Review API compatibility, `v.mod` version parity, and `CHANGELOG.md`. Never claim hard real-time, functional safety, or WCET certification from test results.
4. Tag the release and publish verified release artifacts.
