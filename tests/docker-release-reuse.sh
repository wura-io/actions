#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
script=$(ruby -ryaml -e 'puts YAML.load_file("docker/release/action.yml").fetch("runs").fetch("steps").find { |step| step["id"] == "existing" }.fetch("run")')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
digest="sha256:$(printf '%064d' 1)"
mkdir "$tmp/bin"
cat > "$tmp/bin/docker" <<'SH'
#!/usr/bin/env bash
[[ "$*" == 'buildx imagetools inspect ghcr.io/wura-io/lextech-api:1.0.0 --format {{json .Manifest.Digest}}' ]]
if [[ "${IMAGE_EXISTS:-true}" == true ]]; then
  printf '"%s"\n' "$PUBLISHED_DIGEST"
else
  echo "manifest unknown: not found" >&2
  exit 1
fi
SH
chmod +x "$tmp/bin/docker"

run_inspection() (
  PATH="$tmp/bin:$PATH" IMAGE=ghcr.io/wura-io/lextech-api VERSION=1.0.0 \
    PUBLISHED_DIGEST="$digest" GITHUB_OUTPUT="$tmp/outputs" \
    /bin/bash -e -o pipefail -c "$script"
)

run_inspection
printf 'digest=%s\n' "$digest" | cmp - "$tmp/outputs"
: > "$tmp/outputs"
IMAGE_EXISTS=false run_inspection
test ! -s "$tmp/outputs"

ruby -ryaml - <<'RUBY'
action = YAML.load_file("docker/release/action.yml")
abort "digest must come from the published image or new build" unless
  action.fetch("outputs").fetch("digest").fetch("value").include?("steps.existing.outputs.digest")
build = action.fetch("runs").fetch("steps").find { |step| step["id"] == "build" }
abort "existing version must not be rebuilt or pushed" unless
  build.fetch("if").include?("steps.existing.outputs.digest == ''")
RUBY
echo "Existing GHCR version is reused without a second push"
