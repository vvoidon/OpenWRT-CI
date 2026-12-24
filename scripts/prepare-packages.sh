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

# Migrate both imported packages and the real feed directories behind package/feeds.
MIGRATE_RUST_PACKAGE_HELPERS() {
	local makefile
	while IFS= read -r -d '' makefile; do
		if grep -Fq 'feeds/packages/lang/rust/rust-package.mk' "$makefile"; then
			# Dynamic Rust binaries also need the target libstd package.
			sed -i "s/\$(RUST_ARCH_DEPENDS)/\$(RUST_PKG_DEPENDS)/g" "$makefile"
			# In-tree sources with a lockfile but no vendor tree need registry access.
			if [[ -f ${makefile%/*}/src/Cargo.lock && ! -d ${makefile%/*}/src/vendor ]] && ! grep -q '^CARGO_PKG_ARGS' "$makefile"; then
				sed -i '/^include .*rust-package\.mk$/a CARGO_PKG_ARGS:=--locked' "$makefile"
			fi
		fi
		sed -i \
			-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-package.mk|\$(TOPDIR)/include/rust-package.mk|g" \
			-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-host-build.mk|\$(TOPDIR)/include/rust-host-build.mk|g" \
			-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-values.mk|\$(TOPDIR)/include/rust-values.mk|g" \
			-e '/^PKG_BUILD_DEPENDS:=rust\/host$/d' \
			-e 's|^PKG_BUILD_DEPENDS:=rust/host[[:blank:]]\+|PKG_BUILD_DEPENDS:=|' \
			"$makefile"
	done < <(find ./package ./feeds -type f -name Makefile -exec grep -lZF \
		-e 'feeds/packages/lang/rust/' -e 'PKG_BUILD_DEPENDS:=rust/host' {} +)
}
MIGRATE_RUST_PACKAGE_HELPERS
