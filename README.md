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
  kernel/                7.4 内核配置
scripts/
  lib/common.sh          公共函数
  00-preflight.sh        P0 宿主/源码/磁盘检查
  01-build-firmware.sh   P1 编译 TF-A BL31 + U-Boot
  02-build-kernel.sh     P2 编译 Linux 7.4 + DTB + 模块 + uInitrd
  03-build-rootfs.sh     P3 debootstrap Debian 13.8 + 配置 + 安装内核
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
make preflight     # 检查环境与源码
bash scripts/01-build-firmware.sh   # 需要 sudo 安装依赖时由用户授权
bash scripts/02-build-kernel.sh
bash scripts/03-build-rootfs.sh     # 需要 sudo
bash scripts/04-assemble-image.sh   # 需要 sudo
bash scripts/05-verify-image.sh
```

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

v1 最终产物（`dist/`，对应 v1.1）：
- `Orangepizero3_debian_trixie_13.8_server_linux7.4.img`（4 GiB，sha256 `25be540ecee103ab505801db3754b4e70aee90a3af0b8121364bc53235ca7954`）
- `Orangepizero3_debian_trixie_13.8_server_linux7.4.img.xz`（1,444,660,104 字节，sha256 `84f85f2e7174f6057d2c55dc94ca4783729024c00d8185561cd75ca63a22f6bc`）

版本快照：
- `releases/v1.0/`：第一完整版本（2026-12-24，静态验收 PASS=84）
- `releases/v1.1/`：在 v1.0 基础上加入 `systemd-timesyncd`（国内 NTP）+ `fake-hwclock`（修复无 RTC 导致
  开机时钟早于仓库签名、`apt update` 失败的问题），静态验收 PASS=91
- `releases/gnome-v1.0/`：第一版 GNOME 桌面镜像（8 GiB，Debian 13.8 + Linux 7.4 + Panfrost + HDMI +
  GNOME 48/GDM3 Wayland + zram + 中文字体），静态验收 PASS=107

GNOME 变体构建：`bash scripts/03-build-rootfs.sh gnome && bash scripts/04-assemble-image.sh gnome && bash scripts/05-verify-image.sh gnome`

第一版 GNOME 镜像（`dist/`，对应 `releases/gnome-v1.0/`）：
- `Orangepizero3_debian_trixie_13.8_gnome_linux7.4.img`（8 GiB，sha256 `453c90e57ef14f732e16031f61ac6a47915241c9b98a1277023733d594ec9154`）
- `Orangepizero3_debian_trixie_13.8_gnome_linux7.4.img.xz`（1,953,696,716 字节，sha256 `4f427d4a17c210d9c2c66fe7a6c419382b1d282c6c1b036a0b17c2af90acfdb0`）
- GNOME 需内核 cmdline `cma=256M`（默认 64MiB CMA 会被 Mutter GBM 缓冲耗尽导致登录后黑屏退回登录界面）；已写入 extlinux 模板与 rootfs

v0 产物（`dist/`）：
- `Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img`（4 GiB，sha256 `6e74bb8d35757b585a9cf51a6241e18ceeccec68fb14f5ec67e64345682addb2`）
- `Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img.xz`（1,391,180,920 字节，sha256 `e52a141cfa3ec1e0fb38fb4fb52a5aedec32b2a98a326fe629bf0f5aa6dbc1bf`）
- 已修复：extlinux `timeout 50`；cmdline `clk_ignore_unused fw_devlink=off`；内核 `CONFIG_REGULATOR_FIXED_VOLTAGE=y`（避免串口 pinctrl 因 AXP313 dldo1 延迟探测而拿不到 vcc-ph）
