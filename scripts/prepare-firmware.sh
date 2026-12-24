#!/usr/bin/env bash
set -euo pipefail
cat "$GITHUB_WORKSPACE/config/$WRT_CONFIG.config" "$GITHUB_WORKSPACE/config/packages.config" >> .config
"$GITHUB_WORKSPACE/scripts/configure-firmware.sh"
make defconfig -j"$BUILD_JOBS"
python3 "$GITHUB_WORKSPACE/scripts/prepare_host_tools.py" .
make defconfig -j"$BUILD_JOBS"
python3 "$GITHUB_WORKSPACE/scripts/prune_packages.py"
make defconfig -j"$BUILD_JOBS"
python3 "$GITHUB_WORKSPACE/scripts/prune_packages.py" --check
python3 "$GITHUB_WORKSPACE/scripts/validate_packages.py" config
python3 "$GITHUB_WORKSPACE/scripts/source_inputs.py" footprint \
  --state "$SOURCE_STATE_FILE" --output "$GITHUB_WORKSPACE/build-state/source-coverage.json"

[[ $(grep -Ec '^CONFIG_TARGET_DEVICE_.*=y$' .config) -eq 1 ]]
grep -q '^CONFIG_TARGET_DEVICE_qualcommbe_ipq53xx_DEVICE_jdcloud_re-cs-08=y$' .config
grep -q '^CONFIG_ALL_NONSHARED=y$' .config
grep -q '^CONFIG_PACKAGE_luci-app-homeproxy=y$' .config
grep -q '^CONFIG_LUCI_LANG_zh_Hans=y$' .config
for package in kmod-tls kmod-bonding; do
  grep -q "^CONFIG_PACKAGE_${package}=y$" .config
done
for feature in CGROUPS NAMESPACES SECCOMP; do
  grep -q "^CONFIG_KERNEL_${feature}=y$" .config
done
for package in docker dockerd docker-compose luci-app-dockerman luci-i18n-dockerman-zh-cn; do
  grep -q "^CONFIG_PACKAGE_${package}=y$" .config
done
if grep -Eq '^CONFIG_PACKAGE_(kmod-ipt-rtpengine|iptables-mod-rtpengine|rtpengine|rtpengine-no-transcode|rtpengine-recording)=[ym]$' .config; then
  echo "Unsupported RTPengine packages were selected" >&2
  exit 1
fi
make clean -j"$BUILD_JOBS"
