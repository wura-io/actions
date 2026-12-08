# actions

Composite Actions and Reusable Workflows for common GitHub flows across the `wura-io` organization.

## Available Actions

### Code Review (`code-review`)

AI-powered PR code review powered by [OpenCodeReview](https://open-codereview.ai) (`alibaba/open-code-review`) and preconfigured for OpenAI (`gpt-6.2-sol` over the Responses API, `PT-BR`, `medium` effort, incremental & checkpointed reviews).

#### Prerequisites

- `OPENAI_API_KEY` configured in the repository's **Settings → Secrets and variables → Actions → Repository secrets** (or Org Secrets for public repos / paid plans):
  ```bash
  gh secret set OPENAI_API_KEY --repo wura-io/<repo>
  ```

#### Option A: Reusable Workflow (Recommended)

Add `.github/workflows/code-review.yml` to any `wura-io` repository. Using `secrets: inherit` automatically forwards `OPENAI_API_KEY`.

```yaml
name: Code Review

on:
  pull_request:
    types: [opened, synchronize, reopened]
  issue_comment:
    types: [created]

concurrency:
  group: >-
    ${{
      (
        github.event_name == 'pull_request'
        || (
          github.event_name == 'issue_comment'
          && github.event.issue.pull_request
          && (
            startsWith(github.event.comment.body, '/open-code-review')
            || startsWith(github.event.comment.body, '@open-code-review')
          )
        )
      )
      && format('ocr-{0}', github.event.pull_request.number || github.event.issue.number)
      || format('noop-{0}', github.run_id)
    }}
  cancel-in-progress: true

permissions:
  contents: read
  pull-requests: write

jobs:
  code-review:
    uses: wura-io/actions/.github/workflows/code-review.yml@main
    secrets: inherit
```

To override defaults (e.g., model, language, effort, token budget):

```yaml
jobs:
  code-review:
    uses: wura-io/actions/.github/workflows/code-review.yml@main
    with:
      model: 'gpt-6.2-sol'
      language: 'English'
      effort: 'high'
      max_tokens_budget: '5000000'
    secrets: inherit
```

#### Triggers & Commands

- **Automatic**: Runs on PR `opened`, `synchronize`, and `reopened` (including Draft PRs). Bot-authored PRs (e.g., Dependabot) are skipped automatically.
- **On-demand comment**:
  - `/open-code-review` (or `@open-code-review`) — runs a review (incremental/checkpointed).
  - `/open-code-review full` (or `@open-code-review full`) — forces a full `merge-base..head` review.
- **Auto-resolving outdated threads**: Pass `resolve_outdated: 'report'` first to preview in logs, or `'true'` to resolve (note: `'true'` requires `contents: write` in the caller workflow's `permissions:`).
- **Public repos / fork PRs**: Use `pull_request` for private org repos. If a public repo needs reviews on fork PRs, use `pull_request_target` and allow it in **Settings → Actions → Policies**.

#### Option B: Composite Action

Use the composite action directly as a step inside an existing job:

```yaml
permissions:
  contents: read
  pull-requests: write

jobs:
  review:
    runs-on: ubuntu-latest
    steps:
      - uses: wura-io/actions/code-review@main
        with:
          openai_api_key: ${{ secrets.OPENAI_API_KEY }}
```

#### Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `openai_api_key` | *(required)* | OpenAI API key (composite action only; reusable workflow uses `secrets.OPENAI_API_KEY`) |
| `model` | `gpt-6.2-sol` | OpenAI API model ID |
| `llm_url` | `https://api.openai.com/v1` | OpenAI-compatible API base URL |
| `llm_protocol` | `openai-responses` | LLM protocol (`openai-responses`, `openai`, `anthropic`) |
| `language` | `PT-BR` | Review output language |
| `effort` | `medium` | Review effort preset (`low`, `medium`, `high`) |
| `llm_reasoning_effort` | `''` | Reasoning depth (`minimal`, `low`, `medium`, `high`, `max`) |
| `sticky_summary` | `'true'` | Update existing summary comment in place |
| `incremental` | `'true'` | Only post non-overlapping inline comments |
| `checkpoint_range` | `'true'` | Review only commits since the last recorded checkpoint |
| `full_review` | `'false'` | Force a full `merge-base..head` review even when `checkpoint_range` is enabled |
| `route_severity_below` | `'low'` | Route findings at/below this severity to the PR summary (`critical`, `high`, `medium`, `low`, or `''`) |
| `route_categories` | `''` | Comma-separated categories routed to the PR summary (e.g., `style,documentation`) |
| `resolve_outdated` | `'false'` | Resolve outdated bot threads (`'false'`, `'report'`, `'true'`; `'true'` needs `contents: write`) |
| `max_tokens_budget` | `'3000000'` | Total token cap per run (`'0'` or `''` for unlimited) |
| `stream_progress` | `'true'` | Stream live `[ocr]` progress to workflow logs |
| `upload_artifacts` | `'true'` | Upload raw JSON result and stderr as artifacts |
| `rule` | `''` | Path to a custom rules JSON file (`.opencodereview/rule.json` in caller repos is loaded automatically) |
| `background` | `''` | Additional context for the reviewer |
| `ocr_version` | `'1.14.9'` | `@alibaba-group/open-code-review` npm version spec |
