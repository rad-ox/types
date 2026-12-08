# General library — `rad-ox/types`

## Evidence plan
Reference implementations for all 8 modules (`types`, `types.errors`, `types.validate`, `types.resources`, `types.context`, `types.clock`, `types.config`, `types.realtime`); fail-closed zero values, stable local + categorized error codes, error atomicity, mathematical laws, and deterministic `-gc none` ASan+LSan+UBSan lifecycle.

DRIFT: uses the owner-reviewable typed profile `.drift/profiles/types-api@1.toml` and 8 draft contracts in `.drift/contracts/types-*.toml` (unapproved until owner review and `drift approve`). See `docs/contract.md` and `docs/testing.md`.
