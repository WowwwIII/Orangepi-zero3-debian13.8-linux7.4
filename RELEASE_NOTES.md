# Orange Pi Zero 3 · Debian 13.8 Server · Linux 7.4 (v1.1)

在 **Orange Pi Zero 3（Allwinner H618，arm64）** 上全新打造的 Debian 13.8 (Trixie) server 系统镜像，
搭配自主编译的 **主线 Linux 7.4.0** 内核、主线 TF-A/U-Boot 引导链，并解决了 H618 GPU 与 HDMI 输出问题。

- 发布版本：**v1.1**（2026-12-24）
- 适用硬件：Orange Pi Zero 3（H618，2GB / 4GB 均可，SD 卡 ≥ 8GB）
- 镜像格式：4 GiB raw `.img.xz`（写入 SD 卡后首启自动可用）
- 默认账号：`orangepi` / `orangepi`（`root` / `orangepi`）

---

## 下载资产

| 文件 | 说明 |
|---|---|
| `Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.1.img.xz` | 系统镜像（1,444,660,104 字节） |
| `Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.1.img.xz.sha256` | 镜像校验和 |
| `orangepizero3-debian13.8-linux7.4-buildscripts-v1.1.tar.gz` | 构建脚本、配置、补丁与验收报告（不含镜像与内核源码） |
| `SHA256SUMS` | 以上所有资产的校验和 |

镜像 SHA-256：

```
84f85f2e7174f6057d2c55dc94ca4783729024c00d8185561cd75ca63a22f6bc  Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.1.img.xz
```

> GitHub Release 单文件上限 2 GiB，因此只提供 `.img.xz`（1.35 GiB），不提供 4 GiB 原始 `.img`。
> 解压后 SHA-256（供参考）：
> `25be540ecee103ab505801db3754b4e70aee90a3af0b8121364bc53235ca7954`

---

## 特性

- **全新构建，不是移植**：rootfs 用 `debootstrap` 从 Debian 13.8 (trixie) 官方源生成；不使用厂商镜像
- **引导链**：TF-A v2.16.0（`PLAT=sun50i_h616`）BL31 + 主线 U-Boot v2026.10（`orangepi_zero3_defconfig`），
  写入 SD 卡 8 KiB 偏移；单 ext4 分区起始扇区 8192（4 MiB）；extlinux 启动（5 秒自动引导）
- **内核**：主线 Linux 7.4.0 本地版 `7.4.0-opi1`
  - 启动/挂载关键驱动全部内置：`I2C_MV64XXX`、`MFD_AXP20X`、`MFD_AXP20X_I2C`、`REGULATOR_AXP20X`、
    `REGULATOR_FIXED_VOLTAGE`、`MMC_SUNXI`、`MMC_BLOCK`、`DMA_SUN6I`、`DEVTMPFS_MOUNT`、
    `SERIAL_8250*`、`EXT4_FS` 等
  - 内核参数：`clk_ignore_unused fw_devlink=off`（解决启动串口/PMIC 探测顺序问题）
- **GPU（Mali-G31 MP2 / Panfrost）可用**
  - `CONFIG_DRM_PANFROST=y`、`CONFIG_SUN50I_H6_PRCM_PPU=y`
  - 修复 7.4 `sun50i-h6-prcm-ppu` always-on 电源域 probe 失败导致 GPU 永久 deferred probe 的问题
  - GPU OPP/DVFS：306–600 MHz，`simple_ondemand`；AXP313 DCDC1（`vdd-gpu-sys`）最低电压提高到 900 mV
  - 用户态 Mesa 25.0.7（Panfrost）、`eglinfo`、`kmscube`、`glmark2-es2-drm`、`mesa-utils`
- **HDMI 输出可用（1080p）**
  - 移植 H616/H618 主线 HDMI 补丁：display-engine / DE33 mixer / TCON TOP / TCON TV / HDMI TX / HDMI PHY
    设备树、Zero3 使能、TCON pad-select、H616 HDMI PHY
  - 禁用 H616 `video-codec` 的 IOMMU 消费者，避免 `sun50i-iommu` master 0 页错误刷屏
  - `card1-HDMI-A-1` 1920x1080，`/dev/fb0`；约 10 秒（随系统启动）出画面
- **系统**：Debian 13.8 server（`/etc/debian_version` = 13.8）
  - 串口 `ttyS0` 115200 控制台（`serial-getty@ttyS0`）
  - SSH（允许 root 登录）；有线网 `end0` 由 `systemd-networkd` DHCP 自动获取（`systemd-resolved` 解析）
  - 时间同步：`systemd-timesyncd`（国内 NTP：阿里/腾讯 + Debian pool fallback）+ `fake-hwclock`
    （无 RTC 电池下开机即恢复上次时间；v1.1 新增）
  - 主机名 `orangepizero3`
- **不含**：Wi‑Fi / 蓝牙（无 UWE5622 驱动与固件）、Docker、桌面环境（另有 GNOME 版本）

---

## 烧录

### 方法 A：Etcher（推荐）
1. 下载 `Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.1.img.xz`
2. 用 [balenaEtcher](https://etcher.balena.io/) 选择该 `.img.xz` 写入 SD 卡（Etcher 会自动解压并校验）

### 方法 B：命令行（Linux）
```bash
sha256sum -c Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.1.img.xz.sha256
xzcat Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.1.img.xz \
  | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```
> 把 `sdX` 换成 SD 卡设备（不要带分区号 `p1`）。

---

## 首次启动

1. 插卡、接网线（DHCP）、上电（可选：接 USB-TTL 到板载 3-pin 调试串口，115200 8N1）。
2. 约 10 秒进入 `orangepizero3 login:`。
3. 登录：`orangepi / orangepi`（或 `root / orangepi`）。
4. SSH：串口执行 `ip a` 查看 `end0` 地址，或从路由器找主机名 `orangepizero3`，然后
   `ssh orangepi@<IP>`。

建议首次登录后改密码：

```bash
passwd
sudo passwd root
sudo apt update && sudo apt upgrade -y
```

### 可选：把根分区扩到整张 SD 卡
镜像只有 4 GiB，SD 卡更大时可在线扩容（不会改 UUID）：
```bash
sudo apt install -y cloud-guest-utils
sudo growpart /dev/mmcblk0 1
sudo resize2fs /dev/mmcblk0p1
```

---

## 验收 / 自检命令

```bash
uname -r                         # 7.4.0-opi1
cat /etc/debian_version          # 13.8
systemctl --failed               # 无失败单元
ip a                             # end0 DHCP 地址

# GPU
ls -l /dev/dri/                  # card0(panfrost) card1(sun4i-drm) renderD128
sudo dmesg | grep -i panfrost    # mali-g31 id 0x7093 / Initialized panfrost 1.7.0
eglinfo -B | grep -i renderer    # OpenGL/GLES renderer: Mali-G31 (Panfrost)
EGL_PLATFORM=surfaceless peglgears   # 约 3.5–3.7k FPS

# HDMI / 显示（可选接显示器验证）
cat /sys/class/drm/card1-HDMI-A-1/status   # connected
kmscube -D /dev/dri/card1
glmark2-es2-drm --winsys-options drm-device=/dev/dri/card1
```

---

## LED 指示与启动时间（当前实际状态）

- **正常运行**：红灯常亮（内核 DTB 的 `led-0` POWER 默认点亮；绿灯为 STATUS，默认灭）。
- **引导阶段（SPL/U-Boot）**：板载 LED 不亮。主线 U-Boot 未启用 LED 支持，**不代表启动失败**；
  原厂 U-Boot 的行为是引导时红灯亮、进入系统后绿灯亮/红灯灭，属预期差异。
- **开机到进入系统约 10 秒**（含 extlinux 5 秒自动引导）。

## 已知现象与限制

- **不含 Wi‑Fi / 蓝牙**、Docker；如需请自行安装（板载 UWE5622 需额外驱动与固件）。
- `peglgears` 退出后 panfrost 可能记录一条 teardown page fault（渲染过程中正常，不影响系统）。
- HDMI 画面随系统启动约 10 秒出现（rootfs 挂载后加载 sun4i-drm 模块）。
- Mainline Panfrost 不暴露 GPU busy%，可用 `devfreq` 频率（306–600MHz）与 `debugfs`
  （`/sys/kernel/debug/dri/1800000.gpu/clients`、`gems`）观察 GPU 负载/显存；`nvtop` 会提示
  `Profiling state not available in Panfrost`。
- 若自行安装 GNOME 桌面，请在 `/boot/extlinux/extlinux.conf` 的 `append` 末尾加 `cma=256M`
  （默认 64MiB CMA 不够 Mutter GBM 缓冲，会出现登录后黑屏退回登录界面）。
- 内核为本地自编译，不跟随 Debian `linux-image-arm64` 更新；安全更新需重新编译内核。

---

## v1.1 变更（相对 v1.0）

- 新增 `systemd-timesyncd`（配置国内 NTP）与 `fake-hwclock`：修复板子无 RTC 电池、开机时间落在
  构建 epoch 导致 Debian 仓库签名 `Not live until ...`、`apt update` 失败的问题。
- 其余与 v1.0 相同：GPU(Panfrost/PPU/OPP)、HDMI(H616 补丁)、IOMMU 修复、启动串口修复。

## v1.0（第一完整版本）

- 首次完整构建：TF-A/U-Boot + Linux 7.4.0-opi1 + Debian 13.8 + GPU + HDMI。
- 快照保留在项目 `releases/v1.0/`（不含时间同步修复）。

---

## 源码与构建信息

| 组件 | 版本/来源 |
|---|---|
| Linux 内核 | kernel.org `linux-7.4.tar.xz`（7.4.0） |
| 本地内核版本 | `7.4.0-opi1`（`LOCALVERSION=-opi1`） |
| U-Boot | v2026.10（`orangepi_zero3_defconfig`） |
| TF-A | v2.16.0（`PLAT=sun50i_h616`） |
| rootfs | Debian 13.8 (trixie)，debootstrap arm64 |
| Mesa | 25.0.7（Panfrost） |
| 内核补丁 | 见构建脚本包 `config/kernel/patches/`：PPU always-on 修复、GPU OPP、H616 display/HDMI 节点、Zero3 HDMI 使能、TCON pad-select、H616 HDMI PHY、IOMMU 消费者移除 |

构建脚本包内容：`scripts/`（00–05 构建流程）、`config/`（内核配置/补丁、rootfs 模板、APT 源）、
`README.md`、`SPEC.md`、`GOAL.md`、`流程.md`、`docs/`、`reports/`。

构建流程（需在无空格路径的工作目录操作；默认 4 GiB 镜像）：
```bash
bash scripts/00-preflight.sh
bash scripts/01-build-firmware.sh
bash scripts/02-build-kernel.sh v1
bash scripts/03-build-rootfs.sh v1
bash scripts/04-assemble-image.sh v1
bash scripts/05-verify-image.sh v1
```

静态验收：`reports/verify.log`，`PASS=91 FAIL=0`。

## 致谢 / 参考

- Allwinner H616/H618 HDMI 主线补丁：Barzin Lotfabadi（`BarzinL/h616-hdmi-mainline`）、
  The-going（TCON pad-select / H616 HDMI PHY）、Arun Iyengar（H616 GPU OPP 系列）
- Linux / U-Boot / TF-A / Debian / Mesa 社区
- 内核（GPL-2.0）与各 Debian 软件包遵循各自许可证
