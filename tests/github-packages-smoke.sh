#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
if ! command -v bun >/dev/null || ! command -v mise >/dev/null || ! docker buildx version >/dev/null 2>&1; then
  echo "SKIP: GitHub Packages smoke test requires Bun, mise and Docker Buildx"
  exit 0
fi

step() {
  ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).dig("runs", "steps").find { |s| s["name"] == ARGV[1] || s["id"] == ARGV[1] }.fetch("run")' "$@"
}
install=$(step bun/setup/action.yml 'Install locked dependencies')
run=$(step bun/run/action.yml run)
check=$(step bun/run/action.yml check)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
token="fixture-$(ruby -rsecurerandom -e 'puts SecureRandom.hex')"
mkdir -p "$tmp/project/package"
cd "$tmp/project"
unset NODE_AUTH_TOKEN
export NPM_CONFIG_USERCONFIG=/dev/null
printf '{"name":"@fixture/pkg","version":"1.0.0"}' > package/package.json
COPYFILE_DISABLE=1 tar -czf pkg.tgz package
cat > package.json <<'EOF'
{
  "packageManager": "bun@1.4.5",
  "dependencies": {"@fixture/pkg": "1.0.0"},
  "scripts": {
    "quality": "test -z \"$NODE_AUTH_TOKEN\"",
    "test:models": "test -z \"$NODE_AUTH_TOKEN\"",
    "test:e2e": "test -z \"$NODE_AUTH_TOKEN\"",
    "test:image": "docker buildx build --secret id=NODE_AUTH_TOKEN,env=NODE_AUTH_TOKEN --no-cache --output type=oci,dest=../image.tar,compression=uncompressed,force-compression=true --cache-to type=local,dest=../cache,mode=max,compression=uncompressed,force-compression=true ."
  }
}
EOF

# Run a loopback-only npm registry alongside each install, including inside BuildKit.
cat > registry.js <<'JS'
const server = Bun.serve({
  hostname: "127.0.0.1",
  port: Bun.env.PORT_NUMBER || 0,
  fetch(req) {
    const auth = req.headers.get("authorization");
    if (!Bun.env.PUBLIC_TEST) {
      if (!Bun.env.NODE_AUTH_TOKEN || auth !== `Bearer ${Bun.env.NODE_AUTH_TOKEN}`) return new Response(null, {status: 401});
      if (auth === "Bearer denied") return new Response(null, {status: 403});
    } else if (auth) throw Error("Unexpected credentials");
    if (req.url.endsWith("/pkg.tgz")) return new Response(Bun.file("pkg.tgz"));
    return Response.json({name: "@fixture/pkg", "dist-tags": {latest: "1.0.0"},
      versions: {"1.0.0": {name: "@fixture/pkg", version: "1.0.0", dist: {tarball: `${server.url}pkg.tgz`}}}});
  }
});
if (!Bun.env.PORT_NUMBER) {
  await Bun.write("port", String(server.port));
  await Bun.write(".npmrc", `@fixture:registry=${server.url}\n//127.0.0.1:${server.port}/:_authToken=\${NODE_AUTH_TOKEN}\n`);
}
const child = Bun.spawn(Bun.argv.slice(2), {stdout: "inherit", stderr: "inherit"});
process.exit(await child.exited);
JS
NODE_AUTH_TOKEN="$token" BUN_INSTALL_CACHE_DIR="$tmp/lock" bun registry.js bun install --lockfile-only
PORT_NUMBER=$(cat port)
export PORT_NUMBER
for mode in missing denied private public; do
  mkdir "$tmp/$mode"
  cp package.json bun.lock .npmrc pkg.tgz registry.js "$tmp/$mode/"
  (
    cd "$tmp/$mode"
    export BUN_INSTALL_CACHE_DIR="$PWD/cache"
    case "$mode" in
      missing) auth='' ;;
      denied) auth=denied ;;
      private) auth="$token" ;;
      public) auth=''; export PUBLIC_TEST=1; head -1 ../project/.npmrc > .npmrc ;;
    esac
    if NODE_AUTH_TOKEN="$auth" bun registry.js bash -eo pipefail -c "$install" > install.log 2>&1; then
      [[ "$mode" = private || "$mode" = public ]]
      test -s node_modules/@fixture/pkg/package.json
    else
      case "$mode" in
        missing) grep -q 401 install.log ;;
        denied) grep -q 403 install.log ;;
        *) cat install.log; exit 1 ;;
      esac
    fi
  )
done

docker buildx build --no-cache --output type=cacheonly - <<'DOCKER'
FROM scratch
LABEL fixture=public
DOCKER

cat > Dockerfile <<'DOCKER'
FROM oven/bun:1.4.5-alpine@sha256:da816670775f4c2b4e990b6b1847cf5540dcdc721a42033dd331ce7a88ba6a3b
WORKDIR /app
COPY package.json bun.lock .npmrc registry.js pkg.tgz port ./
RUN --mount=type=secret,id=NODE_AUTH_TOKEN,env=NODE_AUTH_TOKEN,required=true \
    PORT_NUMBER=$(cat port) bun registry.js bun install --frozen-lockfile --ignore-scripts
RUN test -z "${NODE_AUTH_TOKEN+x}" && test -s node_modules/@fixture/pkg/package.json
DOCKER
if docker buildx build --no-cache --output type=cacheonly . > "$tmp/missing-secret.log" 2>&1; then
  echo "Build unexpectedly succeeded without a required secret" >&2
  exit 1
fi
grep -q NODE_AUTH_TOKEN "$tmp/missing-secret.log"
for script in quality test:models test:e2e test:image; do
  export RUNNER_TEMP="$tmp/$script" SCRIPT="$script" REQUIRE_RESULTS=false
  mkdir "$RUNNER_TEMP"
  export NODE_AUTH_TOKEN=''
  if [[ "$script" == test:image ]]; then export NODE_AUTH_TOKEN="$token"; fi
  bash -eo pipefail -c "$run"
done
bash -eo pipefail -c "$check"
test -s "$tmp/cache/index.json"
tar -tf "$tmp/image.tar" | grep 'index.json' >/dev/null
# Both exports contain uncompressed blobs, including config, history and layers.
status=0
LC_ALL=C grep -arFq "$token" "$tmp" || status=$?
if [[ "$status" != 1 ]]; then
  echo "Credential persisted in the workspace, logs, image or exported cache" >&2
  exit 1
fi
printf '%s' "$token" > "$RUNNER_TEMP/wura-ci/tests.json"
if bash -eo pipefail -c "$check" >/dev/null; then
  echo "Unsafe test report accepted" >&2
  exit 1
fi
echo "Cold Bun installs, 401/403, image secret, artifacts and cache verified"
