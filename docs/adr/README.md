# Architecture Decision Records (ADRs)

This directory records the architectural decisions and language/platform constraints behind `radoxv/base`.

Separating **external constraints** (imposed by V 0.5.3, `-gc none`, or the threat model) from **deliberate design choices** prevents mistaking defensive workarounds for stylistic preferences and makes trade-offs explicit before APIs stabilize past `0.1.0`.

## Summary Matrix

| ADR | Topic | Nature | Status |
|---|---|---|---|
| [0001](0001-pinned-v-baseline-and-dual-memory-mode.md) | Pinned V 0.5.3 baseline & dual GC / `-gc none` mode | Language constraint + design | Accepted |
| [0002](0002-runtime-ownership-contracts-without-static-borrow-checker.md) | Runtime ownership (`destroy()`, ref-count, generation) vs static borrow checking | Language constraint + design | Accepted |
| [0003](0003-native-first-exceptions-for-context-clock-config.md) | Native-first exceptions for `base.context`, `base.clock.parse`, `base.config` | Measured `vlib` gap | Accepted |
| [0004](0004-pr-ci-vs-protected-drift-release-gate.md) | Separation between ordinary PR CI and owner-controlled DRIFT release gate | Security / governance design | Accepted |
| [0005](0005-mechanism-over-policy-and-fail-closed-zero-values.md) | Mechanism-over-policy & fail-closed zero values (ergonomics trade-off) | Design choice | Accepted |
| [0006](0006-module-rename-to-base-and-vlib-collision-guard.md) | Rename the foundation cohort to `base` and guard against `vlib` collisions | Packaging design | Accepted |
