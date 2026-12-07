#!/usr/bin/env bash
# Run a selected scenario against the exact Pages artifact produced by the build.
set -euo pipefail
family=$1
scenario=$2
qa="$RUNNER_TEMP/garden-qa"
export NODE_PATH="$qa/node_modules"
export GARDEN_MOBILE_FIXTURE="$PWD/profile/controls.json"
packages=("playwright@$PLAYWRIGHT_VERSION")
case "$family" in
  garden) ;;
  accounts)
    export npm_config_cache="$HOME/.cache/sprout-qa-npm"
    packages+=("firebase@$FIREBASE_VERSION" "firebase-tools@$FIREBASE_TOOLS_VERSION")
    ;;
  *) echo "Unknown playtest family: $family" >&2; exit 2 ;;
esac
npm install --prefix "$qa" --prefer-offline --no-audit --no-fund "${packages[@]}"

mkdir -p web
tar -xf artifact/artifact.tar -C web
origin=http://127.0.0.1:8000
python3 -m http.server 8000 --bind 127.0.0.1 --directory web > "$RUNNER_TEMP/server.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
curl -fsS --retry 5 --retry-connrefused --retry-delay 1 "$origin/index.html" -o /dev/null

if [[ "$family" == garden ]]; then
  node tools/browser-test.cjs "$origin/" "$scenario"
else
  # emulators:exec starts a fresh Auth and Firestore database for this job's scenario.
  case "$scenario" in sessions|email|migration) ;; *) echo "Unknown account scenario: $scenario" >&2; exit 2 ;; esac
  "$qa/node_modules/.bin/firebase" emulators:exec --project demo-sprout-garden --only auth,firestore \
    "node tools/accounts-test.cjs '$origin/?emulator=1' '$scenario'"
fi
