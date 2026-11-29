#!/usr/bin/env bash

set -e

# 定位 wrt_core，兼容仓库根目录或上级目录调用。
if [ -d "wrt_core" ]; then
    WRT_CORE_PATH="wrt_core"
elif [ -d "../wrt_core" ]; then
    WRT_CORE_PATH="../wrt_core"
else
    echo "Error: wrt_core directory not found!"
    exit 1
fi

BASE_PATH=$(cd "$WRT_CORE_PATH" && pwd)

REPO_ROOT=$(cd "$BASE_PATH/.." && pwd)

Dev=$1
Build_Mod=$2

SUPPORTED_DEVS=()

# 只有 compilecfg 与 deconfig 同名成对存在的设备才可构建。
collect_supported_devs() {
    local ini_file
    local dev_key
    local IFS

    SUPPORTED_DEVS=()

    for ini_file in "$BASE_PATH"/compilecfg/*.ini; do
        [[ -f "$ini_file" ]] || continue

        dev_key=$(basename "$ini_file" .ini)
        if [[ -f "$BASE_PATH/deconfig/$dev_key.config" ]]; then
            SUPPORTED_DEVS+=("$dev_key")
        fi
    done

    if [[ ${#SUPPORTED_DEVS[@]} -eq 0 ]]; then
        return
    fi

    IFS=$'\n' SUPPORTED_DEVS=($(printf '%s\n' "${SUPPORTED_DEVS[@]}" | LC_ALL=C sort))
}

print_usage() {
    echo "Usage: $0 <device> [debug|container|container_debug|container_resume|recipe_preview|recipe_config|config_preview]"
    echo "       ./start.sh"
}

print_supported_devs() {
    local index

    echo "Supported devices:"
    for ((index = 0; index < ${#SUPPORTED_DEVS[@]}; index++)); do
        printf "  %d) %s\n" "$((index + 1))" "${SUPPORTED_DEVS[index]}"
    done
}

prompt_select_dev() {
    local input
    local selected_index

    while true; do
        print_supported_devs
        printf "Select device by number (q to quit): "

        if ! read -r input; then
            echo
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*[qQ][[:space:]]*$ ]]; then
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*([0-9]+)[[:space:]]*$ ]]; then
            selected_index=${BASH_REMATCH[1]}
            if ((selected_index >= 1 && selected_index <= ${#SUPPORTED_DEVS[@]})); then
                Dev=${SUPPORTED_DEVS[selected_index - 1]}
                return
            fi
        fi

        echo "Invalid selection. Please enter a number between 1 and ${#SUPPORTED_DEVS[@]}."
    done
}

prompt_select_build_mode() {
    local input

    while true; do
        echo "Build mode:"
        echo "  1) normal"
        echo "  2) debug"
        echo "  3) container"
        echo "  4) container_debug"
        echo "  5) container_resume"
        echo "  6) recipe_config"
        echo "  7) recipe_preview"
        echo "  8) config_preview"
        printf "Select build mode (1-8, q to quit): "

        if ! read -r input; then
            echo
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*[qQ][[:space:]]*$ ]]; then
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*1[[:space:]]*$ ]]; then
            Build_Mod=""
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*2[[:space:]]*$ ]]; then
            Build_Mod="debug"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*3[[:space:]]*$ ]]; then
            Build_Mod="container"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*4[[:space:]]*$ ]]; then
            Build_Mod="container_debug"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*5[[:space:]]*$ ]]; then
            Build_Mod="container_resume"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*6[[:space:]]*$ ]]; then
            Build_Mod="recipe_config"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*7[[:space:]]*$ ]]; then
            Build_Mod="recipe_preview"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*8[[:space:]]*$ ]]; then
            Build_Mod="config_preview"
            return
        fi

        echo "Invalid selection. Please enter a number between 1 and 8."
    done
}

is_interactive_terminal() {
    [[ -t 0 && -t 1 ]]
}

validate_build_mode() {
    case "$Build_Mod" in
        ""|debug|container|container_debug|container_resume|recipe_preview|recipe_config|config_preview)
            return 0
            ;;
        *)
            echo "Error: unsupported build mode: $Build_Mod" >&2
            print_usage >&2
            exit 1
            ;;
    esac
}

if [[ $# -eq 0 ]]; then
    collect_supported_devs

    if [[ ${#SUPPORTED_DEVS[@]} -eq 0 ]]; then
        echo "Error: no supported devices found."
        exit 1
    fi

    if ! is_interactive_terminal; then
        print_usage
        print_supported_devs
        exit 1
    fi

    prompt_select_dev

    if [[ -z $Build_Mod ]]; then
        prompt_select_build_mode
    fi
fi

CONFIG_FILE="$BASE_PATH/deconfig/$Dev.config"
INI_FILE="$BASE_PATH/compilecfg/$Dev.ini"


if [[ ! -f $INI_FILE ]]; then
    echo "INI file not found: $INI_FILE"
    exit 1
fi

validate_build_mode

read_ini_by_key() {
    local key=$1
    awk -F"=" -v key="$key" '$1 == key {print $2}' "$INI_FILE"
}

read_ini_by_key_from_file() {
    local file=$1
    local key=$2
    awk -F"=" -v key="$key" '$1 == key {print $2}' "$file"
}


resolve_config_file() {
    local base_config
    base_config=$(read_ini_by_key "BASE_CONFIG")

    if [[ -n "$base_config" ]]; then
        if [[ "$base_config" = /* ]]; then
            CONFIG_FILE="$base_config"
        else
            CONFIG_FILE="$BASE_PATH/$base_config"
        fi
    fi
}

resolve_config_file
if [[ ! -f $CONFIG_FILE ]]; then
    echo "Config not found: $CONFIG_FILE"
    exit 1
fi

append_config_fragment() {
    local fragment=$1
    local fragment_path

    if [[ "$fragment" = /* ]]; then
        fragment_path="$fragment"
    else
        fragment_path="$BASE_PATH/$fragment"
    fi

    if [[ ! -f "$fragment_path" ]]; then
        echo "Config fragment not found: $fragment_path" >&2
        exit 1
    fi

    cat "$fragment_path" >> "$BASE_PATH/../$BUILD_DIR/.config"
}

apply_target_config_fragments() {
    local fragments
    local old_ifs
    local fragment

    fragments=$(read_ini_by_key "CONFIG_FRAGMENTS")
    [[ -n "$fragments" ]] || return 0

    old_ifs="$IFS"
    IFS=','
    for fragment in $fragments; do
        fragment="${fragment#${fragment%%[![:space:]]*}}"
        fragment="${fragment%${fragment##*[![:space:]]}}"
        [[ -n "$fragment" ]] || continue
        append_config_fragment "$fragment"
    done
    IFS="$old_ifs"
}

run_build_recipe_phase() {
    local phase=$1
    BASE_PATH="$BASE_PATH" source "$BASE_PATH/recipe.sh"
    recipe_init "$Dev" "$INI_FILE" "$BASE_PATH/../$BUILD_DIR" "$REPO_URL" "$REPO_BRANCH" "$BASE_PATH"
    recipe_run_phase "$phase"
}
CONFIG_FRAGMENT_DIR="$BASE_PATH/deconfig/fragments"
DEFAULT_CONFIG_FRAGMENTS=()
ADD_CONFIG_FRAGMENT_LIST=()
REMOVE_CONFIG_FRAGMENT_LIST=()
EFFECTIVE_CONFIG_FRAGMENTS=()

parse_fragment_csv() {
    local csv=$1
    local output_array=$2
    local item
    local -n target_array="$output_array"

    target_array=()
    csv=${csv//[[:space:]]/}
    [[ -n $csv ]] || return 0

    IFS=',' read -r -a target_array <<< "$csv"
    for item in "${target_array[@]}"; do
        if [[ -z $item ]]; then
            echo "Error: empty config fragment name in '$csv'." >&2
            exit 1
        fi

        if [[ ! $item =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
            echo "Error: invalid config fragment name '$item'." >&2
            exit 1
        fi
    done
}

fragment_in_list() {
    local fragment=$1
    shift
    local item

    for item in "$@"; do
        [[ $item == "$fragment" ]] && return 0
    done

    return 1
}

append_unique_fragment() {
    local fragment=$1
    local output_array=$2
    local -n target_array="$output_array"

    fragment_in_list "$fragment" "${target_array[@]}" && return 0
    target_array+=("$fragment")
}

validate_enable_fragment() {
    local fragment=$1
    local fragment_path="$CONFIG_FRAGMENT_DIR/$fragment.config"

    if [[ ! -f $fragment_path ]]; then
        echo "Error: config fragment not found: $fragment_path" >&2
        exit 1
    fi
}

join_fragments() {
    local IFS=','
    echo "$*"
}

resolve_config_fragments() {
    local fragment
    local candidate_fragments=()

    parse_fragment_csv "$(read_ini_by_key "CONFIG_FRAGMENTS")" DEFAULT_CONFIG_FRAGMENTS
    parse_fragment_csv "${ADD_CONFIG_FRAGMENTS:-}" ADD_CONFIG_FRAGMENT_LIST
    parse_fragment_csv "${REMOVE_CONFIG_FRAGMENTS:-}" REMOVE_CONFIG_FRAGMENT_LIST

    for fragment in "${DEFAULT_CONFIG_FRAGMENTS[@]}" "${ADD_CONFIG_FRAGMENT_LIST[@]}" "${REMOVE_CONFIG_FRAGMENT_LIST[@]}"; do
        validate_enable_fragment "$fragment"
    done

    for fragment in "${DEFAULT_CONFIG_FRAGMENTS[@]}" "${ADD_CONFIG_FRAGMENT_LIST[@]}"; do
        append_unique_fragment "$fragment" candidate_fragments
    done

    EFFECTIVE_CONFIG_FRAGMENTS=()
    for fragment in "${candidate_fragments[@]}"; do
        if ! fragment_in_list "$fragment" "${REMOVE_CONFIG_FRAGMENT_LIST[@]}"; then
            EFFECTIVE_CONFIG_FRAGMENTS+=("$fragment")
        fi
    done

    for fragment in "${REMOVE_CONFIG_FRAGMENT_LIST[@]}"; do
        if [[ $fragment == "nss" ]]; then
            echo "Warning: removing platform fragment 'nss' is high risk." >&2
        fi
    done
}

print_config_fragment_summary() {
    echo "Config fragments:"
    echo "  Device: $Dev"
    echo "  Default fragments: $(join_fragments "${DEFAULT_CONFIG_FRAGMENTS[@]}")"
    echo "  Add fragments: $(join_fragments "${ADD_CONFIG_FRAGMENT_LIST[@]}")"
    echo "  Remove fragments: $(join_fragments "${REMOVE_CONFIG_FRAGMENT_LIST[@]}")"
    echo "  Effective fragments: $(join_fragments "${EFFECTIVE_CONFIG_FRAGMENTS[@]}")"
}

print_config_preview() {
    print_config_fragment_summary
    echo "Config assembly order:"
    echo "  1) $CONFIG_FILE"
    echo "  2) $BASE_PATH/deconfig/compile_base.config"

    local order=3
    local fragment
    for fragment in "${EFFECTIVE_CONFIG_FRAGMENTS[@]}"; do
        echo "  $order) $CONFIG_FRAGMENT_DIR/$fragment.config"
        order=$((order + 1))
    done

}

prepare_container_image() {
    local base_image=$1
    local image_name=$2
    local container_tmp_Dockerfile
    local container_default_user
    local container_home

    container_tmp_Dockerfile=$(mktemp Dockerfile.XXXXXX)

    cleanup_container_dockerfile() {
        rm -f "$container_tmp_Dockerfile"
    }

    trap cleanup_container_dockerfile RETURN

    docker pull "$base_image"
    container_default_user=$(docker run --rm "$base_image" whoami)
    container_home=$(docker run --rm "$base_image" sh -c 'printf %s "$HOME"')
    if [[ "$container_home" != /* || "$container_home" == / || "$container_home" == *[[:space:]:]* ]]; then
        echo "Invalid container HOME: $container_home" >&2
        return 1
    fi
    cat > "$container_tmp_Dockerfile" <<EOF
FROM $base_image
USER root
RUN apt-get update && apt-get install -y sudo git jq build-essential cmake g++ bison flex dwarves libbpf-dev libdw-dev libelf-dev libncurses5-dev python3-distutils zlib1g-dev python3 pkg-config libssl-dev cpio u-boot-tools kmod && \
    git clone --depth 1 --branch v1.31 https://github.com/acmel/dwarves.git /tmp/dwarves && \
    cmake -S /tmp/dwarves -B /tmp/dwarves/build -DCMAKE_BUILD_TYPE=Release && \
    cmake --build /tmp/dwarves/build -j2 && \
    cmake --install /tmp/dwarves/build && \
    ldconfig && \
    rm -rf /tmp/dwarves && \
    ln -sf clang-18 /usr/bin/clang && \
    ln -sf clang++-18 /usr/bin/clang++ && \
    ln -sf llc-18 /usr/bin/llc && \
    ln -sf llvm-dis-18 /usr/bin/llvm-dis && \
    ln -sf opt-18 /usr/bin/opt && \
    ln -sf llvm-strip-18 /usr/bin/llvm-strip
RUN apt-get install -y clang-18 llvm-18 || echo 'WARNING: optional host LLVM unavailable; using upstream BPF toolchain'
USER $container_default_user
ENV HOME=$container_home
ENV CARGO_HOME=$container_home/.cargo
ENV RUSTUP_HOME=$container_home/.rustup
RUN if command -v curl >/dev/null 2>&1 && \
       curl --proto '=https' --tlsv1.2 --connect-timeout 15 --max-time 120 -fsSL https://sh.rustup.rs -o /tmp/wrt-rustup-init.sh && \
       timeout 180 sh /tmp/wrt-rustup-init.sh -y --no-modify-path --default-toolchain none; then \
      echo 'Optional rustup manager installed'; \
    else echo 'WARNING: rustup unavailable; using source Rust'; fi; rm -f /tmp/wrt-rustup-init.sh
ENV PATH=$container_home/.cargo/bin:\$PATH
RUN git config --global pull.rebase false
RUN git config --global advice.detachedHead false
CMD ["bash", "wrt_core/build_container.sh", "$image_name"]
EOF
    docker build -t "$image_name" -f "$container_tmp_Dockerfile" .
}

run_container_build() {
    local container_build_mod=$1
    local build_target_sdk
    local container_name
    local container_home

    build_target_sdk=$(read_ini_by_key "BUILD_TARGET_SDK")

    if [[ -z "$build_target_sdk" ]]; then
        echo "BUILD_TARGET_SDK not specified in $INI_FILE. Using default: openwrt-25.12"
        build_target_sdk="immortalwrt/sdk:openwrt-25.12"
    fi

    container_name="$(echo "$Dev" | tr '[:upper:]' '[:lower:]' | tr '/:' '-_')-build-container"

    prepare_container_image "$build_target_sdk" "$container_name"
    container_home=$(docker image inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$container_name" | sed -n 's/^HOME=//p')
    if [[ "$container_home" != /* || "$container_home" == / || "$container_home" == *[[:space:]:]* ]]; then
        echo "Invalid container HOME: $container_home" >&2
        return 1
    fi
    mkdir -p "$REPO_ROOT/.wrt-host-tools/rustup"
    local docker_opts="-i"
    if is_interactive_terminal; then
        docker_opts="-it"
    fi
    docker run --rm $docker_opts \
        -v "$REPO_ROOT":/build \
        -v "$REPO_ROOT/.wrt-host-tools/rustup:$container_home/.rustup" \
        -w /build \
        -e ADD_CONFIG_FRAGMENTS \
        -e REMOVE_CONFIG_FRAGMENTS \
        -e WRT_HOST_ACCEL \
        -e WRT_HOST_ACCEL_GO \
        -e WRT_HOST_ACCEL_LLVM \
        -e WRT_HOST_ACCEL_RUST \
        -e WRT_HOST_ACCEL_PYTHON \
        -e WRT_HOST_LLVM_ROOT \
        --shm-size=8g \
        --ipc=shareable \
        --ulimit nofile=65535:65535 \
        "$container_name" \
        bash wrt_core/build_container.sh "$Dev" "$container_build_mod"
}

remove_uhttpd_dependency() {
    local config_path="$BASE_PATH/../$BUILD_DIR/.config"
    local luci_makefile_path="$BASE_PATH/../$BUILD_DIR/feeds/luci/collections/luci/Makefile"

    if grep -q "CONFIG_PACKAGE_luci-app-quickfile=y" "$config_path"; then
        if [ -f "$luci_makefile_path" ]; then
            sed -i '/luci-light/d' "$luci_makefile_path"
            echo "Removed uhttpd (luci-light) dependency as luci-app-quickfile (nginx) is enabled."
        fi
    fi
}

if [[ $Build_Mod == "container" ]]; then
    run_container_build ""
    exit 0
fi

if [[ $Build_Mod == "container_debug" ]]; then
    run_container_build "debug"
    exit 0
fi

if [[ $Build_Mod == "container_resume" ]]; then
    run_container_build "resume"
    exit 0
fi

apply_config() {
    local fragment

    \cp -f "$CONFIG_FILE" "$BASE_PATH/../$BUILD_DIR/.config"

    cat "$BASE_PATH/deconfig/compile_base.config" >> "$BASE_PATH/../$BUILD_DIR/.config"

    for fragment in "${EFFECTIVE_CONFIG_FRAGMENTS[@]}"; do
        cat "$CONFIG_FRAGMENT_DIR/$fragment.config" >> "$BASE_PATH/../$BUILD_DIR/.config"
    done

}

# 读取设备元信息，确定上游源码和构建目录。
REPO_URL=$(read_ini_by_key "REPO_URL")
REPO_BRANCH=$(read_ini_by_key "REPO_BRANCH")
REPO_BRANCH=${REPO_BRANCH:-main}
BUILD_DIR=$(read_ini_by_key "BUILD_DIR")
COMMIT_HASH=$(read_ini_by_key "COMMIT_HASH")
COMMIT_HASH=${COMMIT_HASH:-none}

resolve_config_fragments

if [[ $Build_Mod == "config_preview" ]]; then
    print_config_preview
    exit 0
fi

if [[ -d action_build ]]; then
    # GitHub Actions 使用 action_build 作为固定构建目录。
    BUILD_DIR="action_build"
fi
if [[ $Build_Mod == "recipe_preview" || $Build_Mod == "recipe_config" ]]; then
    BASE_PATH="$BASE_PATH" source "$BASE_PATH/recipe.sh"
    recipe_allow_conflicts=0
    if [[ $Build_Mod == "recipe_config" ]]; then
        recipe_allow_conflicts=1
    fi
    recipe_init "$Dev" "$INI_FILE" "$BASE_PATH/../$BUILD_DIR" "$REPO_URL" "$REPO_BRANCH" "$BASE_PATH" "$recipe_allow_conflicts"
    if [[ $Build_Mod == "recipe_config" ]]; then
        BASE_PATH="$BASE_PATH" source "$BASE_PATH/modules/recipe_edit.sh"
        recipe_open_config_cli
    else
        recipe_print_plan
    fi
    exit 0
fi


"$BASE_PATH/update.sh" "$REPO_URL" "$REPO_BRANCH" "$BUILD_DIR" "$COMMIT_HASH" "$Dev" "$INI_FILE"

apply_config
run_build_recipe_phase pre_defconfig
print_config_fragment_summary
remove_uhttpd_dependency

cd "$BASE_PATH/../$BUILD_DIR"
source "$BASE_PATH/modules/host_accel.sh"
host_accel_run prepare "$PWD"
make defconfig
run_build_recipe_phase post_defconfig

if grep -qE "^CONFIG_TARGET_x86_64=y" "$CONFIG_FILE"; then
    DISTFEEDS_PATH="$BASE_PATH/../$BUILD_DIR/package/emortal/default-settings/files/99-distfeeds.conf"
    if [ -d "${DISTFEEDS_PATH%/*}" ] && [ -f "$DISTFEEDS_PATH" ]; then
        sed -i 's/aarch64_cortex-a53/x86_64/g' "$DISTFEEDS_PATH"
    fi
fi
run_build_recipe_phase finalize
host_accel_run finalize "$PWD"
bash "$BASE_PATH/modules/build_timing.sh" "$PWD"

if [[ $Build_Mod == "debug" ]]; then
    exit 0
fi

TARGET_DIR="$BASE_PATH/../$BUILD_DIR/bin/targets"
if [[ -d $TARGET_DIR ]]; then
    find "$TARGET_DIR" -type f \( -name "*.bin" -o -name "*.manifest" -o -name "*.img.gz" -o -name "*.itb" -o -name "*.fip" -o -name "*.ubi" -o -name "*rootfs.tar.gz" -o -name "*.vmdk*" -o -name "*.vhdx*" -o -name "*.qcow2*" \) -exec rm -f {} +
fi

make download -j$(($(nproc) * 2)) || make download -j1 V=s
make -j$(($(nproc) * 2)) || make -j$(($(nproc) + 1)) || make -j1 V=s

if [[ "$BUILD_DIR" == "action_build" ]]; then
    FIRMWARE_DIR="$BASE_PATH/../firmware"
else
    FIRMWARE_DIR="$BASE_PATH/../firmware/$BUILD_DIR"
fi
\rm -rf "$FIRMWARE_DIR"
mkdir -p "$FIRMWARE_DIR"
find "$TARGET_DIR" -type f \( -name "*.bin" -o -name "*.manifest" -o -name "*.img.gz" -o -name "*.itb" -o -name "*.fip" -o -name "*.ubi" -o -name "*rootfs.tar.gz" -o -name "*.vmdk*" -o -name "*.vhdx*" -o -name "*.qcow2*" \) -exec cp -f {} "$FIRMWARE_DIR/" \;
\rm -f "$FIRMWARE_DIR/Packages.manifest" 2>/dev/null
\rm -f "$FIRMWARE_DIR"/mt798*-ram-*.bin 2>/dev/null
# 设备 ini 可设 KEEP_INITRAMFS=1 保留 initramfs 内存启动镜像（如 RAM 引导调试用的设备）。
KEEP_INITRAMFS=$(read_ini_by_key "KEEP_INITRAMFS")
if [[ "$KEEP_INITRAMFS" != "1" ]]; then
    \rm -f "$FIRMWARE_DIR"/*-initramfs-kernel.bin 2>/dev/null
fi
\rm -f "$FIRMWARE_DIR"/*-preloader.bin 2>/dev/null
\rm -f "$FIRMWARE_DIR"/*-bl31-uboot.fip 2>/dev/null
\rm -f "$FIRMWARE_DIR"/*-gpt.bin 2>/dev/null

if [[ "$Dev" == ophub_bdy_g98_* ]]; then
    bash "$BASE_PATH/recipes/bdy_g98/kernel/export.sh" "$BASE_PATH/../$BUILD_DIR" \
        "$FIRMWARE_DIR/immortalwrt-armsr-armv8-generic-rootfs.tar.gz" "$FIRMWARE_DIR/local-kernel"
fi

if [[ -d action_build ]]; then
    make clean
fi
