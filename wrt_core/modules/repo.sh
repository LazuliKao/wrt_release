#!/usr/bin/env bash
# 上游源码拉取、清理和复位。

clone_repo() {
    if [[ ! -d $BUILD_DIR ]]; then
        echo "克隆仓库: $REPO_URL 分支: $REPO_BRANCH"
        if ! git_retry clone --depth 1 -b "$REPO_BRANCH" "$REPO_URL" "$BUILD_DIR"; then
            echo "错误：克隆仓库 $REPO_URL 失败" >&2
            exit 1
        fi
    fi
}


clean_up() {
    if [[ ! -d "$BUILD_DIR" ]]; then
        echo "Build directory $BUILD_DIR does not exist"
        return
    fi
    cd "$BUILD_DIR"
    if [[ -f ".config" ]]; then
        \rm -f ".config"
    fi
    if [[ -d "tmp" ]]; then
        \rm -rf "tmp"
    fi
    if [[ -d "logs" ]]; then
        \rm -rf "logs/*"
    fi
    if [[ -d "feeds" ]]; then
        ./scripts/feeds clean
    fi
    mkdir -p "tmp"
    echo "1" >"tmp/.build"
}

validate_build_repo() {
    local build_root
    local repo_root
    local source_url
    local expected_url
    local orchestrator_root
    build_root=$(cd "$BUILD_DIR" && pwd -P) || return 1
    repo_root=$(git -C "$build_root" rev-parse --show-toplevel) || return 1
    repo_root=$(cd "$repo_root" && pwd -P) || return 1
    orchestrator_root=$(cd "$BASE_PATH/.." && pwd -P) || return 1
    if [[ "$repo_root" != "$build_root" ||
          "$orchestrator_root/" == "$build_root/"* ]]; then
        echo "错误：构建目录不是独立的源码仓库：$BUILD_DIR" >&2
        return 1
    fi
    source_url=$(git -C "$build_root" remote get-url origin) || return 1
    expected_url="${REPO_URL%/}"
    expected_url="${expected_url%.git}"
    source_url="${source_url%/}"
    source_url="${source_url%.git}"
    if [[ "$source_url" != "$expected_url" ]]; then
        echo "错误：构建仓库来源不匹配：实际 $source_url，预期 $expected_url" >&2
        return 1
    fi
}


fetch_branch_ref() {
    # 多个 target 共用 BUILD_DIR 时，仓库可能停在别的分支，只取目标分支引用即可。
    if git show-ref --verify --quiet "refs/tags/$REPO_BRANCH"; then
        return 0
    fi
    echo "正在从 origin 获取 $REPO_BRANCH"
    # 浅克隆仓库补全历史会拖慢数倍，只在已是浅仓库时限制深度。
    if git rev-parse --is-shallow-repository | grep -q true; then
        git_retry fetch --quiet --depth 1 origin "+refs/heads/$REPO_BRANCH:refs/remotes/origin/$REPO_BRANCH" || return 1
    else
        git_retry fetch --quiet origin "+refs/heads/$REPO_BRANCH:refs/remotes/origin/$REPO_BRANCH" || return 1
    fi
}

reset_feeds_conf() (
    validate_build_repo || return 1
    cd "$BUILD_DIR" || return 1
    # 所有源码修正都基于远端分支或指定提交的干净状态。
    # 只 fetch 目标分支再 reset：共用目录里当前分支的上游常是别的 target 分支，
    # 追加 git pull 既会拉错内容，也会触发整仓历史传输而中断。
    fetch_branch_ref || return 1
    if git show-ref --verify --quiet "refs/remotes/origin/$REPO_BRANCH"; then
        git_retry reset --hard "origin/$REPO_BRANCH"
    elif git show-ref --verify --quiet "refs/tags/$REPO_BRANCH"; then
        git_retry reset --hard "refs/tags/$REPO_BRANCH"
    else
        echo "错误：未找到分支或 tag $REPO_BRANCH" >&2
        return 1
    fi
    git_retry clean -f -d
    if [[ $COMMIT_HASH != "none" ]]; then
        git_retry -C "$BUILD_DIR" checkout "$COMMIT_HASH"
    fi
)
