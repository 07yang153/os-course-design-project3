# 项目三 测试报告

- 测试数据：`data/access.log`（60000 行，combined 格式）
- 首次验证环境：Git Bash（bash 5.3 / gawk 5.4，Windows）
- 提交前须在 CentOS 7 虚拟机（bash 4.2 / gawk 4.0）复跑一遍并截图

## 一、功能测试

| 编号 | 用例 | 命令 | 期望 | 实测 | 结论 |
|---|---|---|---|---|---|
| T01 | 正常全量分析 | `./analyze.sh -f data/access.log -o output -n 10 -v` | 退出 0，生成 4 个文件 | 退出 0；60000 行有效、0 坏行；123 IP / 16 URL；3 个异常 IP；耗时约 10s | 通过 |
| T02 | 帮助 | `./analyze.sh -h` | 打印用法，退出 0 | 同左 | 通过 |
| T03 | 无参数 | `./analyze.sh` | usage + 退出 2 | 退出 2 | 通过 |
| T04 | 未知选项 | `./analyze.sh -z` | 退出 2 | 退出 2，提示未知选项 -z | 通过 |
| T05 | `-n` 非正整数 | `./analyze.sh -f data/access.log -n 0` | 退出 2 | 退出 2，提示 -n 必须是正整数 | 通过 |
| T06 | 非法维度 | `./analyze.sh -f data/access.log -d xxx` | 退出 2 | 退出 2，列出可选维度 | 通过 |
| T07 | 多余位置参数 | `./analyze.sh -f data/access.log extra` | 退出 2 | 退出 2 | 通过 |
| T08 | 输入文件不存在 | `./analyze.sh -f nope.log` | 退出 3 | 退出 3，提示文件不存在 | 通过 |
| T09 | 输入不是普通文件 | `./analyze.sh -f /dev/null` | 退出 3 | 退出 3，提示不是普通文件 | 通过 |
| T10 | 空文件 | `: > /tmp/e.log; ./analyze.sh -f /tmp/e.log` | 退出 4 | 退出 4 | 通过 |
| T11 | 纯垃圾文件 | `echo garbage > /tmp/g.log; ./analyze.sh -f /tmp/g.log` | 退出 4 | 退出 4（grep 粗筛拦截） | 通过 |
| T12 | 混入坏行 | `head -5 data/access.log > /tmp/b.log; echo garbage >> /tmp/b.log; ./analyze.sh -f /tmp/b.log -o /tmp/o -n 3` | 不崩，坏行=1 | 有效 5 行，坏行 1 行，退出 0 | 通过 |
| T13 | 维度过滤 | `./analyze.sh -f data/access.log -o /tmp/o2 -d anomaly` | 只输出概览 + 异常 | 退出 0；html 仅 2 个章节；csv 仅 summary 行 | 通过 |

## 二、可复现与重复运行

| 编号 | 用例 | 命令 | 期望 | 实测 | 结论 |
|---|---|---|---|---|---|
| T14 | 结果可复现 | 连跑两次，`diff` 两次的 `report.csv`；anomaly 去掉时间戳行后 diff | 完全一致 | IDENTICAL | 通过 |
| T15 | 重复运行不覆盖 | 连跑两次看 `output/` | 旧文件被备份成 `.bak.日期时间` | 生成 report.csv.bak.20261225_220439 等 3 个备份 | 通过 |
| T16 | 中途 Ctrl+C 清理临时目录 | 运行中按 Ctrl+C，`ls /tmp` | 无 tmp.XXXX 残留 | 待在虚拟机补测 | 待测 |

## 三、数据核对（T01 输出 vs 独立命令）

| 核对项 | 独立命令 | 期望/实测 |
|---|---|---|
| 总行数 | `wc -l data/access.log` | 60000 |
| 状态码分布 | `awk '{print $9}' data/access.log \| sort \| uniq -c \| sort -rn` | 200=44162 404=6083 304=4402 401=2547 403=1408 500=1398 |
| TOP3 IP | `awk '{print $1}' data/access.log \| sort \| uniq -c \| sort -rn \| head -5` | 203.0.113.7(1670) 198.51.100.23(1612) 192.0.2.88(1530) 10.0.0.101(506) 10.0.0.62(505) |
| 异常 IP | 报告 `anomaly_ips.txt` | 3 个恶意 IP，错误占比 100% |

## 四、ShellCheck

```bash
shellcheck -x analyze.sh gen_log.sh lib/*.sh
```

结果：（在虚拟机运行后把输出贴到这里；目标 0 error）

## 五、运行日志摘录

见 `output/run.log`。
