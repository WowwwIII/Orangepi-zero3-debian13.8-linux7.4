# Orange Pi Zero 3 · Debian 13.8 Server · Linux 7.4 (v1.3-1.8g 特殊固件分支)

基于 **v1.3** 的衍生特殊固件（CPU 超频版），不是标准 v1.3 发布镜像。
在 v1.3 基础上参考全志 H6 的 CPU OPP/电压/热降频配置，将 CPU 稳定上限提升到 **1800MHz**。

- 发布版本：**v1.3-1.8g**（2026-12-25）
- 适用硬件：Orange Pi Zero 3（H618，2GB）
- 镜像格式：4 GiB raw `.img.xz`（写入 SD 卡后首启自动扩展到整卡）
- 默认账号：`orangepi` / `orangepi`（`root` / `orangepi`）

---

## 下载资产

| 文件 | 说明 |
|---|---|
| `Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3-1.8g.img.xz` | 特殊固件镜像（220,519,672 字节） |
| `RELEASE_NOTES.md` | 发布说明（含镜像 SHA-256） |

镜像 SHA-256：

```
04eb1d07914fe9f5b0b5a9894a8b707b835b098537b1fc0137b6ae20d21d0ca9  Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3-1.8g.img.xz
```

解压后 raw 镜像 SHA-256：

```
60a878c1c33d881ca9fbbd85a3290de8633965b0987581bcb56dc11ae29c056a
```

---

## 与标准 v1.3 的差异

- **CPU OPP 上限**：1416 MHz → **1800 MHz @ 1160 mV**
  - 参考全志 H6 `sun50i-h6-cpu-opp.dtsi` 的 speed0 1800MHz 档位
  - `reg_dcdc2`（vdd-cpu）上限 1100 mV → **1200 mV**
  - 增加 H6 风格 CPU thermal cooling-maps（70°C 被动降频）
- 其余与 v1.3 一致：Debian 13.8、Linux 7.4.0-opi1、GPU/Panfrost、HDMI、
  `cpufreq`/`nvmem` 内置、时区 Asia/Shanghai、首启自动扩容、SSH/串口等。
- 补丁位置：`config/kernel/patches-experimental/0008-arm64-dts-h616-h6-style-cpu-opp-1800mhz.patch`

## 稳定性与性能

已在开发板实测（H618 speed0，DTB 上板验证）：

- 1800MHz 四核 sysbench 60 秒：**1455.69 events/s**，最高温度约 48.7°C，无错误
- OpenSSL SHA-256 16KB：**742.1 MB/s**；AES-256-CBC 16KB：**839.6 MB/s**
- 7-Zip mt4 Tot：**6258 MIPS**（7-Zip 25.01）
- 温度控制：空闲约 43°C，四核满载约 49°C（无散热片，室温约 40°C 环境）
- 与 Debian 12 + Linux 6.1.31 @1509MHz 相比：sysbench 高约 22.7%，OpenSSL 高约 18–19%
- **1872MHz 以上不稳定**：1872/1944/2016/2040/2088 在 7z/四核负载下挂起，2304 开机即 oops，
  因此本分支最终固定为 1800MHz。

## 风险与注意事项（重要）

- 1800MHz 属于**超频特殊固件**，超出 H618 speed0 的主线 OPP 上限（1416MHz）；
  标准 v1.3 仍为 1416MHz，不受影响。
- 建议使用散热片/良好通风；温度过高时 cooling-maps 会自动降频。
- 若出现随机重启、卡死或日志异常，请刷回标准 v1.3 镜像。
- 本特殊镜像完成静态验收（PASS=14 FAIL=0），但新镜像未重新烧录实板；
  1800MHz DTB 与电压/热配置已在开发板实测验证。

## 烧录与首次启动

```bash
xzcat Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3-1.8g.img.xz \
  | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

首次启动后检查调频：

```bash
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies
# 应包含 ... 1704000 1800000
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq   # 1800000
cat /sys/class/thermal/thermal_zone0/temp
```

默认 governor 为 `schedutil`（空闲自动降频，满载最高 1800MHz）。

## 说明

- 本分支的 1.8GHz 配置基于 v1.3 代码线；标准 v1.3 Release 仍只有 1416MHz 版本。
- 源码分支：`v1.3-1.8g`；详细测试记录见分支内 `reports/cpu-overclock-attempts-20261225.md`、
  `reports/cpu-benchmark-1800-full-20261225.txt`。
