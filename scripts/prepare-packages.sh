#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/common.sh"

update_package() {
	local name=$1 repo=$2 branch=$3 aliases=${4:-}
	local directory="./package/${repo#*/}" match
	local -a names=("$name") extra=()
	read -r -a extra <<< "$aliases"
	names+=("${extra[@]}")

	# Leave the feed copy in place until its replacement is fetched successfully.
	checkout_locked "$repo" "$branch" package "$directory"
	# cnleen9/luci-app-zte-mesh keeps its OpenWrt package definitions under
	# openwrt/. Flatten that directory so the build system discovers both
	# zte-mesh and luci-app-zte-mesh as normal package directories.
	if [[ -d $directory/openwrt ]]; then
		cp -a "$directory/openwrt/." "$directory/"
		rm -rf "$directory/openwrt"
	fi
	for name in "${names[@]}"; do
		while IFS= read -r -d '' match; do
			rm -rf -- "$match"
			echo "Replaced feed package: $match"
		done < <(find ./feeds/luci ./feeds/packages -maxdepth 3 \
			-type d -iname "*$name*" -print0)
	done
}

while IFS='|' read -r name repo branch aliases; do
	[[ -n "$name" && "$name" != '#'* ]] || continue
	update_package "$name" "$repo" "$branch" "$aliases"
done < "$SCRIPT_DIR/../config/external-packages.list"

vantage_patch="$SCRIPT_DIR/../patches/vantage/010-optional-wireless-dashboard.patch"
if [[ ${REUSE_LOCKED_CHECKOUT:-false} != true ]] ||
	! git -C package/luci-theme-vantage apply --reverse --check "$vantage_patch" 2>/dev/null; then
	git -C package/luci-theme-vantage apply "$vantage_patch"
fi

# Imported packages may still name the retired feed-local Rust helpers.
# Rewrite those declarations to the current OpenWrt core helpers.
MIGRATE_RUST_PACKAGE_HELPERS() {
	local makefile
	while IFS= read -r -d '' makefile; do
		if grep -Fq 'feeds/packages/lang/rust/' "$makefile" || grep -Fxq 'PKG_BUILD_DEPENDS:=rust/host' "$makefile"; then
			sed -i \
				-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-package.mk|\$(TOPDIR)/include/rust-package.mk|g" \
				-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-host-build.mk|\$(TOPDIR)/include/rust-host-build.mk|g" \
				-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-values.mk|\$(TOPDIR)/include/rust-values.mk|g" \
				-e '/^PKG_BUILD_DEPENDS:=rust\/host$/d' \
				"$makefile"
		fi
	done < <(find ./package -type f -name Makefile -print0)
}
MIGRATE_RUST_PACKAGE_HELPERS
