# Open-source publication playbook

## 1. Clear the source and Git history

1. Confirm you have the right to publish the code, tests, fixtures, and history.
   Obtain any required employer/IP clearance and account for third-party code,
   notices, and licenses before choosing visibility.
2. Set a repository-local Git identity with your personal GitHub-provided commit
   privacy address (often `OWNER@users.noreply.github.com`; use the exact form
   shown in GitHub Settings → Emails). Audit both author and committer fields
   across all refs: `git log --all --format='%h %aN <%aE> / %cN <%cE>'`. Ensure
   tags and any co-author trailers are also cleared. Fix private metadata before
   the first push; if a secret was ever committed, rotate it even if removed.
3. Audit the intended tree and history for secrets, corporate domains and names,
   internal hosts, user/home paths, and private fixtures. Use `git grep -nI -E`
   with those actual patterns and review history with `git log --all -G`. Check
   untracked/staged files and release payloads too. Remove duplicate scripts,
   generated local evidence and dead lockfile keys; do not broaden ignore rules
   to hide a leak. Independently verify V source/revision, compiler checksums,
   and version parity between `v.mod`, any binary's `--version`, and the tag.
4. Review the [license](../LICENSE), [conduct](../CODE_OF_CONDUCT.md),
   [contributing](../CONTRIBUTING.md), [support](../SUPPORT.md),
   [security](../SECURITY.md), and [governance](governance.md). Confirm issue form
   links point to the true owner/repo and replace the commit-only `noreply`
   address in community policies with a monitored private contact. Authorize
   `.github/FUNDING.yml` separately; leave it commented if there is no sponsor.

## 2. Configure and verify GitHub controls

Run the tool with an explicit target and inspect the plan first:

```sh
scripts/harden-github-repo.sh --repo OWNER/REPO --discussions \
  --ci-check 'EXACT CHECK NAME' --dry-run
```

After confirming the target/account and the settings, omit `--dry-run` to apply
them. Dry run needs Git and Python, not GitHub credentials. Live application also
needs authenticated `gh` with repository administration permissions and a plan
that supports the requested controls. The script does not silently rewrite
rulesets of the same name; review deviations manually. REST mutations are
non-transactional: investigate and verify state if a later request fails.

- Enable Private Vulnerability Reporting and test the private reporting link.
  Enable Dependabot vulnerability alerts and automated security fixes.
  `.github/dependabot.yml` handles weekly pinned GitHub Actions updates.
  For manual verification use `gh api "repos/$repo/private-vulnerability-reporting"`,
  `gh api "repos/$repo/vulnerability-alerts"` (204 when enabled), and
  `gh api "repos/$repo/automated-security-fixes"`, after assigning `repo=OWNER/REPO`.
- Enable Secret Scanning and Push Protection in Settings → Code security, where
  available. In Settings → Actions → General, set default workflow permissions
  to read-only (`default_workflow_permissions: read`; verify with
  `gh api "repos/$repo/actions/permissions/workflow"`). Keep untrusted PR jobs
  read-only with no persisted checkout credentials or signing/approval keys.
  These account/plan-dependent controls are outside the script.
- `protect-main` blocks branch deletions and non-fast-forward pushes without
  bypass. `--branch` changes the target ref, not the ruleset name.
  `require-ci-on-main` requires a pull request and the exact check context.
  Run CI before enabling it: check names in a matrix can include the OS. Require
  every platform's check in Settings if needed, or use an aggregate required job
  that fails whenever a required matrix job fails. Omit `--ci-check` until the
  chosen check exists. Consider `--admin-bypass` only for an intentional solo
  maintainer policy, and only on the PR/CI ruleset.
  `protect-release-tags` blocks deletion, non-fast-forward changes and updates
  of `refs/tags/v*`, without bypass. Verify the three settings and exact refs in
  Settings → Rules → Rulesets or with `gh api "repos/$repo/rulesets"`.
- Turn on automatic deletion of merged branches and Discussions if supported;
  turn off unused Wiki and Projects unless explicitly needed. Review repository
  topics and social preview manually and avoid private data or branding in them.

## 3. Keep personal and work GitHub accounts separate

Check `gh auth status` and `git remote -v`. Prefer separate credentials and
repository-local Git identity. If switching the active `gh` account on a
shared host, save it and restore it even after failure. Coordinate with anyone
else using the same CLI credential store; switching is not isolated by a shell.

```bash
(
  set -e
  unset GH_TOKEN GITHUB_TOKEN
  export GH_HOST=github.com
  personal=YOUR_PERSONAL_LOGIN
  repo=OWNER/REPO
  previous=$(gh api user --jq .login)
  trap 'gh auth switch --hostname github.com --user "$previous"' EXIT
  gh auth switch --hostname github.com --user "$personal"
  [[ $(gh api user --jq .login) == "$personal" ]]
  gh repo view "$repo"
  # For an intended HTTPS push, bind Git to this gh session for this command:
  # git -c credential.helper= -c 'credential.helper=!gh auth git-credential' \
  #   push "https://github.com/$repo.git" HEAD
)
```

## 4. Publish and verify the release

1. Verify the first native CI run and all expected matrix jobs are green on the
   intended commit. Run the independent, owner-approved DRIFT release gate where
   adopted; native CI is not a substitute. See the [release checklist](release.md).
2. On GNU/Linux run `make package` (source/example bundle) or
   `make package BIN=path/to/binary` (Linux x64 binary bundle by default).
   Set `PACKAGE_SUFFIX` to an explicit platform label when packaging for another
   target and use a separate output directory per invocation/archive. Use the
   same inputs and epoch for reproducibility. `make` defaults to the last commit
   timestamp inside Git, or the current time outside Git; set `EPOCH` explicitly
   for repeatable builds outside Git.
3. In the output directory run `sha256sum --strict -c SHA256SUMS`; after
   extracting to a clean directory, enter the release root and run the same
   command to verify the inner manifest. These digests detect corruption, not
   signer identity. Have an authorized maintainer sign the version tag and
   verify it (`git tag -v VERSION_TAG`). Publish the archive and signed checksum
   manifest via a trusted release job, then inspect `gh release view VERSION_TAG`
   and re-download and verify the signed manifest and assets.
4. Optional: use [vlint](https://github.com/rad-ox/vlint) as development tooling.
   Install its documented pre-commit hook to lint Git's staged bytes (not a dirty
   worktree), and run `vlint --format sarif . > lint.sarif` for SARIF 2.1.0.
   Preserve the linter's exit status and upload SARIF only in a dedicated job
   with the required permissions and a trusted event.
