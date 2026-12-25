# CPU 性能基线记录（2026-12-25）

- 开发板：Orange Pi Zero 3（Allwinner H618，4× Cortex-A53，arm64，1970 MB 可用 RAM）
- 系统：Debian 13.8 (trixie)
- 内核：`7.4.0-opi1` `#3 SMP PREEMPT Thu Dec 24 16:09:16 CST 2026` aarch64
  （注意：该内核构建时间对应 v1.0 代码线，不是 v1.2 镜像）
- 来源：用户在开发板上的实测输出
- 工具版本：sysbench 1.0.20（系统 LuaJIT 2.1.1723681758）、7-Zip 25.01 (arm64)、
  OpenSSL 3.5.10（built Tue Dec 1 21:17:49 2026 UTC，`OPENSSL_armcap=0xbd`）

## 1. sysbench CPU（`--cpu-max-prime=20000`）

| 线程 | events/s | 总事件数 | 平均延迟 | 总耗时 | 备注 |
|---|---:|---:|---:|---:|---|
| 1 | 203.53 | 2037 | 4.91 ms | 10.0011 s | 95th 4.91 ms |
| 4 | 814.42 | 8154 | 4.91 ms | 10.0049 s | 4 线程公平性 avg 2038.5/stddev 0.87；相对单核 4.00× |

原始输出：

```
# 1 thread
CPU speed:
    events per second:   203.53
General statistics:
    total time:                          10.0011s
    total number of events:              2037
Latency (ms):
         min:                                    4.90
         avg:                                    4.91
         max:                                    5.04
         95th percentile:                        4.91
         sum:                                 9998.13
Threads fairness:
    events (avg/stddev):           2037.0000/0.00
    execution time (avg/stddev):   9.9981/0.00

# 4 threads
CPU speed:
    events per second:   814.42
General statistics:
    total time:                          10.0049s
    total number of events:              8154
Latency (ms):
         min:                                    4.90
         avg:                                    4.91
         max:                                    5.26
         95th percentile:                        4.91
         sum:                                40006.66
Threads fairness:
    events (avg/stddev):           2038.5000/0.87
    execution time (avg/stddev):   10.0017/0.00
```

## 2. 7-Zip（`7z b -mmt1` / `7z b -mmt4`）

环境信息：`Linux : 7.4.0-opi1 : #3 SMP PREEMPT Thu Dec 24 16:09:16 CST 2026 : aarch64`；
`PageSize:4KB THP:always hwcap:8FF:CRC32:SHA1:SHA2:AES:ASIMD`；
`RAM size: 1970 MB, # CPU hardware threads: 4`。
**注意：测试输出显示的 CPU 频率为 1005 MHz**（1T/2T/4T 均为 1005 MHz），
低于 H618 常见的 1.5 GHz，后续对比需保持频率/调频器/温度条件一致。

| 模式 | 压缩 Avr 速度 | 压缩 Usage | 压缩 Rating (MIPS) | 解压 Avr 速度 | 解压 Usage | 解压 Rating (MIPS) | Tot |
|---|---:|---:|---:|---:|---:|---:|---|
| mt1 | 826 KiB/s | 100% | 869 | 16752 KiB/s | 100% | 1460 | 100% / 1166 / 1164 |
| mt4 | 2243 KiB/s | 331% | 2359 | 63910 KiB/s | 400% | 5568 | 365% / 1053 / 3964 |

原始输出要点：

```
mt1:
1T CPU Freq (MHz):  1000  1005  1004  1005  1005  1005  1005
Avr:       826   100    869    869  |      16752   100   1462   1460
Tot:             100   1166   1164

mt4:
1T CPU Freq (MHz):  1003  1005  1005  1005  1005  1005  1005
2T CPU Freq (MHz): 200% 1005   200% 1005
4T CPU Freq (MHz): 399% 1005   400% 1005
Avr:      2243   331    712   2359  |      63910   400   1393   5568
Tot:             365   1053   3964
```

## 3. OpenSSL speed（3s/项）

环境：`OpenSSL 3.5.10`，`compiler: gcc ...`，`CPUINFO: OPENSSL_armcap=0xbd`。
下表单位为 kbytes/s（输出原始单位为 `k`）。

| 块大小 | SHA-256 | AES-256-CBC |
|---:|---:|---:|
| 16 B | 6606.03k | 65246.25k |
| 64 B | 25257.37k | 184693.18k |
| 256 B | 86289.24k | 334248.45k |
| 1024 B | 218031.45k | 428677.12k |
| 8192 B | 394289.15k | 466834.77k |
| 16384 B | 417617.24k | 469630.98k |

## 对比时需要同时记录的条件

- 内核/系统版本与镜像变体（v0 / v1 / gnome）、是否运行桌面或后台服务；
- `scaling_governor`、`scaling_cur_freq` 实测频率、温度、是否降频；
- 是否插 HDMI、USB 外设、网卡负载；
- 同一测试命令、同一工具版本、重复次数（建议 3 次取中位数）。
