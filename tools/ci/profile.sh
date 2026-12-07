#!/usr/bin/env bash
# Isolate the startup benchmark from frame timing so neither distorts the other's samples.
set -euo pipefail
suite=$1
bench="$RUNNER_TEMP/bench"
export NODE_PATH="$bench/node_modules"

mkdir -p served/baseline served/candidate
curl -fsSL --retry 3 -H "Authorization: Bearer $GH_TOKEN" \
  "$GITHUB_API_URL/repos/$GITHUB_REPOSITORY/tarball/$BASELINE_SITE" | tar -xz --strip-components=1 -C served/baseline
tar -xf artifact/artifact.tar -C served/candidate
npm install --prefix "$bench" --no-audit --no-fund "playwright@$PLAYWRIGHT_VERSION"
if [[ "$suite" == startup ]]; then
  # The startup tool runs its own server to control transfer size and latency.
  node tools/profile-startup.cjs served/baseline served/candidate profile/profile-startup.json
  exit
fi

if [[ "$suite" == webkit ]]; then "$bench/node_modules/.bin/playwright" install webkit; fi
echo '<!doctype html><title>Garden test fixture</title>' > served/fixture.html
origin=http://127.0.0.1:8280
python3 -m http.server 8280 --bind 127.0.0.1 --directory served > "$RUNNER_TEMP/http.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
curl -fsS --retry 5 --retry-connrefused --retry-delay 1 "$origin/fixture.html" -o /dev/null
node tools/profile-mobile.cjs "$suite" profile "$origin"
