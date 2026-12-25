# Orangepi Zero3 Debian13.8-linux7.4

为 **Orange Pi Zero 3（Allwinner H618，arm64）** 从零制作一个 **Debian 13.8（Trixie）server** 系统镜像，内核使用 **主线 Linux 7.4**，引导链使用 **主线 TF-A + 主线 U-Boot**。

> 本项目不是从任何厂商镜像移植或原地升级，rootfs 由 `debootstrap` 从头生成。
> 完整目标、方案与验收标准见 **[SPEC.md](SPEC.md)**。

## 决策摘要

| 项目 | 选择 |
|---|---|
| 平台 | Orange Pi Zero 3（H618，arm64） |
| rootfs | Debian 13.8 Trixie（debootstrap，arm64），server，最小化 |
| 内核 | 主线 Linux 7.4.0（kernel.org）+ `LOCALVERSION=-opi1` → `7.4.0-opi1` |
| 引导固件 | TF-A v2.16.0（`PLAT=sun50i_h616`）+ U-Boot v2026.10（`orangepi_zero3_defconfig`） |
| 引导方式 | `u-boot-sunxi-with-spl.bin` 写入 SD 卡 8 KiB 偏移；单 ext4 分区从 4 MiB 开始 |
| 镜像 | 4 GiB raw `.img` + `.img.xz` + `.sha256`，输出到 `dist/` |
| 账号 | `root` / `orangepi`（密码均为 `orangepi`），SSH 开启并允许 root |
| 串口 | ttyS0 115200 8N1 控制台，systemd serial-getty |
| **GPU（核心需求）** | **Mali-G31 MP2 + Panfrost**：`CONFIG_SUN50I_H6_PRCM_PPU=y`、修复 7.4 PPU always-on 域 probe 失败、Mesa 用户态；验收要求 `renderD128` + `kmscube`/`glmark2-es2-drm` 渲染成功（详见 [GOAL.md](GOAL.md)） |
| 不包含 | **Wi-Fi / 蓝牙**、Docker、桌面环境、厂商旧内核 |

## 实际状态：LED 与启动时间

- **正常运行**：红灯常亮（内核 DTB 的 `led-0` POWER 默认 `default-state = "on"`；绿灯为 STATUS，默认灭）。
- **引导阶段（SPL / U-Boot）**：板载 LED 不亮。这是主线 U-Boot 未启用 LED 支持（`CONFIG_LED is not set`）
  的正常现象，**不代表启动失败**；原厂 U-Boot 的行为是引导时红灯亮、进入系统后绿灯亮/红灯灭。
- **开机到进入系统约 10 秒**（含 extlinux 5 秒自动引导窗口；串口/HDMI 画面在此时段内出现）。

## 目录结构

```text
SPEC.md                  目标、范围、方案、验收
README.md                本文件
Makefile                 preflight / firmware / kernel / rootfs / image / verify
config/
  build.conf             版本、路径、账号、镜像参数
  apt/                   Debian Trixie 源模板
  rootfs/                rootfs 配置模板
  kernel/                7.4 内核配置（config-7.4.0-opi1-v0 / -v1）与补丁
scripts/
  lib/common.sh          公共函数
  00-preflight.sh        P0 宿主/源码/磁盘检查
  01-build-firmware.sh   P1 编译 TF-A BL31 + U-Boot
  02-build-kernel.sh     P2 编译 Linux 7.4 + DTB + 模块（按变体）
  03-build-rootfs.sh     P3 debootstrap Debian 13.8 + 配置 + 内核 + initramfs/uInitrd
  04-assemble-image.sh   P4 组装 4 GiB SD 镜像
  05-verify-image.sh     P5 静态验收
docs/
  board-test-checklist.md  P6 上板验收清单
reports/                 构建日志与报告
dist/                    最终镜像产物（构建后生成）
```

## 路径约定

项目目录本身含空格，因此源码和构建产物放在无空格路径：

- 工作区：`/var/tmp/opz3-linux7.4-work`
- 内核源码：`~/opz3-kernel/linux-7.4`
- U-Boot 源码：`~/opz3-kernel/u-boot`
- TF-A 源码：`~/opz3-kernel/trusted-firmware-a`

## 构建流程

```bash
make preflight                      # 检查环境与源码
bash scripts/01-build-firmware.sh   # 需要 sudo 安装依赖时由用户授权
bash scripts/02-build-kernel.sh v1  # 变体: v0（最小）/ v1（GPU+HDMI）
bash scripts/03-build-rootfs.sh v1  # 需要 sudo；变体: v0 / v1 / gnome
bash scripts/04-assemble-image.sh v1 # 需要 sudo
bash scripts/05-verify-image.sh v1  # 需要 sudo；静态验收
```

- `03/04/05` 在 `unshare --mount --propagation private` 私有挂载命名空间内运行，残留挂载按 `/proc/self/mountinfo` 递归检查。
- 各变体使用独立的 `kernel-<variant>` / `rootfs-<variant>` / `manifest/<variant>` 目录与状态文件；
  `04` 会校验 rootfs 记录与当前内核 Image 的 SHA-256 一致。
- `Makefile` 的默认 `kernel/rootfs/image/verify` 指向 `v1`，并提供 `kernel-v0` 等显式目标。
- 其他变体：`v0` 依次执行 `02/03/04/05` 均传 `v0`；`gnome` 复用 `kernel-v1`，执行 `03/04/05 gnome`。

完成后按 [docs/board-test-checklist.md](docs/board-test-checklist.md) 烧录 SD 卡上板验收。

## 当前状态

**A 阶段（v0 最小系统）：已构建完成，待上板点亮**

- [x] 项目骨架、SPEC、README、流程.md
- [x] P0 源码与工具（Linux 7.4.0、U-Boot v2026.10、TF-A v2.16.0、debootstrap）
- [x] P1 编译 TF-A BL31 + 主线 U-Boot
- [x] P2 编译 Linux 7.4 内核（`7.4.0-opi1`，39.4 MB Image）
- [x] P3 构建 Debian 13.8 arm64 rootfs（rootfs 1.6 GB，initrd 10.3 MB）
- [x] P4 组装 v0 镜像（4 GiB）
- [x] P5 静态验收 PASS=62 FAIL=0（`reports/verify-v0.log`）
- [x] **P6 上板点亮 v0 通过**（串口 `ttyS0` 控制台、登录提示符、`end0` 千兆链路、SSH 服务）
- [x] B 阶段 v1 构建完成：GPU（Panfrost + PPU 补丁 + GPU OPP/DVFS + Mesa），静态验收 PASS=76 FAIL=0
- [x] **v1 上板 GPU 验收通过**：Mali-G31 id 0x7093、panfrost 1.7.0、renderD128、`eglinfo` = Mali-G31 (Panfrost)、`peglgears` 约 3.7k FPS（见 `reports/gpu-test.txt`）
- [x] **HDMI 输出通过**（H616 HDMI 补丁集移植到 7.4）：`card1-HDMI-A-1 connected`、1920x1080、`fb0`；
  `kmscube -D /dev/dri/card1` 与 `glmark2-es2-drm --winsys-options drm-device=/dev/dri/card1`
  均以 Mali-G31 (Panfrost) 渲染（见 `reports/hdmi-test.txt`）
  - 已知：peglgears 退出后有一次 panfrost teardown page fault（渲染期间正常）；开机到进入系统约 10 秒（HDMI 画面随之出现）；引导阶段 LED 不亮、正常运行红灯常亮。
  - 修复 `sun50i-iommu` master 0 页错误刷屏：DTB 补丁 0007 移除 H616 video-codec 的 `iommus`，IOMMU 不启用（显示/视频引擎均物理 DMA）；重启后无页错误，kmscube 正常。

- [x] **v1.2 修复与静态验收通过**（2026-12-25，PASS=104 FAIL=0）：私有挂载命名空间、递归残留挂载检测、
  按变体配置/产物/状态隔离、补丁状态标记与 v0 反向撤销、模块 strip、`tzdata`+`Asia/Shanghai`、
  有线网卡模块开机加载、首启自动扩容服务、补丁 0002 OPP 电压 ≥900 mV 对齐、补丁 0005 pad-select
  quirk 化、验收脚本 pipefail/离线符号链接/限定 video-codec IOMMU 检查修复
  - v1.2 仅做静态验收，未重新烧录实板；GPU/HDMI 上板实测结果沿用 v1.1（v1.2 改动为补丁副作用修正与构建/验收加固）
- [x] **v1.3 CPU 调频修复**（2026-12-25，PASS=107 FAIL=0）：将 `ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM`、
  `CPUFREQ_DT`、`NVMEM_SUNXI_SID` 改为内核内置，CPU 从固定约 1008 MHz 恢复为 480–1416 MHz 调频；
  实板手动加载模块验证 1416 MHz 下 sysbench 单核 203.53→285.92、四核 814.42→1144.62 events/s（+40.5%）
  - v1.3 新镜像未重新烧录实板；GPU/HDMI 上板实测结果沿用 v1.1（渲染路径未变）

v1 最终产物（`dist/`，对应 v1.3）：
- `Orangepizero3_debian_trixie_13.8_server_linux7.4.img`（4 GiB，sha256 `a0c7cf79336574bda929c5cabb918f9fae87919623b07447160195641e215ce6`）
- `Orangepizero3_debian_trixie_13.8_server_linux7.4.img.xz`（220,899,968 字节，sha256 `981538ccd4241f67a038a85b7010a440977f90abc5608fb356328ce7f99a3441`）

版本快照：
- `releases/v1.0/`：第一完整版本（2026-12-24，静态验收 PASS=84）
- `releases/v1.1/`：加入 `systemd-timesyncd`（国内 NTP）+ `fake-hwclock`（修复无 RTC 导致
  开机时钟早于仓库签名、`apt update` 失败的问题），静态验收 PASS=91
- `releases/v1.2/`：构建与验收加固版（2026-12-25，静态验收 PASS=104；镜像因模块 strip 明显变小）
- `releases/v1.3/`：CPU 调频修复版（2026-12-25，静态验收 PASS=107；内置 cpufreq/nvmem，480–1416 MHz）
- **v1.3 特殊固件分支 `v1.3-1.8g`**：在 v1.3 基础上参考全志 H6 的 CPU OPP/电压/热降频配置，稳定运行 1800MHz @1160mV（DCDC2 max 1200mV，含 thermal cooling-maps）；仅作为特殊超频固件分支，不进入标准 v1.3 镜像（1872MHz 及以上负载测试不稳定）
- `releases/gnome-v1.0/`：第一版 GNOME 桌面镜像（8 GiB，Debian 13.8 + Linux 7.4 + Panfrost + HDMI +
  GNOME 48/GDM3 Wayland + zram + 中文字体），静态验收 PASS=107

GNOME 变体构建（复用已构建的 kernel-v1）：`bash scripts/03-build-rootfs.sh gnome && bash scripts/04-assemble-image.sh gnome && bash scripts/05-verify-image.sh gnome`

第一版 GNOME 镜像（`dist/`，对应 `releases/gnome-v1.0/`）：
- `Orangepizero3_debian_trixie_13.8_gnome_linux7.4.img`（8 GiB，sha256 `453c90e57ef14f732e16031f61ac6a47915241c9b98a1277023733d594ec9154`）
- `Orangepizero3_debian_trixie_13.8_gnome_linux7.4.img.xz`（1,953,696,716 字节，sha256 `4f427d4a17c210d9c2c66fe7a6c419382b1d282c6c1b036a0b17c2af90acfdb0`）
- GNOME 需内核 cmdline `cma=256M`（默认 64MiB CMA 会被 Mutter GBM 缓冲耗尽导致登录后黑屏退回登录界面）；已写入 extlinux 模板与 rootfs

v0 产物（`dist/`）：
- `Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img`（4 GiB，sha256 `6e74bb8d35757b585a9cf51a6241e18ceeccec68fb14f5ec67e64345682addb2`）
- `Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img.xz`（1,391,180,920 字节，sha256 `e52a141cfa3ec1e0fb38fb4fb52a5aedec32b2a98a326fe629bf0f5aa6dbc1bf`）
- 已修复：extlinux `timeout 50`；cmdline `clk_ignore_unused fw_devlink=off`；内核 `CONFIG_REGULATOR_FIXED_VOLTAGE=y`（避免串口 pinctrl 因 AXP313 dldo1 延迟探测而拿不到 vcc-ph）
