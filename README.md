# actions

Consumer repositories call reusable workflows at the job level. Grouped
composite actions are internal implementation details, not consumer entry points.

## Available Workflows

### Runners and tool versions

All reusable workflows accept `runner` as JSON: omit it for `"ubuntu-latest"`,
or pass an array of labels such as `'["self-hosted","macOS","ARM64"]'`.
Callers can use a repository variable (for example,
`runner: ${{ vars.CI_RUNNER || '"ubuntu-latest"' }}`) to switch hosts without
editing the workflow. Configure jobs independently; authorize self-hosted
runners for the calling repository.

The workflows install mise with a pinned `jdx/mise-action`. For Bun CI and
release, declare tools in the caller's `mise.toml` and commit a `mise.lock`
for the required platforms (`linux-x64`, `linux-arm64`, `macos-arm64`).
`bun/setup` installs the caller's configuration and checks that Bun matches
`packageManager`. Security and review jobs do not execute untrusted PR tool
configurations with review credentials. Tool install caching is disabled so
shared caches cannot substitute unverified installed binaries.

mise installs CLI tools, not the Docker daemon or the GitHub Actions agent.
For Testcontainers, image tests, ZAP and Semgrep, keep a reachable Docker
daemon and images compatible with the runner's architecture (including macOS).
Check network, volumes and Docker BuildKit support on the Mac mini before assigning Docker-heavy
jobs to it; self-hosted execution still depends on that provisioning.
The image suite provisions Buildx with Docker's action and selects the daemon
builder so the resulting image is available to Testcontainers.
On macOS, the Bun Docker suites map Ryuk's Docker socket to
`/var/run/docker.sock` inside the daemon (required by Colima). The SAST
workflow scans first-party code and excludes vendored agent-skill examples
under `.agents/skills/` and `.claude/skills/`; it does not waive findings
in application code.

### Bun CI (`bun-ci`)

Pin `packageManager` to `bun@x.y.z` and declare the same Bun version in
`mise.toml`. Each job checks out the caller, installs tools via mise, installs
dependencies with `--frozen-lockfile`
and uploads the script log even on failure. Keep credentials out of test output.
For private dependencies, see [GitHub Packages](#github-packages).

```yaml
on: pull_request
permissions:
  contents: read
jobs:
  ci:
    uses: wura-io/actions/.github/workflows/bun-ci.yml@main
    with:
      docker_suites: '["models", "e2e", "image"]'
      require_vitest_results: true
```

The workflow runs `quality_script` (default `quality`) first, plus `knip`
when `knip.json` exists. Omit `docker_suites` for quality only, or supply
distinct suffixes to run `test:<suffix>` in parallel after quality passes.
On macOS, both quality and Docker suite jobs expose the Docker VM socket to
Testcontainers' resource reaper. This also supports quality scripts that run
integration tests with disposable containers; the caller still configures
`DOCKER_HOST` for its runner.
`image` also runs Hadolint and validates Compose, and runs Dive efficiency
analysis when `docker_image` is set.

For Vitest, configure `reporters: ["default", "json"]` and
`outputFile: process.env.WURA_TEST_REPORT` when that variable is set.
`require_vitest_results` defaults to `false` for scripts without tests.
Pass `runner` to select a different host for both quality and Docker suites.

### Docker Security (`docker-security`)

CI builds the final Dockerfile into the runner's local daemon and scans it
with Trivy before any registry push. The scan retains a CycloneDX SBOM and
Trivy SARIF as CI artifacts, then fails on fixable HIGH/CRITICAL findings by
default. On PRs, it posts or updates a separate sticky comment with the
matching CVEs and packages even when the scan fails. The caller needs
`contents: read` and, for comments, `pull-requests: write`, but not
`packages: write`. Set `comment_on_pr: 'false'` to disable the comment.

```yaml
jobs:
  docker_security:
    permissions:
      contents: read
      pull-requests: write
    uses: wura-io/actions/.github/workflows/docker-security.yml@main
    with:
      runner: '["self-hosted","macOS","ARM64"]'
```

### Docker Release (`release-docker`)

Compute the next semantic version from conventional commits with
`semantic-release`, update `CHANGELOG.md`, create the git tag and GitHub
Release, build and push to GHCR (`ghcr.io`), and attach the immutable digest
to the release. Run Docker Security in PR CI before merge; the release remains
triggered by `push` to `main` and does not rerun the scan.
The release action installs Node 26.15.0, jq and gh through mise instead of
using binaries supplied by the runner.
The image defaults to the runner's native architecture (`linux/arm64` on an
ARM64 Mac, `linux/amd64` on x64). Set `platforms` explicitly only when the
builder supports the requested target. The release builder uses the daemon's
BuildKit, as in the image CI suite; exporting the GitHub Actions cache requires
the daemon's containerd image store.

If a release created a tag but failed before uploading its image digest, rerun
**all jobs** of the failed run (not only failed jobs). The rerun resumes only a
published release whose tag points to the generated changelog commit immediately
after the original `GITHUB_SHA`. It skips recovery when the digest asset exists.
If the version tag is already in GHCR, the rerun reuses its immutable digest
instead of pushing it again; a missing tag is built normally. If the registry
cannot be queried, the job fails rather than blindly overwriting the tag.
The Docker Security workflow uses the optional default `.trivyignore.yaml` only
when present; explicitly configured missing ignore files fail the scan.

```yaml
on:
  push:
    branches: [main]

permissions:
  contents: write
  packages: write

jobs:
  release:
    uses: wura-io/actions/.github/workflows/release-docker.yml@main
```

### GitHub Packages

`github_packages` defaults to `false` in Bun CI, Docker Security and Docker
Release. Public projects need no changes. Merge the shared changes into `main`
before enabling this input: reusable workflows also load internal actions at
`@main`. No PAT, `secrets: inherit` or caller-defined `NODE_AUTH_TOKEN` is needed.

1. For **each** private npm package, open **Package settings → Manage Actions
   access → Add repository**. Grant **Read** to the **consumer repository**,
   not `wura-io/actions`. The job's `GITHUB_TOKEN` belongs to the caller.
   Sharing an organization or having local developer access does not grant
   another private repository access. Check inherited access and organization
   policies if you cannot grant it. See [GitHub's npm registry permissions](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-npm-registry#authenticating-to-github-packages).
2. Set permissions explicitly on the calling jobs. Bun CI and Docker Security
   inherit them: a static `packages: read` requirement would reject existing
   callers with `packages: none`. A [reusable workflow cannot elevate the
   caller's permissions](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations).
   Avoid broad repository defaults. For example, on trusted pushes:

```yaml
on:
  push:
    branches: [main]
jobs:
  ci:
    permissions:
      contents: read
      packages: read
    uses: wura-io/actions/.github/workflows/bun-ci.yml@main
    with:
      github_packages: true
      docker_suites: '["models", "e2e", "image"]'
  docker_security:
    permissions:
      contents: read
      packages: read
    uses: wura-io/actions/.github/workflows/docker-security.yml@main
    with:
      github_packages: true
      comment_on_pr: 'false'
```

For trusted PRs, keep `pull_request` and your existing gates. To retain sticky
comments, omit `comment_on_pr: 'false'` and grant `pull-requests: write` to
Docker Security only. This also gives its build token PR write access.
For the separate **release** job on push to `main`, add `github_packages: true`
under `with` in the release example. Keep `contents: write` and `packages: write`
for publication. The build gets the same job permissions; GHCR login is
unchanged. Never pass a publishing credential as a build argument.

**Trust boundary:** only enable this for reviewed code, scripts, dependencies,
Dockerfiles and isolated runners. The authenticated CI and scan jobs run on
push, manual dispatch or a same-repository PR, excluding Dependabot. Fork PRs,
`pull_request_target` and other events skip these jobs before runner assignment.
Authenticated releases run only on pushes to `main`. A skipped job is **not**
a successful validation. Gate untrusted changes separately in the caller;
never run them on a privileged self-hosted runner or share its caches. Do not
grant private package access to a repository where untrusted contributors can
change workflows to read the token or download cached private code.

Commit a [Bun-compatible `.npmrc`](https://bun.sh/docs/pm/npmrc) next to
`package.json`, substituting your scope but leaving the variable literal:

```ini
@my-org:registry=https://npm.pkg.github.com
//npm.pkg.github.com/:_authToken=${NODE_AUTH_TOKEN}
```

Bun CI sets `NODE_AUTH_TOKEN` for each locked install, not for quality,
models or E2E scripts. Only `test:image` also receives it for the build.
The **consumer's script** must forward the environment variable by name:

```sh
docker build --secret id=NODE_AUTH_TOKEN,env=NODE_AUTH_TOKEN -t app:smoke .
```

Docker Security and Release forward the same ID via Buildx `secret-envs`.
In every production and development install stage, copy only the placeholder
configuration and use a [BuildKit secret mount](https://docs.docker.com/build/building/secrets/)
(Dockerfile frontend 1.10 or newer):

```dockerfile
COPY package.json bun.lock .npmrc ./
RUN --mount=type=secret,id=NODE_AUTH_TOKEN,env=NODE_AUTH_TOKEN,required=true \
    --mount=type=cache,target=/root/.bun/install/cache \
    bun install --frozen-lockfile --ignore-scripts
```

Do not use `ARG`, `ENV`, shell tracing, literal tokens, or copy credentials to
files, caches or the runtime image. A mount does not protect against code that
prints or saves its value. The image suite blocks artifact upload if it finds
the raw token; this cannot detect transformed values.

**Troubleshooting:** HTTP 401 usually means missing or invalid authentication.
Check the opt-in, scope, token placeholder, and the script's `--secret` flag.
An absent required mount fails before Bun runs. For HTTP 403, check the caller's
`packages: read`, each package's Actions access and organization restrictions.
Never print the token. Retest with a clean workspace, empty Bun cache and a
fresh builder with `--no-cache`: changing a secret does not invalidate a layer
or clear cache mounts. `bash tests/github-packages-smoke.sh` uses a local mock
registry and synthetic token, not GitHub authorization.

### Code Review (`code-review`)

AI-powered PR code review powered by [OpenCodeReview](https://open-codereview.ai) (`alibaba/open-code-review`) and preconfigured for OpenAI (`gpt-6.1-terra` over the Responses API, `PT-BR`, `medium` OCR effort, incremental & checkpointed reviews). Terra's default model reasoning effort is also `medium`.

#### Prerequisites

- `OPENAI_API_KEY` configured in the repository's **Settings → Secrets and variables → Actions → Repository secrets** (or Org Secrets for public repos / paid plans):
  ```bash
  gh secret set OPENAI_API_KEY --repo wura-io/<repo>
  ```

#### Reusable Workflow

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

#### Inputs

| Input | Default | Description |
|-------|---------|-------------|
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

#### Reusable Workflow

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

#### Reusable Workflow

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
| `auth_header_site` | `''` | Optional hostname substring filter for sending the auth header |
| `timeout_minutes` | `45` | Job timeout in minutes (reusable workflow only) |

---
