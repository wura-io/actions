#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -r "$tmp"' EXIT

# Exercise the summary step as shipped, not a copy of its jq expressions.
ruby -ryaml -e 'print YAML.load_file("security-sast/action.yml").fetch("runs").fetch("steps").find { |s| s["name"] == "Build SAST markdown summary" }.fetch("run")' > "$tmp/summary.sh"
cat > "$tmp/results.sarif" <<'JSON'
{"runs":[{"results":[
  {"ruleId":"waived","suppressions":[{"kind":"inSource"}],"message":{"text":"Intentional exception"}},
  {"ruleId":"active","message":{"text":"Real finding"}},
  {"ruleId":"rejected","suppressions":[{"kind":"external","status":"rejected"}],"message":{"text":"Not waived"}}
]}]}
JSON
jq '{runs:[{results:[.runs[0].results[0]]}]}' "$tmp/results.sarif" > "$tmp/suppressed.sarif"
printf '{"runs":[{"results":[]}]}\n' > "$tmp/empty.sarif"

summarize() {
  RUNNER_TEMP="$tmp" GITHUB_STEP_SUMMARY="$tmp/step.md" GITHUB_OUTPUT="$tmp/outputs" \
    SUMMARY_FILE="$tmp/summary.md" RUN_URL="https://example.test/run" \
    ENABLE_SEMGREP=true SEMGREP_EXIT=0 SEMGREP_SARIF="$1" FAIL_ON_FINDINGS=true \
    ENABLE_TRIVY=true TRIVY_OUTCOME=success TRIVY_SARIF="$tmp/empty.sarif" \
    TRIVY_SEVERITY=CRITICAL,HIGH ENABLE_TRUFFLEHOG=false TRUFFLEHOG_OUTCOME=skipped \
    bash "$tmp/summary.sh"
}

summarize "$tmp/suppressed.sarif"
grep -Fq '| Semgrep (SAST) | PASS (0 findings) |' "$tmp/summary.md"
! grep -Fq 'waived' "$tmp/summary.md"

summarize "$tmp/results.sarif"
grep -Fq '| Semgrep (SAST) | FAIL (2 findings) |' "$tmp/summary.md"
grep -Fq 'active' "$tmp/summary.md"
grep -Fq 'rejected' "$tmp/summary.md"
! grep -Fq 'waived' "$tmp/summary.md"

echo "SAST summary handles accepted, rejected, and absent suppressions"
