#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
script=$(ruby -ryaml -e 'puts YAML.load_file("docker/release/action.yml").fetch("runs").fetch("steps").find { |step| step["id"] == "name" }.fetch("run")')
output=$(mktemp)
trap 'rm -f "$output"' EXIT

IMAGE_NAME='WuRa-Io/LexTech-API' GITHUB_OUTPUT="$output" /bin/bash -e -o pipefail -c "$script"
printf 'lowercase=wura-io/lextech-api\n' | cmp - "$output"
echo "Docker release image name is normalized on the Mac runner"
