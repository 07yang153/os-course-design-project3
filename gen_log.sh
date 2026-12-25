#!/usr/bin/env bash
# gen_log.sh —— 确定性生成模拟 combined 格式 Web 日志（同参数每次输出完全一致）
# 用法: ./gen_log.sh [-n 行数] [-o 输出文件]
set -euo pipefail

N=60000
OUT="data/access.log"

usage() {
    cat <<'USAGE'
用法: ./gen_log.sh [-n 行数] [-o 输出文件]
  -n  生成行数（默认 60000，需 >= 50000 才满足课设要求）
  -o  输出文件（默认 data/access.log）
USAGE
}

while getopts ":n:o:h" opt; do
    case $opt in
        n) N=$OPTARG ;;
        o) OUT=$OPTARG ;;
        h) usage; exit 0 ;;
        :) echo "选项 -$OPTARG 缺少参数" >&2; exit 2 ;;
        \?) echo "未知选项 -$OPTARG（-h 查看帮助）" >&2; exit 2 ;;
    esac
done

if [[ ! "$N" =~ ^[1-9][0-9]*$ ]]; then
    echo "-n 必须是正整数: $N" >&2
    exit 2
fi

mkdir -p "$(dirname -- "$OUT")"

LC_ALL=C awk -v n="$N" '
BEGIN {
    seed = 20261225                      # 固定种子 -> 结果可复现

    # 正常用户 IP 池 10.0.0.1 ~ 10.0.0.120
    for (i = 1; i <= 120; i++) ip_pool[i] = "10.0.0." i
    # 3 个"恶意"IP：制造异常/扫描行为
    bad_ip[1] = "203.0.113.7"; bad_ip[2] = "198.51.100.23"; bad_ip[3] = "192.0.2.88"

    np = split("/index.html /login /api/login /api/user /api/order /search /static/app.js /static/style.css /about /news /api/logout /favicon.ico", urls, " ")
    ns = split("/admin.php /wp-admin/ /phpmyadmin/ /backup.zip", scans, " ")

    t = mktime("2026 12 22 00 00 00")     # 日志从 2026-12-22 00:00:00 开始
}
function rnd() {                          # Lehmer 伪随机数，落在 (0,1)
    seed = (seed * 16807) % 2147483647
    return seed / 2147483647
}
function ri(a, b) { return a + int(rnd() * (b - a + 1)) }

END {
    for (i = 1; i <= n; i++) {
        r = rnd()
        if (r < 0.08) {                   # 8% 流量来自恶意 IP
            ip = bad_ip[ri(1, 3)]
            r2 = rnd()
            if (r2 < 0.45)      { url = scans[ri(1, ns)]; status = 404 }
            else if (r2 < 0.70) { url = urls[ri(1, np)];  status = 404 }
            else if (r2 < 0.88) { url = urls[ri(1, np)];  status = 401 }
            else                { url = urls[ri(1, np)];  status = (r2 < 0.94) ? 403 : 500 }
        } else {                          # 正常用户
            ip = ip_pool[ri(1, 120)]
            r2 = rnd()
            if (r2 < 0.80)      status = 200
            else if (r2 < 0.88) status = 304
            else if (r2 < 0.93) status = 404
            else if (r2 < 0.96) status = 401
            else if (r2 < 0.98) status = 403
            else                status = 500
            url = urls[ri(1, np)]
        }

        # 写接口用 POST，其余 GET
        method = (url ~ /api\/(login|order|logout)/ || url ~ /search/) ? "POST" : "GET"
        size = (status == 304) ? 0 : ri(120, 20000)

        t += ri(0, 6)                     # 时间递增 0~6 秒
        printf "%s - - [%s +0800] \"%s %s HTTP/1.1\" %s %s \"-\" \"Mozilla/5.0\"\n", \
               ip, strftime("%d/%b/%Y:%H:%M:%S", t), method, url, status, size
    }
}
' /dev/null > "$OUT"

echo "已生成 $OUT ：$(wc -l < "$OUT") 行" >&2
