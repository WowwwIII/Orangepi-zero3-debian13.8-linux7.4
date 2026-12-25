# CPU 性能对比：Debian 13.8 + Linux 7.4 vs Debian 12 + Linux 6.1.31

同一块 Orange Pi Zero 3（H618，4× Cortex-A53）上的两组实测数据。

| 项 | Debian 13.8 + Linux 7.4.0-opi1 | Debian 12 + Linux 6.1.31-sun50iw9 | 比值（7.4 / 6.1） |
|---|---:|---:|---:|
| 实测 CPU 频率 | **1005 MHz** | **1509 MHz** | 0.666× |
| sysbench 1T (events/s) | 203.53 | 296.52 | 0.686× |
| sysbench 4T (events/s) | 814.42 | 1185.26 | 0.687× |
| 7-Zip mt1 Tot (MIPS) | 1164 | 1351 | 0.862× |
| 7-Zip mt4 Tot (MIPS) | 3964 | 4463 | 0.888× |
| OpenSSL SHA-256 16KB | 417617.24k | 633263.45k | 0.659× |
| OpenSSL AES-256-CBC 16KB | 469630.98k | 704981.67k | 0.666× |

## 结论

1. **主要差距来自 CPU 运行频率**：6.1 厂商内核运行在 ~1509 MHz，7.4 主线内核只运行在
   ~1005 MHz（约为前者的 2/3）。按频率归一化后两者基本持平：

   | 每 MHz 指标 | Linux 7.4 | Linux 6.1 | 差异 |
   |---|---:|---:|---:|
   | sysbench 1T events/s/MHz | 0.2025 | 0.1965 | +3.1% |
   | sysbench 4T events/s/MHz | 0.8104 | 0.7853 | +3.2% |
   | OpenSSL SHA-256 16KB per MHz | 415.5 | 419.4 | -0.9% |
   | OpenSSL AES-256-CBC 16KB per MHz | 467.3 | 466.9 | +0.1% |

   即 7.4 主线的内核本身没有明显性能损失；跑分低约 31% 是因为频率被限制在 1008 MHz 附近。

2. **7-Zip 数据不完全可比**：两边 7-Zip 版本/编译器不同（Debian 13 为 7-Zip 25.01/GCC 14.2.0；
   Debian 12 为 7-Zip 26.01/p7zip 16.02/GCC 12.2.0，且带 `LP` 标记），7z 的压缩/解压 Rating
   受工具实现与编译优化影响，不能单独归因于内核；OpenSSL 版本也不同（3.5.10 vs 3.0.20），
   但按频率归一化后与 7.4/6.1 结论一致。

## 7.4 系统 CPU 频率只有 ~1005 MHz 的排查方向

- 7.4 主线 DTS 已包含 `sun50i-h616-cpu-opp.dtsi`（最高 1512 MHz，CPU supply `reg_dcdc2`）。
- 但配置中 `CONFIG_ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM=m` 与 `CONFIG_CPUFREQ_DT=m` 都是模块，
  需确认 `sun50i-cpufreq-nvmem` / `cpufreq-dt` 是否在启动时被加载（`lsmod | grep -E 'cpufreq|sun50i'`、
  `dmesg | grep -i cpufreq`、`ls /sys/devices/system/cpu/cpufreq/policy0/`）。
- 如果未被自动加载，CPU 会停留在 U-Boot 设定的约 1008 MHz；可尝试：
  ```bash
  sudo modprobe sun50i-cpufreq-nvmem
  cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies
  cat /sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq
  ```
  如可加载，建议在 `/etc/modules-load.d/cpufreq.conf` 写入 `sun50i-cpufreq-nvmem`
  （或把两个配置改为 `=y` 内置）后再复测，此时 7.4 的 sysbench/OpenSSL 应接近 6.1 的 1509 MHz 成绩。
- 复测时同时确认 governor（建议 performance）、温度和 `scaling_cur_freq`；若仍停在 1008 MHz，
  检查 speedbin/OPP 匹配（`opp-supported-hw`）与 `vdd-cpu`（AXP313 DCDC2）电压上限（1100 mV）。

## 修复与实板验证（2026-12-25 晚）

在开发板（192.168.3.15，运行 v1.0 代码线 `7.4.0-opi1 #3`）上确认：

- `/sys/devices/system/cpu/cpufreq/` 不存在；`lsmod` 有 `nvmem_sunxi_sid`，但没有
  `sun50i_cpufreq_nvmem` / `cpufreq_dt`。根因是这两个驱动配置为 `=m` 且不会自动加载。
- 手动 `modprobe sun50i_cpufreq_nvmem` + `modprobe cpufreq_dt` 后出现 `policy0`：
  - `scaling_available_frequencies`: 480000 720000 936000 1008000 1104000 1200000 1320000 1416000
  - `/sys/bus/nvmem/devices/sunxi-sid0/nvmem` 前 4 字节 `00 20 80 33`，低 16 位 `0x2000`，
    对应主线 `sun50i_h616_efuse_xlate()` 的 speed 0；主线 OPP 表中 speed0 最高支持 1416 MHz
    （1512 MHz 的 `opp-supported-hw = <0x2a>` 不含 bit0），所以主线自动调频上限为 1416 MHz。
- 1416 MHz、performance/schedutil 下复测：

  | 测试 | 1008 MHz（修复前） | 1416 MHz（修复后） | 提升 | 对比 6.1 @1509 MHz |
  |---|---:|---:|---:|---:|
  | sysbench 1T (events/s) | 203.53 | 285.92 | +40.5% | 296.52（低 3.6%） |
  | sysbench 4T (events/s) | 814.42 | 1144.62 | +40.5% | 1185.26（低 3.4%） |
  | OpenSSL SHA-256 16KB | 417.6 MB/s | 585.7 MB/s | +40.3% | 633.3 MB/s（低 7.5%） |
  | OpenSSL AES-256-CBC 16KB | 469.6 MB/s | 660.1 MB/s | +40.6% | 705.0 MB/s（低 6.4%） |

  提升比例与 1416/1008 = 1.405 吻合；与 6.1 的剩余约 3–6% 差距基本来自 1416 与 1509 MHz 的频率差。
  按每 MHz 归一化后，7.4 与 6.1 性能一致或 7.4 略高。

- 修复方式：构建配置 `config-7.4.0-opi1-{v0,v1}` 中将
  `CONFIG_ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM=y`、`CONFIG_CPUFREQ_DT=y`、
  `CONFIG_NVMEM_SUNXI_SID=y` 改为内置，`02-build-kernel.sh` 与 `05-verify-image.sh` 增加对应内置检查。
  已按此重建内核/rootfs/镜像并发布为 v1.3（静态验收 PASS=107）。

## 静态验收结果（重建后镜像）

- 新内核已内置 `ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM=y`、`CPUFREQ_DT=y`、`NVMEM_SUNXI_SID=y`
  （`kernel-v1/config-7.4.0-opi1` 确认）。
- 重建 `rootfs-v1` / 镜像并通过静态验收：`PASS=107 FAIL=0`（新增 3 项 cpufreq/nvmem 内置检查）。
- 修复版已发布为 v1.3（镜像位于 `dist/` / `releases/v1.3/`）。
