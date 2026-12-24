#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$RUNNER_TEMP/previous-state"
latest_tag=$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq '.tag_name' 2>/dev/null || true)
echo "BASELINE_TAG=$latest_tag" >> "$GITHUB_ENV"
if [[ -n "$latest_tag" ]]; then
  gh release download "$latest_tag" \
    --repo "$GITHUB_REPOSITORY" \
    --pattern source-state.txt \
    --dir "$RUNNER_TEMP/previous-state" \
    --clobber || true
  gh release download "$latest_tag" \
    --repo "$GITHUB_REPOSITORY" \
    --pattern source-coverage.json \
    --dir "$RUNNER_TEMP/previous-state" \
    --clobber || true
fi
# Repository-only deployments keep the firmware Release immutable.
# Use Pages state only when it belongs to that same firmware baseline.
base="${WRT_APK_REPO%/snapshots}"
mkdir -p "$RUNNER_TEMP/pages-state"
if curl -fsSL --retry 3 "$base/repositories.json?run=$GITHUB_RUN_ID" \
    -o "$RUNNER_TEMP/pages-state/repositories.json" &&
    jq -e --arg tag "$latest_tag" '.baseline_tag == $tag and $tag != ""' \
      "$RUNNER_TEMP/pages-state/repositories.json" >/dev/null &&
    curl -fsSL --retry 3 "$base/source-state.txt?run=$GITHUB_RUN_ID" \
      -o "$RUNNER_TEMP/pages-state/source-state.txt" &&
    curl -fsSL --retry 3 "$base/source-coverage.json?run=$GITHUB_RUN_ID" \
      -o "$RUNNER_TEMP/pages-state/source-coverage.json"; then
  # The state hash must match the deployment metadata before reuse.
  actual=$(sha256sum "$RUNNER_TEMP/pages-state/source-state.txt" | awk '{print $1}')
  expected=$(jq -r '.fingerprint' "$RUNNER_TEMP/pages-state/repositories.json")
  coverage_actual=$(sha256sum "$RUNNER_TEMP/pages-state/source-coverage.json" | awk '{print $1}')
  coverage_expected=$(jq -r '.source_coverage_sha256' "$RUNNER_TEMP/pages-state/repositories.json")
  if [[ "$actual" == "$expected" && "$coverage_actual" == "$coverage_expected" ]]; then
    cp "$RUNNER_TEMP/pages-state/"source-{state.txt,coverage.json} "$RUNNER_TEMP/previous-state/"
  fi
fi
