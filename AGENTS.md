# Workflow architecture

- Public API: expose reusable workflows through `on.workflow_call` in
  `.github/workflows/<name>.yml`. Preserve existing workflow filenames,
  inputs, secrets and outputs unless a migration is agreed.
- Consumers own triggers, concurrency, permissions and repository-specific
  inputs. In consumer repositories and README examples, use job-level
  `uses: wura-io/actions/.github/workflows/<name>.yml@main` only.
  Never call an internal composite directly from a consumer.
- Workflows own runners, checkout, job dependencies, matrices and conditions.
  Compose focused steps with `uses: wura-io/actions/<group>/<task>@main`.
  Relative action paths resolve against the checked-out consumer repository.
- Keep each composite in `<topic-language-or-tool>/<task>/action.yml`
  with `runs.using: composite`. Reuse existing groups before adding one.
  Keep caller-specific script names and paths configurable. Pin third-party
  actions to full commit SHAs with version comments.
- When moving an action, update every workflow, nested action, fixture and
  test that uses its path. Verify all internal references resolve, run
  `actionlint .github/workflows/*.yml` and run each `tests/*.sh` with Bash.
  Merge shared changes before enabling consumers that reference `@main`.
