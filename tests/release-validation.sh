#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
script=$(ruby -ryaml -e 'puts YAML.load_file(".github/workflows/release-docker.yml").fetch("jobs").fetch("release").fetch("steps").find { |step| step["name"] == "Confirm the CI-approved main commit" }.fetch("run")')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q -b main
git -C "$tmp" -c user.name=Test -c user.email=test@example.com commit --allow-empty -qm 'feat: approved'
approved=$(git -C "$tmp" rev-parse HEAD)
git -C "$tmp" update-ref refs/remotes/origin/main "$approved"

validate() (
  cd "$tmp"
  VALIDATED_SHA="$approved" GITHUB_RUN_ATTEMPT="$1" /bin/bash -e -o pipefail -c "$script"
)

validate 1
git -C "$tmp" -c user.name=Test -c user.email=test@example.com commit --allow-empty -qm 'chore(release): 1.0.0 [skip ci]'
git -C "$tmp" tag v1.0.0
git -C "$tmp" update-ref refs/remotes/origin/main "$(git -C "$tmp" rev-parse HEAD)"
validate 2
if validate 1; then echo "First attempt must not accept an advanced main" >&2; exit 1; fi

git -C "$tmp" -c user.name=Test -c user.email=test@example.com commit --allow-empty -qm 'feat: unvalidated'
git -C "$tmp" update-ref refs/remotes/origin/main "$(git -C "$tmp" rev-parse HEAD)"
if validate 2; then echo "Unvalidated commit must never be released" >&2; exit 1; fi
echo "Release checks the CI-approved SHA and safely handles its own rerun"
