#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml - <<'RUBY'
security = YAML.load_file(".github/workflows/docker-security.yml")
abort "security workflow must inherit caller permissions for optional packages and comments" unless
  security.fetch("on", security.fetch(true, {})).key?("workflow_call") &&
  !security.key?("permissions") && !security.dig("jobs", "scan").key?("permissions")
steps = security.fetch("jobs").fetch("scan").fetch("steps")
build = steps.find { |step| step["uses"]&.start_with?("docker/build-push-action@") }
abort "scan must build locally without publishing" unless
  build.fetch("with").fetch("load") == true &&
  build.fetch("with").fetch("push") == false &&
  steps.any? { |step| step["uses"] == "wura-io/actions/docker/security@main" }
abort "failed scans must upload a summary for the sticky comment" unless
  steps.any? { |step| step["name"] == "Upload Docker Security summary for PR comment" && step.fetch("if").include?("always()") }

release = YAML.load_file(".github/workflows/release-docker.yml")
release_steps = release.fetch("jobs").fetch("release").fetch("steps")
abort "release must not run a vulnerability scan" if
  release_steps.any? { |step| step["uses"] == "wura-io/actions/docker/security@main" }
abort "release must attach its immutable image reference" unless
  release_steps.any? { |step| step["name"] == "Record immutable image reference" } &&
  release_steps.any? { |step| step["uses"] == "wura-io/actions/github/release-assets@main" }
RUBY
echo "Docker Security builds locally; release publishes without another scan"
