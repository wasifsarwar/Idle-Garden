#!/usr/bin/env bash
# The baseline board depends only on its pinned source, the fixture script, and Godot.
set -euo pipefail
mkdir -p profile
godot --headless --path game --script tests/mobile_fixture.gd -- "$(mktemp -d)" "$PWD/profile/controls.json"
test -s profile/controls.json
if [[ "${1:-all}" == controls ]]; then exit 0; fi

mkdir -p "$RUNNER_TEMP/baseline-board"
baseline="$RUNNER_TEMP/baseline-board/baseline.json"
if [[ ! -s "$baseline" ]]; then
  source_dir="$RUNNER_TEMP/baseline-source"
  mkdir -p "$source_dir"
  bash tools/ci/fetch-baseline.sh "$BASELINE_GAME" "$source_dir"
  godot --headless --path "$source_dir/game" --import
  godot --headless --path "$source_dir/game" --script "$PWD/tools/profile-layout.gd" -- "$(mktemp -d)" "$baseline"
fi
cp "$baseline" profile/baseline.json
godot --headless --path game --script "$PWD/tools/profile-layout.gd" -- "$(mktemp -d)" "$PWD/profile/candidate.json"
test -s profile/candidate.json
