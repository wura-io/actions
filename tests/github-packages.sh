#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml - <<'RUBY'
ci, security, release = %w[bun-ci docker-security release-docker].map do |name|
  workflow = YAML.load_file(".github/workflows/#{name}.yml")
  input = workflow.fetch("on", workflow[true]).fetch("workflow_call").fetch("inputs").fetch("github_packages")
  abort "#{name} must opt in" unless input["type"] == "boolean" && input["default"] == false
  workflow
end
abort "public CI must accept contents-only callers" if ci.key?("permissions")
abort "only release needs write access" unless release["permissions"] == {"contents"=>"write", "packages"=>"write"}

[ci.dig("jobs", "quality"), security.dig("jobs", "scan")].each do |job|
  guard = job.fetch("if")
  abort "reject fork PRs and Dependabot before scheduling" unless
    guard.include?("github.event_name == 'pull_request'") &&
    guard.include?("github.event.pull_request.head.repo.full_name == github.repository") &&
    guard.include?("github.actor != 'dependabot[bot]'") && !guard.include?("pull_request_target")
end
abort "Docker suites must depend on the guarded quality job" unless ci.dig("jobs", "docker", "needs") == "quality"
ci.fetch("jobs").each do |name, job|
  steps = job.fetch("steps")
  setup = steps.find { |s| s["uses"] == "wura-io/actions/bun/setup@main" }
  run = steps.find { |s| s["uses"] == "wura-io/actions/bun/run@main" }
  abort "missing install opt-in" unless setup.dig("with", "github_packages") == '${{ inputs.github_packages }}'
  expected = name == "docker" ? "${{ inputs.github_packages && matrix.suite == 'image' }}" : nil
  abort "only test:image can build with credentials" unless run.dig("with", "github_packages") == expected
end

%w[setup run].each do |name|
  steps = YAML.load_file("bun/#{name}/action.yml").dig("runs", "steps")
  command = name == "setup" ? "bun install --frozen-lockfile" : 'bun run "$SCRIPT"'
  step = steps.find { |s| s.fetch("run", "").include?(command) }
  token = step.dig("env", "NODE_AUTH_TOKEN")
  abort "Bun #{name} must opt in to the job token" unless
    token.include?("inputs.github_packages == 'true'") && token.include?("&& github.token || ''")
  next unless name == "run"
  abort "private image artifacts must pass the credential check" unless
    token.include?("inputs.script == 'test:image'") && steps.last.fetch("if").include?("steps.check.outcome == 'success'")
end

release_job = release.dig("jobs", "release")
abort "private releases require a main push" unless
  release_job.fetch("if").include?("github.event_name == 'push' && github.ref == 'refs/heads/main'")
abort "missing release opt-in" unless
  release_job["steps"].find { |s| s["id"] == "docker_release" }.dig("with", "github_packages") == '${{ inputs.github_packages }}'
publish = YAML.load_file("docker/release/action.yml").dig("runs", "steps")
login = publish.find { |s| s["uses"]&.start_with?("docker/login-action@") }
abort "GHCR login must keep its own credential" unless login.dig("with", "password") == '${{ inputs.token }}'
[security.dig("jobs", "scan", "steps"), publish].each do |steps|
  build = steps.find { |s| s["uses"]&.start_with?("docker/build-push-action@") }
  abort "use the job token only via BuildKit" unless
    build.dig("env", "NODE_AUTH_TOKEN").include?("&& github.token || ''") &&
    build.dig("with", "secret-envs").include?("&& 'NODE_AUTH_TOKEN=NODE_AUTH_TOKEN' || ''") &&
    !build.fetch("with").key?("build-args")
end
RUBY
echo "GitHub Packages is opt-in for installs and image builds"
