#!/usr/bin/env bash
set -euo pipefail

: "${BUILD_DIR:?BUILD_DIR is required}"

# AN7581 runs the vendor's ARM32 multiapd natively on its arm64 kernel.
config_dir="$BUILD_DIR/target/linux/airoha/an7581"
[ -d "$config_dir" ] || exit 0
shopt -s nullglob
configs=("$config_dir"/config-*)
[ "${#configs[@]}" -eq 1 ] || {
    echo "zte-mesh: expected one AN7581 kernel config in $config_dir" >&2
    exit 1
}
# Do not let a successful host-architecture build hide a failed target build.
makefile="$BUILD_DIR/custom_feed/zte-mesh/Makefile"
grep -Fq 'ZTE_MESH_TARGET_CC="$(TARGET_CC)"' "$makefile" || {
    echo "zte-mesh: unexpected target compiler setting" >&2
    exit 1
}
if ! grep -Fq 'ZTE_MESH_REQUIRE_ARCHES="aarch64"' "$makefile"; then
    sed -i 's|ZTE_MESH_TARGET_CC="$(TARGET_CC)"|ZTE_MESH_REQUIRE_ARCHES="aarch64" ZTE_MESH_TARGET_CC="$(TARGET_CC)"|' "$makefile"
fi
python3 - "${configs[0]}" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
lines = path.read_text().splitlines()
symbols = {"CONFIG_COMPAT", "CONFIG_SYSVIPC"}
lines = [line for line in lines if not any(
    re.match(rf"^(?:{symbol}=|# {symbol} is not set$)", line)
    for symbol in symbols
)]
lines.extend(f"{symbol}=y" for symbol in sorted(symbols))
path.write_text("\n".join(lines) + "\n")
PY
