#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml <<'RUBY'
workflow = YAML.load_file(".github/workflows/code-review.yml")
action = YAML.load_file("code-review/action.yml")

abort "Reusable workflow must default to resolving" unless
  workflow.fetch(true).fetch("workflow_call").fetch("inputs").fetch("resolve_outdated").fetch("default") == "true"
abort "Composite action must default to resolving" unless
  action.fetch("inputs").fetch("resolve_outdated").fetch("default") == "true"

workflow_step = workflow.fetch("jobs").fetch("code-review").fetch("steps").last
action_step = action.fetch("runs").fetch("steps").find { |step| step["id"] == "ocr" }
abort "Reusable workflow must forward the input" unless
  workflow_step.fetch("with").fetch("resolve_outdated").include?("inputs.resolve_outdated")
abort "Composite action must forward the input" unless
  action_step.fetch("with").fetch("resolve_outdated").include?("inputs.resolve_outdated")

puts "Outdated-thread resolution defaults to true and reaches OCR"
RUBY
