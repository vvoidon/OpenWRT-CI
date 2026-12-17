#!/usr/bin/env bash
# Never run binaries from the build artifact on the signing runner.
set -euo pipefail
cd "${RUNNER_TEMP:?}"
curl -fsSL --retry 3 https://dl-cdn.alpinelinux.org/alpine/v3.23/main/x86_64/apk-tools-static-3.0.12-r0.apk -o apk-tools.apk
echo 'fcae260cc4d023fa49bb1f525e9acfd784fdce79d1f32aaf2d794835ada02932  apk-tools.apk' | sha256sum -c -
tar -xzf apk-tools.apk sbin/apk.static
