#!/usr/bin/env bash
# Both baselines are pinned commits of the public game repository.
set -euo pipefail
commit=$1
directory=$2
options=(--fail --silent --show-error --location --retry 3)
if [[ -n "${GH_TOKEN:-}" ]]; then options+=(-H "Authorization: Bearer $GH_TOKEN"); fi
curl "${options[@]}" "$GITHUB_API_URL/repos/$GITHUB_REPOSITORY/tarball/$commit" |
  tar -xz --strip-components=1 -C "$directory"
