#!/usr/bin/env bash
set -euo pipefail

[[ "${GITHUB_RUN_ATTEMPT:-1}" =~ ^[0-9]+$ ]] || exit 1
(( GITHUB_RUN_ATTEMPT > 1 )) || exit 1

while IFS= read -r tag; do
  commit=$(git rev-parse "$tag^{commit}")
  [[ "$(git rev-list --parents -n 1 "$commit")" == "$commit ${RELEASE_SOURCE_SHA:-$GITHUB_SHA}" ]] || continue

  subject=$(git show -s --format=%s "$commit")
  [[ "$subject" =~ ^chore\(release\):\ ([0-9]+\.[0-9]+\.[0-9]+)\ \[skip\ ci\]$ ]] || continue
  version=${BASH_REMATCH[1]}
  placeholder="\${version}"
  [[ "$tag" == "${TAG_FORMAT/"$placeholder"/$version}" ]] || continue

  if ! available=$(gh release view "$tag" --repo "$GITHUB_REPOSITORY" \
    --json isDraft,assets \
    --jq '.isDraft == false and ([.assets[].name] | index("image-digest.txt") == null)'); then
    echo "Unable to inspect existing release $tag" >&2
    exit 2
  fi
  [[ "$available" == true ]] || continue

  printf 'created=true\nversion=%s\ntag=%s\n' "$version" "$tag" >> "$GITHUB_OUTPUT"
  echo "Resuming incomplete release $tag"
  exit 0
done < <(git tag --sort=-version:refname)

exit 1
