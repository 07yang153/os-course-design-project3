#!/usr/bin/env bash
# lib/stats.sh —— 统计模块
# 流程：parse_log(awk 抽字段成 TSV) -> stats_scan(Bash 关联数组计数) -> 各维度排序/取TOP N

# ---------- 关联数组：维度 -> 计数 ----------
declare -A IP_CNT=()       # IP        -> 请求数
declare -A URL_CNT=()      # URL       -> 请求数
declare -A STATUS_CNT=()   # 状态码    -> 次数
declare -A HOUR_CNT=()     # 小时(00-23) -> 请求数
declare -A CLS_CNT=()      # 状态码首位(2/3/4/5) -> 次数
declare -A ERR_IP_CNT=()   # IP        -> 4xx/5xx 次数（算异常用）

TOTAL=0          # 有效日志行数
TOTAL_BYTES=0    # 响应字节合计
BAD_LINES=0      # 无法解析的行数

# parse_log <日志文件> <TSV输出>
# awk 一次顺序扫描：校验字段 -> 抽出 6 列 TSV
# 输出列：ip  date  hour  url  status  size
parse_log() {
    local logf=$1
    local tsv=$2
    # sed 去掉可能的 Windows 回车符(\r)，再交给 awk 解析
    LC_ALL=C sed 's/\r$//' "$logf" | LC_ALL=C awk '
        function is_ip(s) { return s ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ }
        {
            # 字段数不足 / IP 不合法 / 状态码不是三位数字 => 丢弃（计入坏行）
            if (NF < 10 || !is_ip($1) || $9 !~ /^[0-9][0-9][0-9]$/) next
            split(substr($4, 2), t, ":")        # [22/Dec/2026:10:15:33 -> 22/Dec/2026 , 10 , 15 , 33
            size = ($10 ~ /^[0-9]+$/) ? $10 : 0 # 304 等响应大小可能是 "-"
            printf "%s\t%s\t%s\t%s\t%s\t%s\n", $1, t[1], t[2], $7, $9, size
        }
    ' > "$tsv"
}

# stats_scan <TSV> —— 逐行读取，用关联数组做各维度计数
stats_scan() {
    local tsv=$1
    local ip date hour url status size cls

    while IFS=$'\t' read -r ip date hour url status size; do
        IP_CNT["$ip"]=$(( ${IP_CNT["$ip"]:-0} + 1 ))
        URL_CNT["$url"]=$(( ${URL_CNT["$url"]:-0} + 1 ))
        STATUS_CNT["$status"]=$(( ${STATUS_CNT["$status"]:-0} + 1 ))
        HOUR_CNT["$hour"]=$(( ${HOUR_CNT["$hour"]:-0} + 1 ))

        cls=${status:0:1}
        CLS_CNT["$cls"]=$(( ${CLS_CNT["$cls"]:-0} + 1 ))
        if (( cls >= 4 )); then
            ERR_IP_CNT["$ip"]=$(( ${ERR_IP_CNT["$ip"]:-0} + 1 ))
        fi

        TOTAL=$(( TOTAL + 1 ))
        TOTAL_BYTES=$(( TOTAL_BYTES + size ))
    done < "$tsv"
}

# _write_rank <raw> <out>：对 "计数\t键" 排序并取前 TOP_N 行
_write_rank() {
    local raw=$1
    local out=$2
    LC_ALL=C sort -t $'\t' -k1,1nr -k2,2 "$raw" -o "$raw"
    head -n "$TOP_N" "$raw" > "$out"
}

# ---------- 各维度：生成 "计数\t键" 并排序，输出到 $TMP_DIR ----------
top_ip() {
    local k
    : > "$TMP_DIR/raw_ip.tsv"
    for k in "${!IP_CNT[@]}"; do
        printf '%s\t%s\n' "${IP_CNT[$k]}" "$k" >> "$TMP_DIR/raw_ip.tsv"
    done
    _write_rank "$TMP_DIR/raw_ip.tsv" "$TMP_DIR/top_ip.tsv"
}

top_url() {
    local k
    : > "$TMP_DIR/raw_url.tsv"
    for k in "${!URL_CNT[@]}"; do
        printf '%s\t%s\n' "${URL_CNT[$k]}" "$k" >> "$TMP_DIR/raw_url.tsv"
    done
    _write_rank "$TMP_DIR/raw_url.tsv" "$TMP_DIR/top_url.tsv"
}

status_dist() {
    local k
    : > "$TMP_DIR/raw_status.tsv"
    for k in "${!STATUS_CNT[@]}"; do
        printf '%s\t%s\n' "${STATUS_CNT[$k]}" "$k" >> "$TMP_DIR/raw_status.tsv"
    done
    LC_ALL=C sort -t $'\t' -k2,2 "$TMP_DIR/raw_status.tsv" -o "$TMP_DIR/status.tsv"
}

hour_dist() {
    local k
    : > "$TMP_DIR/raw_hour.tsv"
    for k in "${!HOUR_CNT[@]}"; do
        printf '%s\t%s\n' "${HOUR_CNT[$k]}" "$k" >> "$TMP_DIR/raw_hour.tsv"
    done
    LC_ALL=C sort -t $'\t' -k2,2 "$TMP_DIR/raw_hour.tsv" -o "$TMP_DIR/hour.tsv"
}

# anomaly_ips —— 规则1：请求数 >= 100 且 4xx/5xx 占比 >= 30%
# 输出 $TMP_DIR/anomaly.tsv：ip 请求数 错误数 错误占比%
anomaly_ips() {
    local k n e pct
    : > "$TMP_DIR/anomaly.tsv"
    for k in "${!IP_CNT[@]}"; do
        n=${IP_CNT[$k]}
        e=${ERR_IP_CNT[$k]:-0}
        if (( n >= 100 )); then
            pct=$(( e * 100 / n ))
            if (( pct >= 30 )); then
                printf '%s\t%s\t%s\t%s\n' "$k" "$n" "$e" "$pct" >> "$TMP_DIR/anomaly.tsv"
            fi
        fi
    done
    LC_ALL=C sort -t $'\t' -k4,4nr -k2,2nr "$TMP_DIR/anomaly.tsv" -o "$TMP_DIR/anomaly.tsv"
}

# scan_urls <TSV> —— 规则2：同一 IP 对同一 URL 返回 404 >= 50 次（疑似目录扫描）
# 输出 $TMP_DIR/scan.tsv：ip  url  404次数
scan_urls() {
    local tsv=$1
    LC_ALL=C awk -F'\t' '$5 == 404 { print $1 "\t" $4 }' "$tsv" \
        | LC_ALL=C sort | uniq -c \
        | LC_ALL=C awk '$1 >= 50 { printf "%s\t%s\t%s\n", $2, $3, $1 }' \
        | LC_ALL=C sort -t $'\t' -k3,3nr > "$TMP_DIR/scan.tsv"
}
