# actions

Composite Actions and Reusable Workflows for common GitHub flows across the `wura-io` organization.

## Available Actions

### Code Review (`code-review`)

AI-powered PR code review powered by [OpenCodeReview](https://open-codereview.ai) (`alibaba/open-code-review`) and preconfigured for OpenAI using the `OPENAI_API_KEY` organization secret.

#### Prerequisites

- `OPENAI_API_KEY` configured in **wura-io Organization Settings → Secrets and variables → Actions** and granted access to the target repository.

#### Option A: Reusable Workflow (Recommended)

Add `.github/workflows/code-review.yml` to any `wura-io` repository. Using `secrets: inherit` automatically forwards the `OPENAI_API_KEY` org secret.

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

To override defaults (e.g., model, language, effort):

```yaml
jobs:
  code-review:
    uses: wura-io/actions/.github/workflows/code-review.yml@main
    with:
      model: 'gpt-6.2-sol'
      language: 'English'
      effort: 'medium'
    secrets: inherit
```

> **Note on public repos / fork PRs:** Use `pull_request` for private org repos. If a public repo needs reviews on fork PRs, use `pull_request_target` and allow it in **Settings → Actions → Policies**.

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
| `language` | `English` | Review output language |
| `effort` | `''` | Review effort preset (`low`, `medium`, `high`) |
| `llm_reasoning_effort` | `''` | Reasoning depth (`minimal`, `low`, `medium`, `high`, `max`) |
| `sticky_summary` | `'true'` | Update existing summary comment in place |
| `incremental` | `'false'` | Only post non-overlapping inline comments |
| `upload_artifacts` | `'true'` | Upload raw JSON result and stderr as artifacts |
| `rule` | `''` | Path to a custom rules JSON file |
| `background` | `''` | Additional context for the reviewer |
| `ocr_version` | `'1.14.9'` | `@alibaba-group/open-code-review` npm version spec |
