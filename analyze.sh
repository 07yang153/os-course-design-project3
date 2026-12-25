#!/usr/bin/env bash
# analyze.sh —— 项目三主入口：参数解析 + 流程调度 + 错误处理
# 依赖: lib/common.sh lib/stats.sh lib/report.sh
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/stats.sh
source "$SCRIPT_DIR/lib/stats.sh"
# shellcheck source=lib/report.sh
source "$SCRIPT_DIR/lib/report.sh"

# 默认参数
INPUT=""
OUT_DIR="./output"
TOP_N=10
DIM="all"
VERBOSE=0
TMP_DIR=""

usage() {
    cat <<'USAGE'
用法: ./analyze.sh -f <日志文件> [选项]

必填:
  -f <文件>   输入的 combined 格式 Web 日志

选项:
  -o <目录>   输出目录（默认 ./output）
  -n <数字>   TOP N 的 N（默认 10，必须为正整数）
  -d <维度>   统计维度: all|ip|url|status|time|anomaly（默认 all）
  -v          打印每个生成文件的路径
  -h          显示本帮助

退出码:
  0 成功   2 参数错误   3 输入文件不存在/不可读   4 无有效日志行

示例:
  ./analyze.sh -f data/access.log -o output -n 10
  ./analyze.sh -f data/access.log -d anomaly
USAGE
}

# parse_args "$@"：getopts 解析 + 合法性校验
parse_args() {
    local opt
    # 前置参数：getopts 只认短选项，--help 先手工处理
    if [[ ${1:-} == "--help" ]]; then
        usage
        exit "$E_OK"
    fi
    while getopts ":f:o:n:d:vh" opt; do
        case $opt in
            f) INPUT=$OPTARG ;;
            o) OUT_DIR=$OPTARG ;;
            n) TOP_N=$OPTARG ;;
            d) DIM=$OPTARG ;;
            v) VERBOSE=1 ;;
            h) usage; exit "$E_OK" ;;
            :) die "$E_USAGE" "选项 -$OPTARG 缺少参数值" ;;
            \?) die "$E_USAGE" "未知选项: -$OPTARG（用 -h 查看帮助）" ;;
        esac
    done
    shift $(( OPTIND - 1 ))

    # 多余的位置参数
    if [[ $# -gt 0 ]]; then
        die "$E_USAGE" "多余的参数: $*"
    fi
    # 必填项
    if [[ -z "$INPUT" ]]; then
        usage >&2
        die "$E_USAGE" "必须用 -f 指定日志文件"
    fi
    # 数值校验：TOP_N 必须是正整数
    if [[ ! "$TOP_N" =~ ^[1-9][0-9]*$ ]]; then
        die "$E_USAGE" "-n 必须是正整数，当前值: $TOP_N"
    fi
    # 维度白名单
    case "$DIM" in
        all|ip|url|status|time|anomaly) ;;
        *) die "$E_USAGE" "不支持的统计维度: $DIM（可选 all|ip|url|status|time|anomaly）" ;;
    esac
    # 输出目录不能是已存在的普通文件
    if [[ -e "$OUT_DIR" && ! -d "$OUT_DIR" ]]; then
        die "$E_USAGE" "输出路径已存在且不是目录: $OUT_DIR"
    fi
}

# 输入文件校验：存在 -> 普通文件 -> 可读
validate_input() {
    if [[ ! -e "$INPUT" ]]; then
        die "$E_NOFILE" "输入文件不存在: $INPUT"
    fi
    if [[ ! -f "$INPUT" ]]; then
        die "$E_NOFILE" "输入路径不是普通文件: $INPUT"
    fi
    if [[ ! -r "$INPUT" ]]; then
        die "$E_NOFILE" "输入文件不可读: $INPUT"
    fi
}

main() {
    if [[ $# -eq 0 ]]; then
        usage >&2
        die "$E_USAGE" "缺少参数（用 -h 查看帮助）"
    fi
    parse_args "$@"
    validate_input

    # 用 grep 先粗筛：整个文件至少要有一行像 combined 日志，否则不必继续
    if ! LC_ALL=C grep -qE '^[0-9]{1,3}(\.[0-9]{1,3}){3} ' "$INPUT"; then
        die "$E_EMPTY" "文件中没有任何符合 combined 格式的日志行: $INPUT"
    fi

    local start_ts
    start_ts=$(date +%s)

    mkdir -p "$OUT_DIR"
    LOG_FILE="$OUT_DIR/run.log"

    # 临时目录 + 退出清理（Ctrl+C 也会走 cleanup）
    TMP_DIR=$(mktemp -d)
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    info "===== 开始: $0 $* ====="
    info "输入=$INPUT 输出=$OUT_DIR TOP_N=$TOP_N 维度=$DIM"

    local raw_lines
    raw_lines=$(wc -l < "$INPUT")
    info "原始行数: $raw_lines"

    # 1) awk 解析字段
    local tsv="$TMP_DIR/parsed.tsv"
    parse_log "$INPUT" "$tsv"

    # 2) Bash 关联数组统计
    stats_scan "$tsv"
    BAD_LINES=$(( raw_lines - TOTAL ))
    if (( TOTAL == 0 )); then
        die "$E_EMPTY" "日志中没有可解析的有效行（格式应为 combined 日志）"
    fi
    info "有效行: $TOTAL，坏行: $BAD_LINES"

    # 3) 各维度排序结果
    if dim_on ip; then top_ip; fi
    if dim_on url; then top_url; fi
    if dim_on status; then status_dist; fi
    if dim_on time; then hour_dist; fi
    anomaly_ips
    scan_urls "$tsv"

    # 4) 生成报表（旧文件先备份，支持重复运行）
    backup_if_exists "$OUT_DIR/report.csv"
    backup_if_exists "$OUT_DIR/report.html"
    backup_if_exists "$OUT_DIR/anomaly_ips.txt"

    render_csv  "$OUT_DIR/report.csv"
    render_html "$OUT_DIR/report.html"
    write_anomaly "$OUT_DIR/anomaly_ips.txt"

    if (( VERBOSE )); then
        info "生成: $OUT_DIR/report.csv"
        info "生成: $OUT_DIR/report.html"
        info "生成: $OUT_DIR/anomaly_ips.txt"
        info "日志: $OUT_DIR/run.log"
    fi

    local cost
    cost=$(( $(date +%s) - start_ts ))
    summary
    info "===== 结束: 耗时 ${cost}s ====="
}

main "$@"
