#!/usr/bin/env bash
# The baseline board depends only on its pinned source, the fixture script, and Godot.
set -euo pipefail
mkdir -p profile "$RUNNER_TEMP/baseline-board"
baseline="$RUNNER_TEMP/baseline-board/baseline.json"
if [[ ! -s "$baseline" ]]; then
  source_dir="$RUNNER_TEMP/baseline-source"
  mkdir -p "$source_dir"
  curl -fsSL --retry 3 -H "Authorization: Bearer $GH_TOKEN" \
    "$GITHUB_API_URL/repos/$GITHUB_REPOSITORY/tarball/$BASELINE_GAME" | tar -xz --strip-components=1 -C "$source_dir"
  godot --headless --path "$source_dir/game" --import
  godot --headless --path "$source_dir/game" --script "$PWD/tools/profile-layout.gd" -- "$(mktemp -d)" "$baseline"
fi
cp "$baseline" profile/baseline.json
godot --headless --path game --script "$PWD/tools/profile-layout.gd" -- "$(mktemp -d)" "$PWD/profile/candidate.json"
godot --headless --path game --script tests/mobile_fixture.gd -- "$(mktemp -d)" "$PWD/profile/controls.json"
test -s profile/candidate.json && test -s profile/controls.json
