#!/usr/bin/env bash
# The OpenWrt build needs its own signing pair to install locally built APKs.
# Only the pinned release public key may be installed by base-files.
set -euo pipefail
cd "${1:?OpenWrt tree required}"
mkdir -p build-keys release-keys
if [[ -e public-key.pem ]]; then
    # Incremental builds also consume packages signed by the original build.
    cp public-key.pem build-keys/baseline.pem
    cmp release-keys/public-key.pem "$GITHUB_WORKSPACE/config/public-key.pem"
else
    cp "$GITHUB_WORKSPACE/config/public-key.pem" release-keys/
    sed -i 's|$(CP) $(BUILD_KEY_APK_PUB) $(1)/etc/apk/keys/|$(CP) $(TOPDIR)/release-keys/public-key.pem $(1)/etc/apk/keys/|' package/base-files/Makefile
fi
grep -Fq '$(CP) $(TOPDIR)/release-keys/public-key.pem $(1)/etc/apk/keys/' package/base-files/Makefile
openssl ecparam -name prime256v1 -genkey -noout -out private-key.pem
openssl ec -in private-key.pem -pubout -out public-key.pem
cp public-key.pem build-keys/current.pem
