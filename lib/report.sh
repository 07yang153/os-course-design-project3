#!/usr/bin/env bash
# lib/report.sh —— 报表模块：CSV / HTML / 异常清单 / 屏幕摘要

# fmt_pct <分子> <分母>：百分比保留两位小数
fmt_pct() {
    LC_ALL=C awk -v c="$1" -v t="$2" 'BEGIN {
        if (t == 0) { print "0.00%"; exit }
        printf "%.2f%%\n", c * 100 / t
    }'
}

# avg_size：平均响应大小
avg_size() {
    LC_ALL=C awk -v b="$TOTAL_BYTES" -v t="$TOTAL" 'BEGIN {
        if (t == 0) { print 0; exit }
        printf "%.0f\n", b / t
    }'
}

# render_csv <输出文件>：dimension,item,count,percent
render_csv() {
    local out=$1
    local c k
    {
        printf 'dimension,item,count,percent\n'
        if dim_on ip; then
            while IFS=$'\t' read -r c k; do
                printf 'top_ip,%s,%s,%s\n' "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
            done < "$TMP_DIR/top_ip.tsv"
        fi
        if dim_on url; then
            while IFS=$'\t' read -r c k; do
                printf 'top_url,%s,%s,%s\n' "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
            done < "$TMP_DIR/top_url.tsv"
        fi
        if dim_on status; then
            while IFS=$'\t' read -r c k; do
                printf 'status,%s,%s,%s\n' "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
            done < "$TMP_DIR/status.tsv"
        fi
        if dim_on time; then
            while IFS=$'\t' read -r c k; do
                printf 'hour,%s:00,%s,%s\n' "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
            done < "$TMP_DIR/hour.tsv"
        fi
        printf 'summary,total_lines,%s,-\n' "$TOTAL"
        printf 'summary,bad_lines,%s,-\n' "$BAD_LINES"
        printf 'summary,unique_ip,%s,-\n' "${#IP_CNT[@]}"
        printf 'summary,unique_url,%s,-\n' "${#URL_CNT[@]}"
        printf 'summary,total_bytes,%s,-\n' "$TOTAL_BYTES"
    } > "$out"
}

# html_rows <TSV>：把 "计数\t键" 渲染成 <tr>，行号自增
ROW_NO=0
html_rows() {
    local c k
    while IFS=$'\t' read -r c k; do
        ROW_NO=$(( ROW_NO + 1 ))
        printf '      <tr><td>%d</td><td>%s</td><td>%s</td><td>%s</td></tr>\n' \
            "$ROW_NO" "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
    done < "$1"
}

# render_html <输出文件>
render_html() {
    local out=$1
    local gen_time
    gen_time=$(date '+%Y-%m-%d %H:%M:%S')

    {
        cat <<HTML
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>Web 日志分析报表</title>
<style>
  body  { font-family: "Microsoft YaHei", Arial, sans-serif; margin: 32px auto; max-width: 900px; color: #222; }
  h1    { border-bottom: 3px solid #0969da; padding-bottom: 8px; }
  h2    { margin-top: 36px; color: #0969da; }
  .meta { color: #666; font-size: 14px; }
  table { border-collapse: collapse; width: 100%; margin-top: 12px; }
  th, td { border: 1px solid #d0d7de; padding: 6px 10px; text-align: left; font-size: 14px; }
  th    { background: #f0f6fc; }
  tr:nth-child(even) td { background: #fafbfc; }
  .tip  { color: #666; font-size: 13px; margin-top: 8px; }
</style>
</head>
<body>
<h1>Web 日志分析报表</h1>
<p class="meta">日志文件：${INPUT} ｜ 生成时间：${gen_time} ｜ 统计维度：${DIM} ｜ TOP N：${TOP_N}</p>

<h2>一、概览</h2>
<table>
  <tr><th>指标</th><th>数值</th></tr>
  <tr><td>有效日志行数</td><td>${TOTAL}</td></tr>
  <tr><td>无法解析行数</td><td>${BAD_LINES}</td></tr>
  <tr><td>独立 IP 数 (UV)</td><td>${#IP_CNT[@]}</td></tr>
  <tr><td>独立 URL 数</td><td>${#URL_CNT[@]}</td></tr>
  <tr><td>响应字节合计</td><td>${TOTAL_BYTES}</td></tr>
  <tr><td>平均响应大小</td><td>$(avg_size)</td></tr>
</table>
HTML

        if dim_on ip; then
            ROW_NO=0
            printf '\n<h2>二、TOP %s IP（按请求数）</h2>\n<table>\n' "$TOP_N"
            printf '  <tr><th>#</th><th>IP</th><th>请求数</th><th>占比</th></tr>\n'
            html_rows "$TMP_DIR/top_ip.tsv"
            printf '</table>\n'
        fi

        if dim_on url; then
            ROW_NO=0
            printf '\n<h2>三、TOP %s URL（按请求数）</h2>\n<table>\n' "$TOP_N"
            printf '  <tr><th>#</th><th>URL</th><th>请求数</th><th>占比</th></tr>\n'
            html_rows "$TMP_DIR/top_url.tsv"
            printf '</table>\n'
        fi

        if dim_on status; then
            printf '\n<h2>四、状态码分布</h2>\n<table>\n'
            printf '  <tr><th>状态码</th><th>次数</th><th>占比</th></tr>\n'
            local c k
            while IFS=$'\t' read -r c k; do
                printf '  <tr><td>%s</td><td>%s</td><td>%s</td></tr>\n' "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
            done < "$TMP_DIR/status.tsv"
            printf '</table>\n'
            printf '<p class="tip">状态码首位含义：2=成功，3=重定向，4=客户端错误，5=服务端错误。</p>\n'
            printf '\n<h2>五、状态码大类分布</h2>\n<table>\n'
            printf '  <tr><th>类别</th><th>次数</th><th>占比</th></tr>\n'
            local cls
            for cls in 2 3 4 5; do
                printf '  <tr><td>%sxx</td><td>%s</td><td>%s</td></tr>\n' \
                    "$cls" "${CLS_CNT[$cls]:-0}" "$(fmt_pct "${CLS_CNT[$cls]:-0}" "$TOTAL")"
            done
            printf '</table>\n'
        fi

        if dim_on time; then
            printf '\n<h2>六、按小时请求量分布</h2>\n<table>\n'
            printf '  <tr><th>小时</th><th>请求数</th><th>占比</th></tr>\n'
            local c k
            while IFS=$'\t' read -r c k; do
                printf '  <tr><td>%s:00</td><td>%s</td><td>%s</td></tr>\n' "$k" "$c" "$(fmt_pct "$c" "$TOTAL")"
            done < "$TMP_DIR/hour.tsv"
            printf '</table>\n'
        fi

        if dim_on anomaly; then
            printf '\n<h2>七、异常 IP 清单</h2>\n<table>\n'
            printf '  <tr><th>IP</th><th>请求数</th><th>4xx/5xx 次数</th><th>错误占比</th></tr>\n'
            local ip req err pct
            while IFS=$'\t' read -r ip req err pct; do
                printf '  <tr><td>%s</td><td>%s</td><td>%s</td><td>%s%%</td></tr>\n' "$ip" "$req" "$err" "$pct"
            done < "$TMP_DIR/anomaly.tsv"
            printf '</table>\n'
            printf '<p class="tip">规则1：请求数 ≥ 100 且 4xx/5xx 占比 ≥ 30%%；规则2（疑似扫描）见 anomaly_ips.txt。</p>\n'
        fi

        printf '\n<p class="meta">—— 本报表由 analyze.sh 自动生成 ——</p>\n</body>\n</html>\n'
    } > "$out"
}

# write_anomaly <输出文件>：异常清单（纯文本，带规则说明）
write_anomaly() {
    local out=$1
    local ip req err pct n url
    {
        printf '# 异常 IP 清单\n'
        printf '# 生成时间: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
        printf '# 规则1（高频错误）: 请求数 >= 100 且 4xx/5xx 占比 >= 30%%\n'
        printf '# 规则2（疑似扫描）: 同一 IP 对同一 URL 返回 404 >= 50 次\n'
        printf '# 格式: 类型 | IP | 请求数 | 4xx5xx数 | 错误占比 | 说明\n'
        printf '\n[规则1: 高频错误 IP]\n'
        while IFS=$'\t' read -r ip req err pct; do
            printf '高频错误 | %s | 请求=%s | 错误=%s | 占比=%s%%\n' "$ip" "$req" "$err" "$pct"
        done < "$TMP_DIR/anomaly.tsv"

        printf '\n[规则2: 疑似扫描行为]\n'
        while IFS=$'\t' read -r ip url n; do
            printf '扫描行为 | %s | 404=%s次 | URL=%s\n' "$ip" "$n" "$url"
        done < "$TMP_DIR/scan.tsv"
    } > "$out"
}

# summary：屏幕摘要
summary() {
    printf '\n========== 分析完成 ==========\n'
    printf '有效日志行 : %s（坏行 %s）\n' "$TOTAL" "$BAD_LINES"
    printf '独立 IP    : %s   独立 URL: %s\n' "${#IP_CNT[@]}" "${#URL_CNT[@]}"
    printf '响应总字节 : %s   平均: %s\n' "$TOTAL_BYTES" "$(avg_size)"
    printf '异常 IP 数 : %s   扫描 URL 组合: %s\n' \
        "$(wc -l < "$TMP_DIR/anomaly.tsv")" "$(wc -l < "$TMP_DIR/scan.tsv")"
    printf '输出目录   : %s\n' "$OUT_DIR"
    printf '  report.csv / report.html / anomaly_ips.txt / run.log\n'
}
