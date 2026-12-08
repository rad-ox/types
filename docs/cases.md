# Candidate acceptance cases — `rad-ox/types`

All 8 modules define concrete normal, boundary, invalid, and error-atomicity draft cases in `.drift/contracts/types-*.toml` using `.drift/profiles/types-api@1.toml`:
- `types-core.toml` · `types-errors.toml` · `types-validate.toml` · `types-resources.toml`
- `types-context.toml` · `types-clock.toml` · `types-config.toml` · `types-realtime.toml`

Every case requires owner review and approval (`drift approve`), real SUT execution via the pinned DRIFT V bridge, and independent oracles in native law tests (`docs/laws.md`). Do not fabricate receipts.
