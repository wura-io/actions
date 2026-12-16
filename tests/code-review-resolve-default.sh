#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml <<'RUBY'
workflow = YAML.load_file(".github/workflows/code-review.yml")
action = YAML.load_file("core-review/ocr/action.yml")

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

inputs = workflow.fetch(true).fetch("workflow_call").fetch("inputs")
abort "Reusable workflow must default to Terra with medium OCR effort" unless
  inputs.fetch("model").fetch("default") == "gpt-6.1-terra" &&
  inputs.fetch("effort").fetch("default") == "medium" &&
  action.fetch("inputs").fetch("model").fetch("default") == "gpt-6.1-terra" &&
  action.fetch("inputs").fetch("effort").fetch("default") == "medium"
abort "Draft PRs must be skipped by default" unless inputs.fetch("review_drafts").fetch("default") == false
guard = workflow.fetch("jobs").fetch("code-review").fetch("if")
abort "Draft guard must not block explicit comment reviews" unless
  guard.include?("inputs.review_drafts || github.event.pull_request.draft != true") &&
  guard.include?("github.event_name == 'issue_comment'")

abort "Concurrency default must be passed through both wrappers" unless
  inputs.fetch("review_concurrency").fetch("default") == "2" &&
  action.fetch("inputs").fetch("review_concurrency").fetch("default") == "2" &&
  workflow_step.fetch("with").fetch("review_concurrency").include?("inputs.review_concurrency") &&
  action_step.fetch("with").fetch("review_concurrency").include?("inputs.review_concurrency")
abort "Responses extra body must reach OCR" unless
  workflow_step.fetch("with").fetch("llm_extra_body").include?("inputs.llm_extra_body") &&
  action_step.fetch("with").fetch("llm_extra_body").include?("inputs.llm_extra_body")

puts "Draft and cost controls reach OCR; outdated-thread resolution remains enabled"
RUBY
