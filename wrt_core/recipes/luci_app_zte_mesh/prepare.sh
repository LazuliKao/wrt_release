#!/usr/bin/env bash
set -euo pipefail

: "${PACKAGE_DIR:?PACKAGE_DIR is required}"
: "${BUILD_DIR:?BUILD_DIR is required}"

makefile="$PACKAGE_DIR/Makefile"
helper="$BUILD_DIR/custom_feed/zte-mesh-build-tools/launcher-arches.sh"
[ -f "$helper" ] || { echo "zte-mesh: launcher build script is missing" >&2; exit 1; }
grep -Fq 'ZTE_MESH_LAUNCHER_BUILD ?= $(CURDIR)/../../tools/build/launcher-arches.sh' "$makefile" || {
    echo "zte-mesh: unexpected launcher build script setting" >&2
    exit 1
}
sed -i 's|ZTE_MESH_LAUNCHER_BUILD ?= $(CURDIR)/../../tools/build/launcher-arches.sh|ZTE_MESH_LAUNCHER_BUILD ?= $(TOPDIR)/custom_feed/zte-mesh-build-tools/launcher-arches.sh|' "$makefile"
