#!/usr/bin/env bash
# 主机构建容器的镜像准备与启动；与固件内 Docker 修正分离。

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
    cat >"$container_tmp_Dockerfile" <<EOF
FROM $base_image
USER root
RUN apt-get update && apt-get install -y sudo git jq build-essential cmake g++ bison flex dwarves libbpf-dev libdw-dev libelf-dev libncurses5-dev python3-distutils zlib1g-dev python3 pkg-config libssl-dev cpio u-boot-tools kmod && \
    git clone --depth 1 --branch v1.31 https://github.com/acmel/dwarves.git /tmp/dwarves && \
    cmake -S /tmp/dwarves -B /tmp/dwarves/build -DCMAKE_BUILD_TYPE=Release && \
    cmake --build /tmp/dwarves/build -j2 && cmake --install /tmp/dwarves/build && ldconfig && rm -rf /tmp/dwarves && \
    ln -sf clang-18 /usr/bin/clang && ln -sf clang++-18 /usr/bin/clang++ && ln -sf llc-18 /usr/bin/llc && \
    ln -sf llvm-dis-18 /usr/bin/llvm-dis && ln -sf opt-18 /usr/bin/opt && ln -sf llvm-strip-18 /usr/bin/llvm-strip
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
    if is_interactive_terminal; then docker_opts="-it"; fi
    docker run --rm $docker_opts \
        -v "$REPO_ROOT":/build \
        -v "$REPO_ROOT/.wrt-host-tools/rustup:$container_home/.rustup" \
        -w /build \
        -e ADD_CONFIG_FRAGMENTS \
        -e REMOVE_CONFIG_FRAGMENTS \
        -e WRT_HOST_ACCEL -e WRT_HOST_ACCEL_GO -e WRT_HOST_ACCEL_LLVM \
        -e WRT_HOST_ACCEL_RUST -e WRT_HOST_ACCEL_PYTHON -e WRT_HOST_LLVM_ROOT \
        --shm-size=8g \
        --ipc=shareable \
        --ulimit nofile=65535:65535 \
        "$container_name" \
        bash wrt_core/build_container.sh "$Dev" "$container_build_mod"
}
