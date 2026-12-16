#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml - <<'RUBY'
ci = YAML.load_file(".github/workflows/bun-ci.yml").fetch("jobs").fetch("docker")
steps = ci.fetch("steps")
setup = steps.index { |step| step["uses"] == "wura-io/actions/bun/setup@main" }
validate = steps.index { |step| step["uses"] == "wura-io/actions/docker/validate@main" }
abort "mise must be installed before Docker validation" unless setup && validate && setup < validate

builder = steps.find { |step| step["uses"]&.start_with?("docker/setup-buildx-action@") }
abort "image suite needs a BuildKit builder with images in the daemon" unless
  builder && builder["if"] == "matrix.suite == 'image'" && builder.fetch("with").fetch("driver") == "docker"

test_step = steps.find { |step| step["uses"] == "wura-io/actions/bun/run@main" }
abort "Colima must expose the daemon socket to Ryuk" unless
  test_step.fetch("env", {}).fetch("TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE", "").include?("/var/run/docker.sock")
abort "docker build must use the provisioned builder" unless
  test_step.fetch("env").fetch("BUILDX_BUILDER", "").include?("steps.buildx.outputs.name")

["security/sast/action.yml", "docker/security/action.yml"].each do |file|
  steps = YAML.load_file(file).fetch("runs").fetch("steps")
  setup = steps.find { |step| step["name"] == "Set up Trivy with mise" }
  abort "#{file} must select the installed Trivy version for action shims" unless
    setup && setup.fetch("run").include?("MISE_TRIVY_VERSION=")
end

semgrep = YAML.load_file("security/sast/action.yml").fetch("runs").fetch("steps")
  .find { |step| step["name"] == "Run Semgrep SAST" }
abort "Semgrep should scan first-party code, not vendored agent examples" unless
  semgrep.fetch("run").include?("--exclude '.agents/skills/**'")
RUBY
echo "Mac runner tool setup and first-party scanning are configured"
