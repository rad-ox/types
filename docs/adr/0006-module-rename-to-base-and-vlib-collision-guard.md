# ADR 0006: Rename the Foundation Module to `base` and Avoid `vlib` Collisions

**Status:** Accepted

## Context

`rad-ox/types` named the whole foundation cohort after one of its eight modules.
Splitting the cohort into eight micro-repositories would add version coordination
and external dependencies between modules that currently share one acyclic import DAG.
Using unqualified top-level names also risks collisions with V 0.5.3's
`vlib/net`, `vlib/io`, `vlib/crypto`, `vlib/context`, and `vlib/config`.

## Decision

Rename the repository to `radoxv/base`. Put `module base` in `base.v` and keep
all eight zero-external-runtime-dependency submodules as siblings:
`base.types`, `base.errors`, `base.validate`, `base.resources`, `base.context`,
`base.clock`, `base.config`, and `base.realtime`. Domain value types now live
in `types/types.v`. Install the repository as `base/` directly under a
`VMODULES` entry; consumers use flat `import base.<submodule>` paths without
an owner prefix or separate checkouts.

## Consequences

- The root namespace and eight qualified import paths do not collide with
  V 0.5.3 `vlib`; `make ext-probe` checks external import resolution in both
  supported memory modes.
- Consumers must update their import paths. When vlib `context` and
  `base.context` appear in the same file, use `import base.context as bctx`
  to avoid a local identifier collision.
