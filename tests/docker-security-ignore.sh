#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
script=$(ruby -ryaml -e 'puts YAML.load_file("docker/security/action.yml").fetch("runs").fetch("steps").find { |step| step["id"] == "ignores" }.fetch("run")')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

(
  cd "$tmp"
  IGNORE_FILE=.trivyignore.yaml GITHUB_OUTPUT="$tmp/outputs" /bin/bash -e -o pipefail -c "$script"
  test ! -s "$tmp/outputs"

  touch .trivyignore.yaml
  IGNORE_FILE=.trivyignore.yaml GITHUB_OUTPUT="$tmp/outputs" /bin/bash -e -o pipefail -c "$script"
  printf 'path=.trivyignore.yaml\n' | cmp - "$tmp/outputs"

  if IGNORE_FILE=missing-custom-ignore.yaml GITHUB_OUTPUT="$tmp/outputs" /bin/bash -e -o pipefail -c "$script"; then
    echo "Explicit missing ignore file should fail" >&2
    exit 1
  fi
)
echo "Optional Trivy ignore file is selected only when present"
