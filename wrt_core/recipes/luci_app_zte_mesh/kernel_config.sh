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

# Enabling CONFIG_COMPAT exposes further Kconfig symbols without defaults.
# syncconfig prompts for such NEW symbols and aborts non-interactive builds,
# so give every one of them an explicit value in the config fragment.
values = {
    "CONFIG_COMPAT": "y",
    # The vendor ARM32 glibc uses the time32 futex syscall even for FUTEX_WAKE.
    "CONFIG_COMPAT_32BIT_TIME": "y",
    "CONFIG_SYSVIPC": "y",
    "CONFIG_KUSER_HELPERS": "y",
    "CONFIG_COMPAT_ALIGNMENT_FIXUPS": "y",
    "CONFIG_ARMV8_DEPRECATED": "n",
    "CONFIG_NETFILTER_XTABLES_COMPAT": "y",
    "CONFIG_ARCH_MMAP_RND_COMPAT_BITS": "11",
}

def render(symbol, value):
    if value == "n":
        return f"# {symbol} is not set"
    return f"{symbol}={value}"

lines = [line for line in lines if not any(
    re.match(rf"^(?:{symbol}=|# {symbol} is not set$)", line)
    for symbol in values
)]
lines.extend(render(symbol, value) for symbol, value in sorted(values.items()))
path.write_text("\n".join(lines) + "\n")
PY
