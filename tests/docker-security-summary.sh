#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
script=$(ruby -ryaml -e 'print YAML.load_file("docker/security/action.yml").fetch("runs").fetch("steps").find { |step| step["name"] == "Build Docker Security summary" }.fetch("run")')
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
cat > "$tmp/findings.sarif" <<'JSON'
{"runs":[{"results":[
  {"ruleId":"CVE-2026-136270","level":"error","locations":[{"physicalLocation":{"artifactLocation":{"uri":"library/lextech-api"}}}],"message":{"text":"Package: libc-bin\nInstalled Version: 2.41-12+deb13u4\nVulnerability CVE-2026-136270\nSeverity: HIGH\nFixed Version: 2.41-12+deb13u6\nLink: https://avd.aquasec.com/nvd/cve-2026-136270"}},
  {"ruleId":"CVE-2026-85091","level":"warning","locations":[{"physicalLocation":{"artifactLocation":{"uri":"library/lextech-api"}}}],"message":{"text":"Package: zlib1g Installed Version: 1.3.1 Vulnerability CVE-2026-85091 Severity: HIGH Fixed Version: 1.3.2 Link: https://avd.aquasec.com/nvd/cve-2026-85091"}}
]}]}
JSON
printf '{"runs":[{"results":[]}]}\n' > "$tmp/empty.sarif"

summarize() {
  RUNNER_TEMP="$tmp" GITHUB_STEP_SUMMARY="$tmp/step.md" GITHUB_OUTPUT="$tmp/outputs" \
    SUMMARY_FILE="$tmp/summary.md" SARIF_FILE="$1" REPORT_OUTCOME="$2" \
    SCAN_OUTCOME="$3" IMAGE_REF=lextech-api:security SEVERITY=CRITICAL,HIGH \
    RUN_URL=https://example.test/run /bin/bash -e -o pipefail -c "$script"
}

summarize "$tmp/findings.sarif" success failure
grep -Fq 'FAIL (2 findings)' "$tmp/summary.md"
grep -Fq 'CVE-2026-136270' "$tmp/summary.md"
grep -Fq 'libc-bin' "$tmp/summary.md"
grep -Fq '2.41-12+deb13u4 | 2.41-12+deb13u6' "$tmp/summary.md"
grep -Fq '| CVE-2026-136270 | libc-bin | 2.41-12+deb13u4 | 2.41-12+deb13u6 |' "$tmp/summary.md"
grep -Fq 'CVE-2026-85091' "$tmp/summary.md"
if grep -Fq 'library/lextech-api' "$tmp/summary.md"; then exit 1; fi
grep -Fq 'https://example.test/run' "$tmp/summary.md"

summarize "$tmp/empty.sarif" success success
grep -Fq 'PASS (0 findings)' "$tmp/summary.md"
if grep -Fq 'CVE-2026-136270' "$tmp/summary.md"; then exit 1; fi

summarize "$tmp/missing.sarif" failure skipped
grep -Fq 'ERROR (report unavailable)' "$tmp/summary.md"
if grep -Fq 'PASS (0 findings)' "$tmp/summary.md"; then exit 1; fi

ruby -ryaml - <<'RUBY'
steps = YAML.load_file("docker/security/action.yml").fetch("runs").fetch("steps")
scan = steps.find { |step| step["id"] == "scan" }
abort "scan must allow summary and comment before enforcement" unless scan["continue-on-error"] == true
abort "scan must still fail the job after publishing its summary" unless
  steps[-1]["name"] == "Enforce Docker Security result"
workflow = YAML.load_file(".github/workflows/docker-security.yml")
comment = workflow.fetch("jobs").fetch("pr-comment")
abort "only callers enabling comments should need PR write permission" unless
  !workflow.key?("permissions") && !comment.key?("permissions") &&
  comment.fetch("if").include?("inputs.comment_on_pr == 'true'") &&
  comment.fetch("if").include?("needs.scan.result != 'skipped'")
abort "failed scans must still produce a sticky PR comment" unless
  comment.fetch("needs") == "scan" &&
  comment.fetch("if").include?("always()") &&
  comment.fetch("steps").any? { |step| step["uses"] == "wura-io/actions/github/pr-comment@main" }
RUBY
echo "Docker Security summary renders findings, empty scans, and failures before enforcing policy"
