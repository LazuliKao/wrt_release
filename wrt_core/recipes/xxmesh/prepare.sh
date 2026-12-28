#!/usr/bin/env bash
set -euo pipefail

: "${PACKAGE_DIR:?PACKAGE_DIR is required}"

config="$PACKAGE_DIR/files/zmesh.config"
migrate="$PACKAGE_DIR/files/90-zmesh-migrate"

# Preserve existing configurations, but do not start a second controller on
# first installation or inherit the legacy controller's enabled state.
if grep -Fxq $'\t'"option enabled '1'" "$config"; then
    sed -i "s/option enabled '1'/option enabled '0'/" "$config"
elif ! grep -Fxq $'\t'"option enabled '0'" "$config"; then
    echo "xxmesh: unexpected upstream default enabled option" >&2
    exit 1
fi
if grep -Fq 'for opt in enabled role arch_mode' "$migrate"; then
    sed -i 's/for opt in enabled role arch_mode/for opt in role arch_mode/' "$migrate"
elif ! grep -Fq 'for opt in role arch_mode' "$migrate"; then
    echo "xxmesh: unexpected upstream migration options" >&2
    exit 1
fi
