#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

# Avoid adding an undeclared TSS2 dependency on full and incremental builds.
gnutls=feeds/packages/libs/gnutls/Makefile
if [[ -f "$gnutls" ]] && ! grep -Fqx 'CONFIGURE_ARGS += --without-tpm2' "$gnutls"; then
  sed -i '/package\.mk/a CONFIGURE_ARGS += --without-tpm2' "$gnutls"
  grep -Fqx 'CONFIGURE_ARGS += --without-tpm2' "$gnutls" || {
    echo "::error::Cannot locate package.mk in $gnutls" >&2
    exit 1
  }
fi

menu=package/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json
if [[ -f "$menu" ]]; then
  sed -i 's/network/services/g' "$menu"
fi
