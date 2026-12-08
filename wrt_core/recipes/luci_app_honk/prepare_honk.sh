#!/usr/bin/env bash

set -euo pipefail

: "${PACKAGE_DIR:?PACKAGE_DIR is required}"
: "${BUILD_DIR:?BUILD_DIR is required}"

die() {
    echo "luci_app_honk: $*" >&2
    exit 1
}

# 构建机到 GitHub/Kitware 的链路会被截断（curl 18/56），因此下载必须续传并在
# 校验失败时重来，否则一次抖动就会让整轮编译从头再来。
fetch_file() {
    local url=$1 out=$2 attempt=1
    while [ "$attempt" -le 6 ]; do
        if curl -fL --retry 3 --retry-all-errors --retry-delay 5 \
            --speed-limit 4096 --speed-time 180 -C - -o "$out" "$url"; then
            return 0
        fi
        echo "luci_app_honk: 下载第 $attempt 次失败: $url" >&2
        attempt=$((attempt + 1))
        sleep 5
    done
    # 服务端可能拒绝 Range，清掉残留后完整重试一次。
    rm -f "$out"
    curl -fL --retry 5 --retry-all-errors --retry-delay 5 -o "$out" "$url"
}

fetch_verified() {
    local url=$1 out=$2 sha=$3 label=$4 round=1
    while [ "$round" -le 3 ]; do
        if fetch_file "$url" "$out" && echo "$sha  $out" | sha256sum -c - >/dev/null 2>&1; then
            return 0
        fi
        echo "luci_app_honk: $label 下载或校验未通过，重新下载" >&2
        rm -f "$out"
        round=$((round + 1))
    done
    return 1
}

for command in awk curl file git jq mktemp sha256sum tar; do
    command -v "$command" >/dev/null 2>&1 || die "required command not found: $command"
done

MAKEFILE="$PACKAGE_DIR/Makefile"
TOOLCHAIN_HELPER="$PACKAGE_DIR/honk_toolchain.sh"
BUILD_SCRIPT="$PACKAGE_DIR/build_honk_core.sh"
[ -f "$MAKEFILE" ] || die "Honk package Makefile not found: $MAKEFILE"
[ -f "$TOOLCHAIN_HELPER" ] || die "Honk toolchain helper is missing"
[ -f "$BUILD_SCRIPT" ] || die "Honk build script is missing"

TOOLCHAIN_ROOT="$BUILD_DIR/staging_dir/host/honk-toolchain"
TOOL_BIN="$TOOLCHAIN_ROOT/bin"
mkdir -p "$TOOL_BIN"

# Resolve the Honk source and linker versions from the imported package.
eval "$(bash "$TOOLCHAIN_HELPER" "$MAKEFILE")"
printf 'luci_app_honk: Honk %s requires Zig %s and bpf-linker %s\n' \
    "$HONK_SRC_VERSION" "$ZIG_VERSION" "$BPF_LINKER_VERSION"

# Upstream's setup-zig interprets latest as the latest full release. Resolve it
# through Zig's index, which also supplies the correct archive name and checksum.
ZIG_INDEX=$(curl -fsSL --retry 5 --retry-all-errors --retry-delay 5 https://ziglang.org/download/index.json) || die "failed to download Zig release index"
if [ "$ZIG_VERSION" = latest ]; then
    ZIG_RESOLVED_VERSION=$(printf '%s\n' "$ZIG_INDEX" | jq -er '[keys[] | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$")) | {version: ., parts: (split(".") | map(tonumber))}] | sort_by(.parts) | last | .version') \
        || die "failed to resolve latest Zig release"
else
    ZIG_RESOLVED_VERSION="$ZIG_VERSION"
fi
ZIG_URL=$(printf '%s\n' "$ZIG_INDEX" | jq -er --arg version "$ZIG_RESOLVED_VERSION" '.[$version]["x86_64-linux"].tarball | strings | select(length > 0)') \
    || die "Zig $ZIG_RESOLVED_VERSION has no x86_64-linux archive"
ZIG_SHA256=$(printf '%s\n' "$ZIG_INDEX" | jq -er --arg version "$ZIG_RESOLVED_VERSION" '.[$version]["x86_64-linux"].shasum | strings | select(test("^[0-9a-f]{64}$"))') \
    || die "Zig $ZIG_RESOLVED_VERSION has no valid checksum"
echo "luci_app_honk: resolved Zig $ZIG_VERSION to $ZIG_RESOLVED_VERSION"

if [ ! -x "$TOOL_BIN/zig" ] || [ "$("$TOOL_BIN/zig" version 2>/dev/null || true)" != "$ZIG_RESOLVED_VERSION" ]; then
    ZIG_ARCHIVE="$TOOLCHAIN_ROOT/zig-${ZIG_RESOLVED_VERSION}-x86_64-linux.tar.xz"
    fetch_verified "$ZIG_URL" "$ZIG_ARCHIVE" "$ZIG_SHA256" "Zig $ZIG_RESOLVED_VERSION" \
        || die "failed to download Zig $ZIG_RESOLVED_VERSION"
    ZIG_DIR="$TOOLCHAIN_ROOT/zig-${ZIG_RESOLVED_VERSION}"
    rm -rf "$ZIG_DIR"
    mkdir -p "$ZIG_DIR"
    tar -xJf "$ZIG_ARCHIVE" -C "$ZIG_DIR" --strip-components=1
    ln -sfn "$ZIG_DIR/zig" "$TOOL_BIN/zig"
fi

# Rustup is provisioned by the build container; make its cargo bin available to
# the upstream script and build process without relying on a parent-shell PATH.
if [ -f "${HOME:-}/.cargo/env" ]; then
    # shellcheck disable=SC1090
    . "$HOME/.cargo/env"
fi
export PATH="$TOOL_BIN:${CARGO_HOME:-${HOME:-}/.cargo}/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

# Honk's CI build requires bindgen, clang/LLVM and zstd development tools.
# The base OpenWrt container already carries most of these, so install only
# missing host packages when apt and sudo are available.
# 容器里 LLVM 是版本化的（clang-18/llvm-18），直接 apt install clang llvm 会在
# bullseye 上拉一整套 LLVM 11 并把 /usr/bin/clang 换成 11，反过来影响内核 BPF
# 工具链，所以先把版本化路径接进 $TOOL_BIN，再决定要装什么。
if ! command -v llvm-config >/dev/null 2>&1; then
    for llvm_bin in /usr/lib/llvm-*/bin; do
        if [ -x "$llvm_bin/llvm-config" ]; then
            ln -sfn "$llvm_bin/llvm-config" "$TOOL_BIN/llvm-config"
            echo "luci_app_honk: 使用 $llvm_bin 的 llvm-config"
            break
        fi
    done
fi

LDCONFIG=$(command -v ldconfig || echo /sbin/ldconfig)

missing=()
for command in clang llvm-config cmake pkg-config zstd file; do
    command -v "$command" >/dev/null 2>&1 || missing+=("$command")
done
if ! "$LDCONFIG" -p 2>/dev/null | grep -q 'libclang-'; then
    missing+=(libclang)
fi
if ! pkg-config --exists libbpf; then
    missing+=(libbpf-dev)
fi
if [ "${#missing[@]}" -gt 0 ]; then
    command -v apt-get >/dev/null 2>&1 || die "missing build dependencies (${missing[*]}) and apt-get is unavailable"
    if [ "$(id -u)" -eq 0 ]; then
        APT=(apt-get)
    elif command -v sudo >/dev/null 2>&1; then
        APT=(sudo apt-get)
    else
        die "missing build dependencies (${missing[*]}); install them on the build host"
    fi
    LLVM_PKGS=(clang llvm)
    if command -v clang-18 >/dev/null 2>&1 && ! "$LDCONFIG" -p 2>/dev/null | grep -q 'libclang-18'; then
        LLVM_PKGS=(llvm-18 libclang-18-dev)
    fi
    "${APT[@]}" update
    if ! "${APT[@]}" install -y "${LLVM_PKGS[@]}" cmake pkg-config zstd file libbpf-dev; then
        echo "luci_app_honk: ${LLVM_PKGS[*]} 安装失败，回退到通用 clang/llvm" >&2
        "${APT[@]}" install -y clang llvm cmake pkg-config zstd file libclang-dev libbpf-dev
    fi
fi

# boring-sys requires CMake 3.22+, while the Debian build container can ship
# an older system CMake. Keep a verified, self-contained CMake beside Zig so
# the imported package Makefile can use it through the injected toolchain PATH.
CMAKE_VERSION=3.31.8
CMAKE_SHA256=630615d8e98ac33eba7fbe472626dff5c899c85af3c024585ae109166a6909d0
CMAKE_DIR="$TOOLCHAIN_ROOT/cmake-$CMAKE_VERSION-linux-x86_64"
if [ ! -x "$TOOL_BIN/cmake" ] || [ "$("$TOOL_BIN/cmake" --version 2>/dev/null | awk 'NR == 1 { print $3 }')" != "$CMAKE_VERSION" ]; then
    CMAKE_ARCHIVE="$TOOLCHAIN_ROOT/cmake-$CMAKE_VERSION-linux-x86_64.tar.gz"
    fetch_verified \
        "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-x86_64.tar.gz" \
        "$CMAKE_ARCHIVE" "$CMAKE_SHA256" "CMake $CMAKE_VERSION" \
        || die "failed to download CMake $CMAKE_VERSION"
    rm -rf "$CMAKE_DIR"
    mkdir -p "$CMAKE_DIR"
    tar -xzf "$CMAKE_ARCHIVE" -C "$CMAKE_DIR" --strip-components=1
    ln -sfn "$CMAKE_DIR/bin/cmake" "$TOOL_BIN/cmake"
fi
"$TOOL_BIN/cmake" --version | awk -v expected="$CMAKE_VERSION" 'NR == 1 && $3 == expected { found = 1 } END { exit !found }' \
    || die "CMake $CMAKE_VERSION is not available from $TOOL_BIN"

if [ ! -f "$TOOL_BIN/.bpf-linker-${BPF_LINKER_VERSION}.installed" ]; then
    BPF_ARCHIVE="$TOOLCHAIN_ROOT/bpf-linker-${BPF_LINKER_VERSION}.tar.zst"
    fetch_verified \
        "https://github.com/aya-rs/bpf-linker/releases/download/v${BPF_LINKER_VERSION}/bpf-linker-x86_64-unknown-linux-musl.tar.zst" \
        "$BPF_ARCHIVE" "$BPF_LINKER_SHA256" "bpf-linker $BPF_LINKER_VERSION" \
        || die "failed to download bpf-linker $BPF_LINKER_VERSION"
    rm -f "$TOOL_BIN/bpf-linker"
    zstd -dc "$BPF_ARCHIVE" | tar -xf - -C "$TOOL_BIN"
    [ -x "$TOOL_BIN/bpf-linker" ] || die "bpf-linker archive did not contain executable"
    touch "$TOOL_BIN/.bpf-linker-${BPF_LINKER_VERSION}.installed"
fi

for command in cargo rustup; do
    command -v "$command" >/dev/null 2>&1 || die "required Rust command not found: $command"
done

# pre_defconfig runs before OpenWrt's make defconfig, so ARCH is not yet
# available here. Inject the toolchain PATH into the package's Build/Compile
# command; there, OpenWrt supplies the resolved architecture to the upstream
# build script.
if ! grep -Fq 'CMAKE="$(STAGING_DIR_HOST)/honk-toolchain/bin/cmake"' "$MAKEFILE"; then
    if grep -Fq 'PATH="$(STAGING_DIR_HOST)/honk-toolchain/bin:$(PATH)"' "$MAKEFILE"; then
        sed -i 's|PATH="$(STAGING_DIR_HOST)/honk-toolchain/bin:$(PATH)"|CMAKE="$(STAGING_DIR_HOST)/honk-toolchain/bin/cmake" PATH="$(STAGING_DIR_HOST)/honk-toolchain/bin:$(PATH)"|' "$MAKEFILE"
    else
        grep -Fq '"$(CURDIR)/build_honk_core.sh"' "$MAKEFILE" || die "unexpected Honk Build/Compile command in $MAKEFILE"
        sed -i 's|"$(CURDIR)/build_honk_core.sh"|CMAKE="$(STAGING_DIR_HOST)/honk-toolchain/bin/cmake" PATH="$(STAGING_DIR_HOST)/honk-toolchain/bin:$(PATH)" "$(CURDIR)/build_honk_core.sh"|' "$MAKEFILE"
    fi
fi

echo "luci_app_honk: prepared Honk toolchain; core will build with OpenWrt ARCH"
