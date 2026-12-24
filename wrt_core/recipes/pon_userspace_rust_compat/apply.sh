#!/usr/bin/env bash
set -euo pipefail

BUILD_DIR="${1:-${BUILD_DIR:-}}"
if [[ -z "$BUILD_DIR" || ! -d "$BUILD_DIR" ]]; then
    echo "错误: BUILD_DIR 未指定或不存在: $BUILD_DIR" >&2
    exit 1
fi

# Older ONU feed packages hard-code the removed packages-feed Rust layout.
# The main-tree include supplies both build and runtime dependencies.
if [[ -f "$BUILD_DIR/include/rust-package.mk" ]]; then
    for pkg in airoha-ponctl airoha-pon-daemons; do
        makefile="$BUILD_DIR/feeds/pon_userspace/$pkg/Makefile"
        [[ -f "$makefile" ]] || continue
        sed -i \
            -e '/^PKG_BUILD_DEPENDS:=rust\/host$/d' \
            -e 's@^include $(TOPDIR)/feeds/packages/lang/rust/rust-package.mk$@include $(INCLUDE_DIR)/rust-package.mk@' \
            -e 's/$(RUST_ARCH_DEPENDS)/$(RUST_PKG_DEPENDS)/g' \
            "$makefile"
        # This feed copies its local Cargo source without a vendor tarball.
        # The main-tree Rust include otherwise forces Cargo offline.
        if [[ "$pkg" == airoha-pon-daemons ]] && ! grep -q '^CARGO_PKG_ARGS[[:space:]]*[:?+]*=' "$makefile"; then
            printf '\nCARGO_PKG_ARGS = --locked\n' >> "$makefile"
        fi
    done
fi
