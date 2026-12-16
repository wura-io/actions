#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml - <<'RUBY'
security = YAML.load_file(".github/workflows/docker-security.yml")
abort "security workflow must be reusable and read-only" unless
  security.fetch("on", security.fetch(true, {})).key?("workflow_call") &&
  security.fetch("permissions") == { "contents" => "read" }
steps = security.fetch("jobs").fetch("scan").fetch("steps")
build = steps.find { |step| step["uses"]&.start_with?("docker/build-push-action@") }
abort "scan must build locally without publishing" unless
  build.fetch("with").fetch("load") == true &&
  build.fetch("with").fetch("push") == false &&
  steps.any? { |step| step["uses"] == "wura-io/actions/docker/security@main" }

release = YAML.load_file(".github/workflows/release-docker.yml")
release_steps = release.fetch("jobs").fetch("release").fetch("steps")
abort "release must not run a vulnerability scan" if
  release_steps.any? { |step| step["uses"] == "wura-io/actions/docker/security@main" }
guard = release_steps.index { |step| step["name"] == "Confirm the CI-approved main commit" }
publish = release_steps.index { |step| step["id"] == "gh_release" }
abort "CI commit must be checked before publishing" unless guard && publish && guard < publish
abort "release must attach its immutable image reference" unless
  release_steps.any? { |step| step["name"] == "Record immutable image reference" } &&
  release_steps.any? { |step| step["uses"] == "wura-io/actions/github/release-assets@main" }
RUBY
echo "Docker Security runs in CI without push; release verifies the CI commit"
