# Release checklist
1. Pin V source revision, compiler, dependencies and DRIFT revision. Run native CI, examples, sanitizers where supported; record platform coverage.
2. Owner approves behaviour and assurance changes. Require DRIFT verified evidence and protected-ref verification; fail closed on missing evidence. Independent acceptance for untrusted code; no keys on PR runners.
3. Capture benchmarks at equivalent quality, raw data, provenance, dependency and license inventory. Add profile-specific conformance evidence. Never claim hard real-time, functional safety or certification from test results.
4. Review API compatibility, migrations and rollback; publish signed artifacts only via trusted release workflow.

V5: require evidence for selected profile; teaching fixtures are not sufficient for release. Review all failures, record unsupported tools, and retain counterexamples. Run independent acceptance in a protected environment.

See the [publishing playbook](oss-publishing.md) for publication and account
checks. Use `scripts/package.sh` (`make package`) for reproducible archives
and verify both `SHA256SUMS` manifests. Use `scripts/harden-github-repo.sh`
to preview and verify branch and release-tag rulesets before publishing.
