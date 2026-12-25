# H6 参考的 1.8GHz CPU 实验记录（2026-12-25）

参考 mainline `sun50i-h6-cpu-opp.dtsi`（H6 speed0: 1800MHz @1160mV，DCDC2 max 1200mV）：
- H616/H618 增加 speed0 OPPs：1488@1060、1608@1090、1704@1120、1800@1160（max 1200mV）
- Orange Pi Zero3 `reg_dcdc2` max 1100mV → 1200mV
- H616 CPU thermal 增加 H6 风格 cooling-maps（trip 70°C → cpu0..3）
- 补丁：`config/kernel/patches-experimental/0008-arm64-dts-h616-h6-style-cpu-opp-1800mhz.patch`

## 开发板测试

- 板子：Orange Pi Zero 3（H618，speed0 efuse 0x2000）
- 内核：旧 v1.0 镜像内核 `7.4.0-opi1 #3`（cpufreq 模块手动加载），替换 `/boot/dtb` 为实验 DTB；
  原 DTB 备份 `/boot/dtb/allwinner/sun50i-h618-orangepi-zero3.dtb.v13bak`
- 安全网：`cpufreq-limit.service` 开机限制 max=1416000；测试时手动逐步提升
- `scaling_available_frequencies`：
  `480000 720000 936000 1008000 1104000 1200000 1320000 1416000 1488000 1608000 1704000 1800000`
- 逐步 1T sysbench 与 vdd-cpu：

  | 频率 | vdd-cpu (mV) | sysbench 1T events/s |
  |---:|---:|---:|
  | 1416 MHz | 1100 | 285.92 |
  | 1488 MHz | 1060 | 300.61 |
  | 1608 MHz | 1090 | 324.98 |
  | 1704 MHz | 1120 | 344.36 |
  | 1800 MHz | 1160 | 363.87 |

- 1800 MHz 4T sysbench：
  - 10s：1455.69 events/s；60s 持续：1455.46 events/s
  - 60s 温度日志：42.1°C → 48.7°C 稳定，无降频（`scaling_cur_freq` 始终 1800000）
  - `dmesg` 无 CPU/电压/thermal 错误
- 1800 MHz 其它指标：
  - OpenSSL SHA-256 16KB：742135.13k；AES-256-CBC 16KB：839576.23k
  - 7-Zip 25.01：mt1 Tot 1877 MIPS（压缩 Rating 1271/解压 2482）；
    mt4 Tot 6258 MIPS（压缩 Rating 3437/解压 9078）；频率显示约 1797 MHz

## 对比

| 指标 | 6.1 @1509 | 7.4 @1416 | 7.4 @1800 |
|---|---:|---:|---:|
| sysbench 1T | 296.52 | 285.92 | 363.87 |
| sysbench 4T | 1185.26 | 1144.62 | 1455.69 |
| OpenSSL SHA-256 16KB | 633.3 MB/s | 581.3 MB/s | 742.1 MB/s |
| OpenSSL AES-256-CBC 16KB | 705.0 MB/s | 660.1 MB/s | 839.6 MB/s |

结论：参考 H6 OPP 后 1.8GHz 在该板可稳定运行（60s 四核满载 48.7°C），相对 1416MHz 提升约 27%，
相对 Debian 12 + 6.1（1509MHz）提升约 23%。该实验尚未并入正式镜像/Release。
