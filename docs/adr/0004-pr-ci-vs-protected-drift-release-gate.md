# ADR 0004: Ordinary PR CI vs. Owner-Controlled DRIFT Release Gate

- **Status:** Accepted
- **Date:** 2026-12-09
- **Nature:** Security / governance architecture + tooling constraint

## Context

`make check` runs local verification including `check-docs` (`tools/check_docs.py`), `vlint` (`make lint`), `tsan` (`make tsan`), `drift check` (`make drift-check`), and `drift gate` with mutation testing (`make drift-gate`). `.github/workflows/ci.yml` delegates to the organization-wide reusable workflow in `radoxv/.github` (`v-library-ci.yml`): every PR runs fast change classification plus `tools/check_docs.py` and the `CHANGELOG.md` guard (`skip-changelog` opt-out), skips heavy native/sanitizer jobs on docs-only PRs, runs Linux/Windows tests, `ext-probe`, `lsan`, `tsan`, policy-compatible `vlint` (SHA-256 verified), and `bridge-provenance` on code PRs, and aggregates into a single required `ci-gate` check — intentionally keeping the owner-controlled DRIFT release gate separate.

This separation reflects two distinct constraints:

1. **Threat model (intentional separation):** As documented in `docs/governance.md` and `docs/evidence.md`, a workflow definition inside a PR branch is **not** a trusted release gate — PRs can modify code/tests, and running untrusted PR code with signing keys or unisolated acceptance hooks breaks assurance independence. The protected DRIFT release gate requires owner-controlled trust roots (`tools/drift/cli.sha256`, `tools/drift/allowed_signers`, signed approvals, protected workflow).
2. **Tool verification:** Public PR CI uses pinned V `0.5.3` and resolves the latest `vlint` release compatible with the repository's policy schema. Downloads are SHA-256 verified, whereas DRIFT release execution runs via `tools/drift/run-drift.sh` against owner-authenticated CLI digests.

## Decision

1. Run fast checks — compilation, tests, formatting, `v vet`, import DAG, external import probe, ASan/LSan/UBSan (`make lsan`), ThreadSanitizer (`make tsan`), policy-compatible `vlint`, and vendored bridge SHA-256 provenance — directly in PR CI (`.github/workflows/ci.yml`).
2. Keep the authoritative DRIFT release gate (`tools/drift/run-drift.sh release` / protected workflow) owner-controlled so ordinary PR CI is never misrepresented as independent release certification.

## Consequences

- **Positive:** PRs get immediate feedback on formatting, `v vet`, leak safety, data races, and `vlint` rules without creating false-green governance theater (PR workflows cannot self-certify or weaken owner gates).
- **Negative:** Contributors without local `drift` installed still rely on the owner-controlled DRIFT gate for contract mutation proof.
