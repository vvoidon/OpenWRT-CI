#!/usr/bin/env bash
# Never run binaries from the build artifact on the signing runner.
set -euo pipefail
cd "${RUNNER_TEMP:?}"
curl -fsSL --retry 3 https://dl-cdn.alpinelinux.org/alpine/v3.23/main/x86_64/apk-tools-static-3.0.15-r0.apk -o apk-tools.apk
echo '3c82b5702b799eae126d4d4f5a794fa46e17d98d35512ef19f104593102994ca  apk-tools.apk' | sha256sum -c -
tar -xzf apk-tools.apk sbin/apk.static
