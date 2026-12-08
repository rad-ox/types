## Change and scope
## Evidence (tests / DRIFT case IDs / benchmark)
## Behaviour changes proposed? (owner review required)
## Security / lifetime / compatibility / profile impact
- [ ] No weakened tests or self-approved contracts
- [ ] No fabricated or stale evidence
- [ ] Native CI and applicable gate results linked

### API review
- [ ] Native V/vlib first; public verbs follow `docs/api-design.md`.
- [ ] Absence, error, lifecycle, mutation, cost and concurrency are documented where applicable.
- [ ] New interfaces are justified by real consumers; no conceptual edge becomes an import without review.
- [ ] Actual negative cases, independent oracle and failing seeds preserved; DRIFT approval remains owner-controlled.

### Build and publication hygiene
- [ ] `v fmt -verify` and `v vet` produce no diagnostics (`python tools/test.py --format --vet`).
- [ ] No external runtime dependencies added; `v.mod` and the binary version (if any) agree.
- [ ] For manual-memory changes, validated the `-gc none` build and applicable ASan/LSan/UBSan checks.
- [ ] I have the right to submit this work and license the contribution under MIT.
