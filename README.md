# actions

Composite Actions and Reusable Workflows for common GitHub flows across the `wura-io` organization.

## Available Actions

### Code Review (`code-review`)

AI-powered PR code review powered by [OpenCodeReview](https://open-codereview.ai) (`alibaba/open-code-review`) and preconfigured for OpenAI (`gpt-6.1-terra` over the Responses API, `PT-BR`, `medium` OCR effort, incremental & checkpointed reviews). Terra's default model reasoning effort is also `medium`.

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
    types: [opened, synchronize, reopened, ready_for_review]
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
    permissions:
      contents: write
      pull-requests: write
    uses: wura-io/actions/.github/workflows/code-review.yml@main
    secrets: inherit
```

To opt into draft PR reviews or trial a different model:

```yaml
jobs:
  code-review:
    uses: wura-io/actions/.github/workflows/code-review.yml@main
    with:
      review_drafts: true
      model: 'gpt-6.2-sol'
      review_concurrency: '2'
    secrets: inherit
```

#### Triggers & Commands

- **Automatic**: Runs on PR `opened`, `synchronize`, `reopened`, and `ready_for_review`. Draft and bot-authored PRs are skipped by default; set `review_drafts: true` to review drafts automatically. Add `ready_for_review` to each caller so a draft gets a review even without another push.
- **On-demand comment**:
  - `/open-code-review` (or `@open-code-review`) — runs a review (incremental/checkpointed), including on drafts when an authorized person explicitly requests one.
  - `/open-code-review full` (or `@open-code-review full`) — forces a full `merge-base..head` review.
- **Auto-resolving outdated threads**: Enabled by default. The calling job needs `contents: write` to resolve threads (not just `pull-requests: write`); grant it only to the review job, as above. Use `resolve_outdated: 'report'` to preview or `'false'` to disable. Only the bot's outdated threads without human replies or overlapping current findings are eligible; current threads still need review. OCR does not resolve on a zero-finding or failed run, and does not retroactively clean merged PRs. Do not call the full action a second time solely to clean threads: that would run another paid review.
- **Cost controls**: The default limits each review to two concurrent file groups (upstream defaults to eight), which may reduce provider rate-limit bursts but can increase runtime. The 3M-token budget is a soft per-run limit, not a daily dollar cap; keep a separate API key/project spend guardrail. See [the comparison protocol](docs/code-review-evaluation.md) before changing model or effort defaults.
- **Public repos / fork PRs**: Use `pull_request` for private org repos. If a public repo needs reviews on fork PRs, use `pull_request_target` and allow it in **Settings → Actions → Policies**.

#### Option B: Composite Action

Use the composite action directly as a step inside an existing job:

```yaml
permissions:
  contents: write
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
| `model` | `gpt-6.1-terra` | OpenAI API model ID |
| `llm_url` | `https://api.openai.com/v1` | OpenAI-compatible API base URL |
| `llm_protocol` | `openai-responses` | LLM protocol (`openai-responses`, `openai`, `anthropic`) |
| `language` | `PT-BR` | Review output language |
| `effort` | `medium` | Review effort preset (`low`, `medium`, `high`) |
| `review_drafts` | `false` | Automatically review draft PRs (reusable workflow only; manual commands remain available) |
| `llm_reasoning_effort` | `''` | Upstream OpenAI-compatible setting; for Responses use `llm_extra_body` instead |
| `llm_extra_body` | `'{}'` | Extra JSON request body; Responses reasoning uses `{"reasoning":{"effort":"low"}}` |
| `review_concurrency` | `'2'` | Concurrent OCR file groups (lower reduces bursts, increases latency) |
| `sticky_summary` | `'true'` | Update existing summary comment in place |
| `incremental` | `'true'` | Only post non-overlapping inline comments |
| `checkpoint_range` | `'true'` | Review only commits since the last recorded checkpoint |
| `full_review` | `'false'` | Force a full `merge-base..head` review even when `checkpoint_range` is enabled |
| `route_severity_below` | `'low'` | Route findings at/below this severity to the PR summary (`critical`, `high`, `medium`, `low`, or `''`) |
| `route_categories` | `''` | Comma-separated categories routed to the PR summary (e.g., `style,documentation`) |
| `resolve_outdated` | `'true'` | Resolve eligible outdated bot threads (`'false'`, `'report'`, `'true'`; `'true'` needs `contents: write`) |
| `max_tokens_budget` | `'3000000'` | Total token cap per run (`'0'` or `''` for unlimited) |
| `stream_progress` | `'true'` | Stream live `[ocr]` progress to workflow logs |
| `upload_artifacts` | `'true'` | Upload raw JSON result and stderr as artifacts |
| `rule` | `''` | Path to a custom rules JSON file (`.opencodereview/rule.json` in caller repos is loaded automatically) |
| `background` | `''` | Additional context for the reviewer |
| `ocr_version` | `'1.14.9'` | `@alibaba-group/open-code-review` npm version spec |

---

### Security Scan — SAST (`security-sast`)

Static security scanning separated into three independent checks (running in parallel in the reusable workflow):

| Tool | Scope | Notes |
|------|-------|-------|
| **Semgrep** | SAST (source code & taint analysis) | Runs standalone OSS `semgrep scan` with zero tokens (`p/default,p/security-audit`), diff-aware on PRs (`--baseline-commit`), and optionally switches to `semgrep ci` when `SEMGREP_APP_TOKEN` is set. |
| **Trivy** | SCA & IaC / Container (`vuln,misconfig`) | Scans dependency lockfiles, Dockerfiles, Terraform, Kubernetes manifests (or container images via `trivy_scan_type: 'image'`). |
| **TruffleHog** | Secret Scanning (git history & commits) | 800+ detectors with **live credential verification** (`--results=verified,unknown`). Chosen over Gitleaks because Gitleaks is in security-patch-only maintenance mode (May 2026), lacks live secret verification, and requires a license key for GitHub Organization repos in `gitleaks-action`. |

#### Option A: Reusable Workflow (Recommended)

Add `.github/workflows/security-sast.yml` to any `wura-io` repository. Runs **Semgrep**, **Trivy**, and **TruffleHog** as parallel jobs with separate PR status checks, then posts one consolidated sticky PR comment via `pr-comment`.

```yaml
name: Security SAST

on:
  pull_request:
  push:
    branches: [main]
  schedule:
    - cron: '15 6 * * 1'
  workflow_dispatch:

permissions:
  contents: read
  pull-requests: write

jobs:
  sast:
    uses: wura-io/actions/.github/workflows/security-sast.yml@main
```

To enable GitHub Code Scanning SARIF uploads (requires public repo or GitHub Code Security / GHAS enabled) or customize scanners:

```yaml
permissions:
  contents: read
  pull-requests: write
  security-events: write

jobs:
  sast:
    uses: wura-io/actions/.github/workflows/security-sast.yml@main
    with:
      upload_sarif: 'true'
      semgrep_config: 'p/default,p/security-audit,p/owasp-top-ten'
      trivy_severity: 'CRITICAL,HIGH'
      fail_on_findings: 'true'
    secrets: inherit # Optional: forwards SEMGREP_APP_TOKEN if configured
```

#### Option B: Composite Action

Use the composite action directly inside an existing job (remember `fetch-depth: 0` so TruffleHog and diff-aware Semgrep have full git history):

```yaml
permissions:
  contents: read
  pull-requests: write

jobs:
  sast:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
          persist-credentials: false

      - uses: wura-io/actions/security-sast@main
```

#### Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `enable_semgrep` | `'true'` | Run Semgrep SAST analysis |
| `enable_trivy` | `'true'` | Run Trivy SCA / IaC / container scan |
| `enable_trufflehog` | `'true'` | Run TruffleHog verified secret scan |
| `fail_on_findings` | `'true'` | Fail when findings exceed configured thresholds |
| `upload_sarif` | `'false'` | Upload Semgrep & Trivy SARIF reports to GitHub Code Scanning (needs `security-events: write` and GHAS on private repos) |
| `upload_artifacts` | `'true'` | Upload `semgrep-sarif` and `trivy-sarif` workflow artifacts |
| `comment_on_pr` | `'true'` | Post or update a sticky PR comment with SAST findings (needs `pull-requests: write`; auto-skipped on non-PR events unless `pr_number` is set) |
| `comment_header` | `'wura-security-sast'` | Sticky PR comment identifier used by `pr-comment` |
| `pr_number` | `''` | Optional explicit PR number override for posting PR comments outside `pull_request` events |
| `semgrep_config` | `'p/default,p/security-audit'` | Comma/space-separated Semgrep rulesets, `'auto'`, or local rule paths |
| `semgrep_severity` | `''` | Optional comma-separated severity filter (e.g. `'ERROR'`, `'WARNING,ERROR'`) |
| `semgrep_diff_aware` | `'true'` | On `pull_request`, only report newly introduced findings via `--baseline-commit` |
| `semgrep_target` | `'.'` | Path for Semgrep to scan |
| `semgrep_extra_args` | `''` | Additional CLI flags passed to Semgrep |
| `semgrep_version` | `'1.187.0'` | `semgrep/semgrep` Docker image tag |
| `semgrep_app_token` | `''` | Optional Semgrep AppSec Platform token (composite action only; reusable workflow uses `secrets.SEMGREP_APP_TOKEN`) |
| `trivy_scan_type` | `'fs'` | Trivy scan mode (`fs`, `config`, `image`, `repo`) |
| `trivy_scan_ref` | `'.'` | Path (for `fs`/`config`/`repo`) or image reference (for `image`) |
| `trivy_scanners` | `'vuln,misconfig'` | Comma-separated Trivy scanners (`vuln`, `misconfig`, `secret`, `license`) |
| `trivy_severity` | `'CRITICAL,HIGH'` | Comma-separated severities to report and enforce |
| `trivy_ignore_unfixed` | `'true'` | Ignore CVEs with no available fix |
| `trivy_vuln_type` | `'os,library'` | Vulnerability package types |
| `trivy_skip_dirs` | `''` | Comma-separated directories for Trivy to skip |
| `trivy_skip_files` | `''` | Comma-separated files for Trivy to skip |
| `trivy_config` | `''` | Optional path to `trivy.yaml` |
| `trivy_ignores` | `''` | Optional comma-separated `.trivyignore` file(s) or `.trivyignore.yaml` |
| `trivy_version` | `'v0.70.0'` | Trivy CLI version |
| `trufflehog_path` | `'./'` | Repository path for TruffleHog |
| `trufflehog_base` | `''` | Optional base ref override (auto-resolved by event when empty) |
| `trufflehog_head` | `''` | Optional head ref override (auto-resolved by event when empty) |
| `trufflehog_extra_args` | `'--results=verified,unknown'` | Extra TruffleHog CLI flags (pass `'--no-verification'` for offline scans) |
| `trufflehog_version` | `'3.100.1'` | `ghcr.io/trufflesecurity/trufflehog` Docker image tag |

---

### Security Scan — DAST (`security-dast`)

Dynamic Application Security Testing (DAST) against a live web application or API endpoint powered by **OWASP ZAP**. Publishes a structured Markdown summary to the GitHub Actions Job Summary, uploads HTML/Markdown/JSON reports as an artifact, and posts/updates a sticky PR comment via `pr-comment` when running on a PR (or when `pr_number` is supplied).

Supported `scan_type` modes:

- **`baseline`** *(default)* — Passive spider + passive security checks. Fast and safe for staging or production URLs.
- **`full`** — Spider + active attack scan. **Run only against staging/ephemeral environments** (submits forms and sends active attack payloads).
- **`api`** — Active API security scan from an OpenAPI, SOAP, or GraphQL definition (`api_format`). **Run only against staging/ephemeral environments.**

#### Option A: Reusable Workflow (Recommended)

Add `.github/workflows/security-dast.yml` to any `wura-io` repository (typically triggered post-deploy, on a schedule, or manually; include `pull-requests: write` when targeting PR preview environments or passing `pr_number`):

```yaml
name: Security DAST

on:
  schedule:
    - cron: '30 7 * * 1'
  workflow_dispatch:

permissions:
  contents: read
  pull-requests: write

jobs:
  dast-web:
    uses: wura-io/actions/.github/workflows/security-dast.yml@main
    with:
      target: 'https://staging.example.com'
      scan_type: 'baseline'
      rules_file_name: '.zap/rules.tsv'
```

For authenticated API scans (passing a secret token via `ZAP_AUTH_HEADER_VALUE`):

```yaml
jobs:
  dast-api:
    uses: wura-io/actions/.github/workflows/security-dast.yml@main
    with:
      target: 'https://staging.example.com/openapi.json'
      scan_type: 'api'
      api_format: 'openapi'
      auth_header: 'Authorization'
      auth_header_site: 'staging.example.com'
      fail_action: 'true'
    secrets:
      ZAP_AUTH_HEADER_VALUE: ${{ secrets.DAST_AUTH_HEADER_VALUE }}
```

#### Option B: Composite Action

```yaml
permissions:
  contents: read
  pull-requests: write

jobs:
  dast:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false

      - uses: wura-io/actions/security-dast@main
        with:
          target: 'https://staging.example.com'
          scan_type: 'baseline'
          auth_header_value: ${{ secrets.DAST_AUTH_HEADER_VALUE }}
```

#### Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `target` | *(required)* | Target URL (for `baseline`/`full`) or API definition URL / local file path (for `api`) |
| `scan_type` | `'baseline'` | ZAP scan mode (`baseline`, `full`, `api`) |
| `api_format` | `'openapi'` | API definition format when `scan_type` is `'api'` (`openapi`, `soap`, `graphql`) |
| `rules_file_name` | `''` | Optional relative path to a ZAP rules TSV file (e.g. `.zap/rules.tsv`) |
| `cmd_options` | `''` | Additional ZAP CLI flags (e.g. `'-a'`, `'-j'`, `'-m 5'`) |
| `docker_name` | `'ghcr.io/zaproxy/zaproxy:stable'` | OWASP ZAP Docker image |
| `fail_action` | `'false'` | Fail when ZAP identifies alerts |
| `allow_issue_writing` | `'false'` | Create or update a GitHub issue with findings (requires `issues: write`) |
| `issue_title` | `''` | Custom issue title when `allow_issue_writing` is `'true'` |
| `artifact_name` | `'zap-dast-report'` | Artifact name for uploaded HTML/MD/JSON reports |
| `comment_on_pr` | `'true'` | Post or update a sticky PR comment with ZAP findings (needs `pull-requests: write`; auto-skipped on non-PR events unless `pr_number` is set) |
| `comment_header` | `'wura-security-dast'` | Sticky PR comment identifier used by `pr-comment` |
| `pr_number` | `''` | Optional explicit PR number override (useful for post-deploy or `workflow_dispatch` runs) |
| `auth_header` | `''` | Optional auth header name (ZAP defaults to `Authorization`) |
| `auth_header_value` | `''` | Optional auth header value (composite action only; reusable workflow uses `secrets.ZAP_AUTH_HEADER_VALUE`) |
| `auth_header_site` | `''` | Optional hostname substring filter for sending the auth header |
| `timeout_minutes` | `45` | Job timeout in minutes (reusable workflow only) |

---

### PR Sticky Comment (`pr-comment`)

Reusable composite action wrapping [`marocchino/sticky-pull-request-comment`](https://github.com/marocchino/sticky-pull-request-comment) to create or update sticky Pull Request comments across any workflow. Automatically skips non-PR events (unless `pr_number` is explicitly passed) and truncates oversized bodies safely under GitHub's 65,536-character comment limit.

Used internally by `security-sast` and `security-dast`, and available directly for any other workflow (coverage reports, Terraform plans, deploy preview links, etc.):

```yaml
permissions:
  pull-requests: write

jobs:
  report:
    runs-on: ubuntu-latest
    steps:
      - uses: wura-io/actions/pr-comment@main
        with:
          header: 'deploy-preview'
          message: |
            ### Preview Deployed
            - URL: https://pr-${{ github.event.pull_request.number }}.preview.example.com
```

Or from a generated Markdown file:

```yaml
      - uses: wura-io/actions/pr-comment@main
        with:
          header: 'coverage-report'
          path: coverage/summary.md
```

#### Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `header` | `''` | Sticky comment identifier (updates matching comment in place) |
| `message` | `''` | Inline Markdown body (supports `{{{content}}}` placeholder when combined with `path`) |
| `path` | `''` | Path or glob to Markdown file(s) |
| `pr_number` | `''` | Explicit PR number override (auto-detected on `pull_request`, `pull_request_target`, and PR `issue_comment` events) |
| `append` | `'false'` | Append to an existing sticky comment instead of replacing |
| `recreate` | `'false'` | Delete previous comment and post a new one |
| `delete` | `'false'` | Delete the existing sticky comment |
| `hide` | `'false'` | Minimize/hide the existing sticky comment |
| `hide_and_recreate` | `'false'` | Minimize previous comment and post a new one |
| `hide_classify` | `'OUTDATED'` | Hide reason (`SPAM`, `ABUSE`, `OFF_TOPIC`, `OUTDATED`, `DUPLICATE`, `RESOLVED`) |
| `only_create` | `'false'` | Create only if no matching comment exists |
| `only_update` | `'false'` | Update only if a matching comment already exists |
| `ignore_empty` | `'true'` | Skip without error when the resolved body is empty |
| `skip_unchanged` | `'true'` | Skip API update when comment body is unchanged |
| `max_length` | `'60000'` | Max byte/character length before truncating single-file or inline comments (`'0'` disables) |
| `github_token` | `${{ github.token }}` | Token with `pull-requests: write` permission |
