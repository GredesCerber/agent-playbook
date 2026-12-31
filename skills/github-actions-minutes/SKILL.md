---
name: github-actions-minutes
description: Keep GitHub Actions cheap in private repositories. Use before creating or editing .github/workflows or rerunning a run, when Actions minutes run out, or when CI runs too often.
---

# GitHub Actions in a private repository

Private repositories spend a monthly allowance (GitHub Free: 12 USD, about 2,000 Linux minutes; a Windows minute costs 1.67 times a Linux one, macOS about 10 times, by docs.github.com/en/billing/reference/actions-runner-pricing in December 2026). Public repositories are free. Spending limits and paid plans are the user's to set.

- Skip runs that cannot affect build or tests: `paths-ignore` for `**/*.md`, `docs/**` (not when docs are built from it), agent files and editor settings. Never ignore manifests, lockfiles, configs, migrations, assets the app uses or `.github/workflows/**`.
- If a required check guards merges, use neither `paths-ignore` nor `[skip ci]`: the check stays pending and blocks the PR. Filter inside the workflow with a job that finishes green at once. Without such a check, a docs-only commit may carry `[skip ci]`.
- Set `concurrency` with `cancel-in-progress`, `timeout-minutes`, and caching of dependencies and browsers.
- Fast checks on push; heavy suites (Playwright, e2e) on PRs ready for review or on demand, not on drafts, not again on the merge push or on the same commit pushed to a second branch. Rerun one failed job, not the whole workflow.
