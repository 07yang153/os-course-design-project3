#!/usr/bin/env bash
# lib/common.sh —— 公共模块：日志、退出码约定、清理
# 由 analyze.sh source 引入，不单独执行

readonly E_OK=0
readonly E_USAGE=2      # 参数错误
readonly E_NOFILE=3     # 输入文件不存在/不可读
readonly E_EMPTY=4      # 日志里没有一行有效记录

LOG_FILE=""             # 由 analyze.sh 在解析完参数后赋值

# log <级别> <消息...>：同时输出到屏幕(stderr)和 run.log
log() {
    local level=$1
    shift
    local ts
    ts=$(date '+%Y-%m-%d %H:%M:%S')
    local line="[$ts] [$level] $*"
    printf '%s\n' "$line" >&2
    if [[ -n "$LOG_FILE" ]]; then
        printf '%s\n' "$line" >> "$LOG_FILE"
    fi
}

info()  { log INFO  "$@"; }
warn()  { log WARN  "$@"; }

# die <退出码> <消息...>
die() {
    local code=$1
    shift
    log ERROR "$@"
    exit "$code"
}

# cleanup：正常退出时清理临时目录；异常退出时记录退出码
# 挂在 trap cleanup EXIT 上
cleanup() {
    local rc=$?
    if [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR"
    fi
    if (( rc != 0 )); then
        log ERROR "脚本异常退出，退出码=${rc}（详见 run.log）"
    fi
    exit "$rc"
}

# dim_on <维度>：-d 参数开关判断（all 表示全开）
dim_on() {
    [[ "${DIM:-all}" == "all" || "${DIM:-all}" == "$1" ]]
}

# backup_if_exists <文件>：输出文件已存在时先备份成 .bak.时间戳
backup_if_exists() {
    local f=$1
    if [[ -f "$f" ]]; then
        local bak="${f}.bak.$(date '+%Y%m%d_%H%M%S')"
        mv -- "$f" "$bak"
        warn "已存在旧文件，备份为: $bak"
    fi
}
