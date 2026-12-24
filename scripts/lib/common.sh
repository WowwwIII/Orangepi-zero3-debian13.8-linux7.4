#!/usr/bin/env bash
# 公共函数库：路径解析、日志、断言、阶段状态标记。

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$PROJECT_ROOT/config/build.conf"

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

require_cmd() {
    local c
    for c in "$@"; do
        command -v "$c" >/dev/null 2>&1 || die "缺少命令: $c"
    done
}

require_root() {
    [[ "$(id -u)" -eq 0 ]] || die "需要 root 权限运行"
}

state_mark() {
    mkdir -p "$STATE_DIR"
    printf '%s\n' "$(date -Iseconds)" > "$STATE_DIR/$1.ok"
}

state_require() {
    [[ -f "$STATE_DIR/$1.ok" ]] || die "前置阶段未完成: $1（缺少 $STATE_DIR/$1.ok）"
}
