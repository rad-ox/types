# Agent rules
- Read README, docs and `.drift/contracts/` before edits. Implement against approved behaviour.
- Never approve, sign, weaken, delete or silently rewrite contracts, profiles, policy, trust roots, workflows or acceptance tests. Propose changes separately to the owner; never run `drift approve` on their behalf.
- Add tests without weakening existing checks; do not generate observations from expected values, replay stale evidence or fabricate receipts. Report blocked, missing and unknown honestly.
- Keep unsafe and FFI confined; document lifetime, errors and complexity. Run unit tests, examples and the DRIFT gate when configured.
- No production dependency on DRIFT. No secrets in tests, logs or proof artifacts.

Do not treat example profile tests as domain coverage. Preserve failing seeds; do not weaken the oracle or synthesize evidence. Never create or update trusted CLI digests, signing keys or approval seals on behalf of owners.

Read docs/api-design.md before public API changes. Prefer concrete types, native Option/Result, small consumer-owned interfaces, stable local error codes, explicit lifecycle and costs. Do not invent shared types or runtime imports from conceptual registry edges. Run tools/check_imports.py and review the API checklist. Preserve seeds and negative cases; approval remains human-owned.
