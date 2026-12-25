# 项目三：基于 Shell 脚本的文本日志分析与报表生成实践

## 目录结构

```
project3/
├── analyze.sh            主入口：参数解析 + 流程调度 + 错误处理
├── gen_log.sh            生成 60000 行模拟 Web 日志（确定性，可复现）
├── lib/
│   ├── common.sh         公共模块：日志函数、退出码、cleanup、backup
│   ├── stats.sh          统计模块：awk 解析 -> 关联数组计数 -> 排序/异常判定
│   └── report.sh         报表模块：CSV / HTML / 异常清单 / 屏幕摘要
├── data/
│   └── access.log        输入数据：60000 行 combined 格式 Web 日志
├── output/               运行后生成
│   ├── report.csv        统计报表（CSV）
│   ├── report.html       统计报表（HTML）
│   ├── anomaly_ips.txt   异常 IP 清单
│   └── run.log           运行日志
└── docs/
    └── test_report.md    测试报告
```

## 快速开始

```bash
cd ~/project3
chmod +x analyze.sh gen_log.sh
./analyze.sh -f data/access.log -o output -n 10 -v
```

## 命令行

```
./analyze.sh -f <日志文件> [-o 输出目录] [-n TOPN] [-d 维度] [-v] [-h]

  -f  输入日志文件（必填）
  -o  输出目录（默认 ./output）
  -n  TOP N 的 N（默认 10，正整数）
  -d  统计维度: all|ip|url|status|time|anomaly（默认 all）
  -v  打印生成的文件路径
  -h  帮助
```

退出码：`0` 成功 ｜ `2` 参数错误 ｜ `3` 输入文件不存在/不可读 ｜ `4` 无有效日志行

## 日志格式（combined，空格分列）

```
10.0.0.12 - - [22/Dec/2026:10:15:33 +0800] "GET /index.html HTTP/1.1" 200 5123 "-" "Mozilla/5.0"
$1=IP  $4=时间  $6=方法  $7=URL  $8=协议  $9=状态码  $10=响应大小
```

`$4` 去掉开头 `[` 后按 `:` 分割：`[1]`=日期，`[2]`=小时。

## 数据流

```
access.log
   │  awk parse_log：校验 + 抽 6 列 -> TSV(ip date hour url status size)
   ▼
stats_scan：Bash while read + 关联数组
   IP_CNT / URL_CNT / STATUS_CNT / HOUR_CNT / CLS_CNT / ERR_IP_CNT
   ▼
top_ip / top_url / status_dist / hour_dist / anomaly_ips / scan_urls
   ▼
report.csv / report.html / anomaly_ips.txt / run.log
```

## 异常判定规则

- 规则 1（高频错误）：请求数 ≥ 100 且 4xx/5xx 占比 ≥ 30%
- 规则 2（疑似扫描）：同一 IP 对同一 URL 返回 404 ≥ 50 次

## 关键实现点

| 要求 | 用在哪里 |
|---|---|
| `set -euo pipefail` | analyze.sh、gen_log.sh 开头 |
| `getopts` 参数解析 | analyze.sh `parse_args` |
| `if/case/for/while` | 参数校验、维度分发、读 TSV、24 小时循环 |
| 函数 + 局部变量 | 每个模块全部函数都用 `local` |
| 关联数组 `declare -A` | stats.sh 六个计数字典 |
| 管道 / 重定向 | `awk ... | sort | uniq -c | awk ...`（scan_urls）、`< "$tsv"`、`> "$out"` |
| awk | parse_log 抽字段、scan_urls 过滤 404 |
| sed | parse_log 里 `sed 's/\r$//'` 去掉 Windows 回车符 |
| grep | analyze.sh 开头 `grep -qE` 粗筛“是否像日志文件” |
| trap | `trap cleanup EXIT`，INT/TERM 转 130/143 |
| shellcheck | 提交前检查，0 error |

## 预期结果（data/access.log）

| 指标 | 值 |
|---|---|
| 有效行 | 60000（坏行 0） |
| 独立 IP / URL | 123 / 16 |
| 状态码 | 200=44162 404=6083 304=4402 401=2547 403=1408 500=1398 |
| TOP3 IP | 203.0.113.7(1670)、198.51.100.23(1612)、192.0.2.88(1530) |
| 响应总字节 | 560600879 |
| 异常 IP | 3 个（203.0.113.7 / 198.51.100.23 / 192.0.2.88） |
