# CPU 超频实验记录（2026-12-25，H6 参考）

开发板：Orange Pi Zero 3（H618 speed0 efuse 0x2000）。
参考 H6 OPP（1800MHz@1160mV、DCDC2 max 1200mV、thermal cooling-maps）做 H6 风格实验补丁
（`config/kernel/patches-experimental/`，未并入正式镜像）。

## 频率/电压稳定性测试结果

| 频率 | 电压 | sysbench 1T/4T | 混合负载（OpenSSL/7z） | 结论 |
|---:|---:|---|---|---|
| 1800 MHz | 1160 mV | 363.87 / 1455.69 (60s) | 全部通过（7z mt4 Tot 6258） | **稳定，最终采用** |
| 1872 MHz | 1190 mV | 378.40 / — | 未测（用户决定停在 1800） | 短测通过 |
| 1944 MHz | 1220 mV | 393.00 / 1573.00 (30s) | OpenSSL 通过，7z mt4 挂起 | 不稳定 |
| 2016 MHz | 1280/1320 mV | 407.57 / 1631.56 (60s) | OpenSSL 通过，7z mt4 挂起 | 不稳定 |
| 2040 MHz | 1280 mV | 412.42 / 1650.38 (60s) | OpenSSL 通过，7z mt4 挂起 | 不稳定 |
| 2088 MHz | 1300/1320 mV | 422.18 / — | 60s 4T 挂起 | 不稳定 |
| 2304 MHz | 1420 mV | — | 开机即 kernel oops（usercopy） | 不可用 |

所有 >1800MHz 均在 7z mt4 或四核满载时挂起；提高电压到 1320mV/1360mV 仍未解决，
判断受限于芯片 speed0 体质/总线或供电稳定性。

## 最终开发板配置

- `/boot/dtb/allwinner/sun50i-h618-orangepi-zero3.dtb`：H6 风格稳定版
  （最高 1800MHz@1160mV，DCDC2 max 1200mV，thermal cooling-maps）
- `/etc/systemd/system/cpufreq-limit.service`：开机限制 max=1800000
- `/etc/modules-load.d/cpufreq.conf`：`sun50i-cpufreq-nvmem`、`cpufreq-dt`
- `/boot/extlinux/extlinux.conf`：已移除临时 `cpufreq.default_governor=powersave`
- 备份：原版 DTB `...dtb.v13bak`，实验 DTB `...dtb.expbak`/`.v23sg`
- 实测：`freqs=480000 ... 1800000`，`max_freq=1800000`，governor=schedutil，空闲自动降频。

## 性能对比（1800MHz）

| 指标 | 6.1@1509 | 7.4@1416 | 7.4@1800 |
|---|---:|---:|---:|
| sysbench 1T | 296.52 | 285.92 | 363.87 |
| sysbench 4T | 1185.26 | 1144.62 | 1455.69 |
| OpenSSL SHA-256 16KB | 633.3 MB/s | 581.3 MB/s | 742.1 MB/s |
| OpenSSL AES-256-CBC 16KB | 705.0 MB/s | 660.1 MB/s | 839.6 MB/s |
| 7-Zip mt4 Tot | 4463 | 5217 | 6258 |
