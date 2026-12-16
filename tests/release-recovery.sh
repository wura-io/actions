#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml - <<'RUBY'
workflow = YAML.load_file(".github/workflows/release-docker.yml")
abort "release must select native runner platform by default" unless
  workflow.fetch("on", workflow.fetch(true, {})).fetch("workflow_call").fetch("inputs").fetch("platforms").fetch("default") == ""
release = workflow.fetch("jobs").fetch("release").fetch("steps")
abort "release must use the semantic release output before publishing" unless
  release.find { |step| step["id"] == "docker_release" }.fetch("if").include?("gh_release.outputs.created")
docker = YAML.load_file("docker/release/action.yml").fetch("runs").fetch("steps")
builder = docker.find { |step| step["uses"]&.start_with?("docker/setup-buildx-action@") }
abort "release must use the CI-proven daemon builder" unless
  builder.fetch("with") == { "version" => "v0.39.1", "driver" => "docker" }
github = YAML.load_file("github/release/action.yml").fetch("runs").fetch("steps").first.fetch("run")
abort "comments must be disabled without elevated token permissions" unless
  github.include?("successCommentCondition: false") && github.include?("failCommentCondition: false")
RUBY

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q -b main
git -C "$tmp" -c user.name=Test -c user.email=test@example.com commit --allow-empty -qm 'feat: new feature'
original=$(git -C "$tmp" rev-parse HEAD)
git -C "$tmp" -c user.name=Test -c user.email=test@example.com commit --allow-empty -qm 'chore(release): 1.0.0 [skip ci]'
git -C "$tmp" tag v1.0.0
mkdir "$tmp/bin"
cat > "$tmp/bin/gh" <<'SH'
#!/usr/bin/env bash
[[ "$*" == 'release view v1.0.0 --repo wura-io/lextech-api --json isDraft,assets --jq .isDraft == false and ([.assets[].name] | index("image-digest.txt") == null)' ]]
printf '%s\n' "${RELEASE_AVAILABLE:-true}"
SH
chmod +x "$tmp/bin/gh"

run_recovery() (
  cd "$tmp"
  PATH="$tmp/bin:$PATH" GITHUB_SHA="${EVENT_SHA:-$original}" \
    RELEASE_SOURCE_SHA="${SOURCE_SHA:-}" GITHUB_REPOSITORY=wura-io/lextech-api \
    TAG_FORMAT='v${version}' GITHUB_OUTPUT="$tmp/outputs" GITHUB_RUN_ATTEMPT="$1" \
    bash "$OLDPWD/github/release/recover.sh"
)

run_recovery 2
printf 'created=true\nversion=1.0.0\ntag=v1.0.0\n' | cmp - "$tmp/outputs"
: > "$tmp/outputs"
EVENT_SHA=not-the-source SOURCE_SHA="$original" run_recovery 2
printf 'created=true\nversion=1.0.0\ntag=v1.0.0\n' | cmp - "$tmp/outputs"
: > "$tmp/outputs"
if run_recovery 1; then echo "First attempt should not recover" >&2; exit 1; fi
if RELEASE_AVAILABLE=false run_recovery 2; then echo "Completed release should not recover" >&2; exit 1; fi
git -C "$tmp" tag -d v1.0.0 >/dev/null
git -C "$tmp" tag v1.0.0 "$original"
if run_recovery 2; then echo "Unrelated tag should not recover" >&2; exit 1; fi
echo "Release recovery respects prior tag, original commit and missing digest"
