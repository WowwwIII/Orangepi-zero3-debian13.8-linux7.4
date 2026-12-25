# Orange Pi Zero 3 · Debian 13.8 Server · Linux 7.4 (v1.3)

在 **Orange Pi Zero 3（Allwinner H618，arm64）** 上全新打造的 Debian 13.8 (Trixie) server 系统镜像，
搭配自主编译的 **主线 Linux 7.4.0** 内核、主线 TF-A/U-Boot 引导链，并解决了 H618 GPU 与 HDMI 输出问题。

- 发布版本：**v1.3**（2026-12-25）
- 适用硬件：Orange Pi Zero 3（H618，2GB / 4GB 均可，SD 卡 ≥ 8GB）
- 镜像格式：4 GiB raw `.img.xz`（写入 SD 卡后首启自动扩展到整卡）
- 默认账号：`orangepi` / `orangepi`（`root` / `orangepi`）

---

## 下载资产

| 文件 | 说明 |
|---|---|
| `Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3.img.xz` | 系统镜像（220,899,968 字节） |
| `RELEASE_NOTES.md` | 发布说明（含镜像 SHA-256） |

镜像 SHA-256：

```
981538ccd4241f67a038a85b7010a440977f90abc5608fb356328ce7f99a3441  Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3.img.xz
```

> GitHub Release 单文件上限 2 GiB，因此只提供 `.img.xz`，不提供 4 GiB 原始 `.img`。
> 解压后 SHA-256（供参考）：
> `a0c7cf79336574bda929c5cabb918f9fae87919623b07447160195641e215ce6`

---

## 特性

- **全新构建，不是移植**：rootfs 用 `debootstrap` 从 Debian 13.8 (trixie) 官方源生成；不使用厂商镜像
- **引导链**：TF-A v2.16.0（`PLAT=sun50i_h616`）BL31 + 主线 U-Boot v2026.10（`orangepi_zero3_defconfig`），
  写入 SD 卡 8 KiB 偏移；单 ext4 分区起始扇区 8192（4 MiB）；extlinux 启动（5 秒自动引导）
- **内核**：主线 Linux 7.4.0 本地版 `7.4.0-opi1`
  - 启动/挂载关键驱动全部内置：`I2C_MV64XXX`、`MFD_AXP20X`、`MFD_AXP20X_I2C`、`REGULATOR_AXP20X`、
    `REGULATOR_FIXED_VOLTAGE`、`MMC_SUNXI`、`MMC_BLOCK`、`DMA_SUN6I`、`DEVTMPFS_MOUNT`、
    `SERIAL_8250*`、`EXT4_FS` 等
  - 内核参数：`clk_ignore_unused fw_devlink=off cma=256M`
  - 模块去除调试信息安装（`INSTALL_MOD_STRIP=1`），镜像体积明显缩小
- **CPU 调频（DVFS）**
  - `CONFIG_ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM=y`、`CONFIG_CPUFREQ_DT=y`、`CONFIG_NVMEM_SUNXI_SID=y`
    已内置，启动即出现 `cpufreq/policy0`（修复 v1.2 及之前 CPU 固定在约 1008 MHz 的问题）
  - 可选频率 480 / 720 / 936 / 1008 / 1104 / 1200 / 1320 / 1416 MHz（H618 efuse speed0 的主线 OPP 上限 1416 MHz）
  - 实测（旧镜像手动加载模块、1416 MHz）：sysbench 单核 285.92、四核 1144.62 events/s，较 1008 MHz 提升约 40%
- **GPU（Mali-G31 MP2 / Panfrost）可用**
  - `CONFIG_DRM_PANFROST=y`、`CONFIG_SUN50I_H6_PRCM_PPU=y`
  - 修复 7.4 `sun50i-h6-prcm-ppu` always-on 电源域 probe 失败导致 GPU 永久 deferred probe 的问题
  - GPU OPP/DVFS：306–600 MHz，`simple_ondemand`；所有 OPP 目标/最小电压 ≥ 900 mV，与
    AXP313 DCDC1（`vdd-gpu-sys`）最低 900 mV 对齐
  - 用户态 Mesa 25.0.7（Panfrost）、`eglinfo`、`kmscube`、`glmark2-es2-drm`、`mesa-utils`
- **HDMI 输出可用（1080p）**
  - 移植 H616/H618 主线 HDMI 补丁：display-engine / DE33 mixer / TCON TOP / TCON TV / HDMI TX / HDMI PHY
    设备树、Zero3 使能、TCON pad-select、H616 HDMI PHY
  - TCON pad-select 仅在匹配 `allwinner,sun50i-h6-tcon-tv` 的 quirk 上置位，不再无条件写所有 sun4i TCON
  - 禁用 H616 `video-codec` 的 IOMMU 消费者，避免 `sun50i-iommu` master 0 页错误刷屏
  - `card1-HDMI-A-1` 1920x1080，`/dev/fb0`；约 10 秒（随系统启动）出画面
- **系统**：Debian 13.8 server（`/etc/debian_version` = 13.8）
  - 串口 `ttyS0` 115200 控制台（`serial-getty@ttyS0`）
  - SSH（允许 root 登录）；有线网 `end0` 由 `systemd-networkd` DHCP 自动获取（`systemd-resolved` 解析），
    `dwmac-sun8i` / `motorcomm` 通过 `/etc/modules-load.d/ethernet.conf` 开机加载
  - 时间同步：`systemd-timesyncd`（国内 NTP：阿里/腾讯 + Debian pool fallback）+ `fake-hwclock`
  - 时区 `Asia/Shanghai`（`tzdata`），`LANG=C.UTF-8`
  - 首次启动自动扩展根分区：`orangepi-growroot.service`（`growpart` + `resize2fs`，成功后删除标记）
  - 主机名 `orangepizero3`
- **不含**：Wi‑Fi / 蓝牙（无 UWE5622 驱动与固件）、Docker、桌面环境（另有 GNOME 版本）

---

## 烧录

### 方法 A：Etcher（推荐）
1. 下载 `Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3.img.xz`
2. 用 [balenaEtcher](https://etcher.balena.io/) 选择该 `.img.xz` 写入 SD 卡（Etcher 会自动解压并校验）

### 方法 B：命令行（Linux）
```bash
sha256sum Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3.img.xz
# 应输出 981538ccd4241f67a038a85b7010a440977f90abc5608fb356328ce7f99a3441
xzcat Orangepizero3_debian_trixie_13.8_server_linux7.4-v1.3.img.xz \
  | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```
> 把 `sdX` 换成 SD 卡设备（不要带分区号 `p1`）。

---

## 首次启动

1. 插卡、接网线（DHCP）、上电（可选：接 USB-TTL 到板载 3-pin 调试串口，115200 8N1）。
2. 约 10 秒进入 `orangepizero3 login:`。
3. 登录：`orangepi / orangepi`（或 `root / orangepi`）。
4. 首启 `orangepi-growroot.service` 自动将根分区扩展到整张 SD 卡（约数秒）。
5. SSH：串口执行 `ip a` 查看 `end0` 地址，或从路由器找主机名 `orangepizero3`，然后
   `ssh orangepi@<IP>`。

建议首次登录后改密码：

```bash
passwd
sudo passwd root
sudo apt update && sudo apt upgrade -y
```

---

## 验收 / 自检命令

```bash
uname -r                         # 7.4.0-opi1
cat /etc/debian_version          # 13.8
timedatectl | grep 'Time zone'   # Asia/Shanghai
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies
                                 # 480000 720000 ... 1416000
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq
systemctl --failed               # 无失败单元
ip a                             # end0 DHCP 地址
df -h /                          # 已扩展到 SD 卡容量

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

- **v1.3 仅完成静态验收（PASS=107 FAIL=0），未重新烧录实板测试完整启动**；CPU 调频修复已在实板
  （旧 v1.0 镜像手动加载 cpufreq 模块）验证，1416 MHz 下 sysbench 提升约 40%；GPU/HDMI 上板实测报告沿用 v1.1
  （v1.2/v1.3 未改变 GPU/HDMI 渲染路径）。
- 因开发板 efuse speedbin 为 0，主线 OPP 对 speed0 最高只开放 1416 MHz（厂商 6.1 内核跑到约 1509 MHz）；
  按频率归一化后 7.4 与 6.1 性能基本一致。
- **不含 Wi‑Fi / 蓝牙**、Docker；如需请自行安装（板载 UWE5622 需额外驱动与固件）。
- `peglgears` 退出后 panfrost 可能记录一条 teardown page fault（渲染过程中正常，不影响系统）。
- HDMI 画面随系统启动约 10 秒出现（rootfs 挂载后加载 sun4i-drm 模块）。
- Mainline Panfrost 不暴露 GPU busy%，可用 `devfreq` 频率（306–600MHz）与 `debugfs`
  （`/sys/kernel/debug/dri/1800000.gpu/clients`、`gems`）观察 GPU 负载/显存；`nvtop` 会提示
  `Profiling state not available in Panfrost`。
- 内核为本地自编译，不跟随 Debian `linux-image-arm64` 更新；安全更新需重新编译内核。
- GNOME 桌面镜像另有 `releases/gnome-v1.0/`（基于 v1.0 代码线；v1.3 本次未重建 GNOME 镜像）。

---

## v1.3 变更（相对 v1.2）

- **CPU 调频修复**：内核配置将 `CONFIG_ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM`、`CONFIG_CPUFREQ_DT`、
  `CONFIG_NVMEM_SUNXI_SID` 由 `=m` 改为 `=y` 内置。此前启动时模块不自动加载，CPU 固定在约 1008 MHz；
  修复后自动出现 `cpufreq/policy0`（480–1416 MHz）。
- **实板验证**：在旧镜像上手动加载 `sun50i_cpufreq_nvmem` + `cpufreq_dt` 后，1416 MHz 测得
  sysbench 单核 285.92、四核 1144.62 events/s（较 1008 MHz 提升 40.5%），OpenSSL SHA-256 16KB
  417.6→585.7 MB/s；与 Debian 12 + Linux 6.1.31（1509 MHz）按频率归一化后基本持平。
- `02-build-kernel.sh` / `05-verify-image.sh` 增加 cpufreq/nvmem 内置检查，静态验收 PASS=107 FAIL=0。

## v1.2 变更（相对 v1.1）

- **构建安全与隔离**
  - `03/04/05` 在 `unshare --mount --propagation private` 私有挂载命名空间重新执行，移除
    `mount --make-rprivate /` 对宿主挂载表的全局修改；`chroot_umount_env` 逐点校验并回退 lazy umount。
  - 残留挂载改为解析 `/proc/self/mountinfo` 递归检测；rootfs 重建先 `mv` 为 `.old.$$`，成功后再删除。
  - `04` 清理挂载、`e2fsck` 失败路径与 `.img.xz.sha256` 拷贝修复（此前可能残留旧校验文件）。
- **变体与可复现性**
  - 内核配置拆分为 `config-7.4.0-opi1-v0` / `-v1`；v0 不应用补丁且关闭 Panfrost/PPU/DEVFREQ。
  - 补丁应用状态记录在源码树 `.opz3-patches`：v1 幂等应用，v0 按逆序反向撤销。
  - `kernel-<variant>`、`rootfs-<variant>`、`manifest/<variant>`、状态文件全部按变体隔离；
    `04` 校验 rootfs 摘要的 variant 与当前内核 Image SHA-256。
  - 模块安装 `INSTALL_MOD_STRIP=1` 并删除 `build`/`source` 链接；镜像 `.img.xz` 从 1.44 GB 降至 221.8 MB。
- **内核补丁修正**
  - 补丁 0002：GPU OPP 所有目标/最小电压提升到 ≥900 mV，与 AXP313 DCDC1 最小值 900 mV 一致。
  - 补丁 0005：TCON pad-select 改为 quirk 保护，仅 `allwinner,sun50i-h6-tcon-tv` 置位。
  - `01` 支持 `TFA_BUILD_TYPE=release|debug`；`00` preflight 增加 `unshare`/`xzcat`/`depmod`/`patch`/`tar`。
- **rootfs 增强**
  - 安装 `tzdata` 并设置时区 `Asia/Shanghai`、`LANG=C.UTF-8`。
  - 有线网卡驱动 `dwmac-sun8i`、`motorcomm` 写入 `/etc/modules-load.d/ethernet.conf` 开机加载。
  - 新增 `orangepi-growroot.service` 首次启动自动扩容（`cloud-guest-utils`）。
- **静态验收加固（PASS=104 FAIL=0）**
  - 修复 `pipefail` 下 `grep -q` 管道 SIGPIPE 误报；离线 rootfs 符号链接检查不再用宿主 `readlink -f`；
    `video-codec` IOMMU 检查按节点块限定；ext4 UUID 检查修复空格匹配。
  - 新增检查：以太网 DTB/模块、模块加载配置、`tzdata`/时区、growroot 服务与标记、extlinux
    `timeout 50` 与 `cma=256M`、模块目录无 `build`/`source`、GPU OPP ≥900mV、视频节点无 IOMMU。
- **文档**：`SPEC.md` 步骤迁移到 `流程.md` 并修正过时描述；README/流程同步变体、状态与 v1.2 命令。

## v1.1（2026-12-24）
- 新增 `systemd-timesyncd`（国内 NTP）与 `fake-hwclock`：修复无 RTC 电池、开机时间落在构建 epoch
  导致 Debian 仓库签名 `Not live until ...`、`apt update` 失败的问题。

## v1.0（第一完整版本，2026-12-24）
- 首次完整构建：TF-A/U-Boot + Linux 7.4.0-opi1 + Debian 13.8 + GPU + HDMI；快照在 `releases/v1.0/`。

---

## 源码与构建信息

| 组件 | 版本/来源 |
|---|---|
| Linux 内核 | kernel.org `linux-7.4.tar.xz`（7.4.0） |
| 本地内核版本 | `7.4.0-opi1`（`CONFIG_LOCALVERSION="-opi1"`） |
| U-Boot | v2026.10（`orangepi_zero3_defconfig`） |
| TF-A | v2.16.0（`PLAT=sun50i_h616`） |
| rootfs | Debian 13.8 (trixie)，debootstrap arm64 |
| Mesa | 25.0.7（Panfrost） |
| 内核补丁 | `config/kernel/patches/`：PPU always-on 修复、GPU OPP（≥900mV）、H616 display/HDMI 节点、Zero3 HDMI 使能、TCON pad-select（quirk）、H616 HDMI PHY、IOMMU 消费者移除 |

构建脚本与配置（本地项目目录）：`scripts/`（00–05 构建流程）、`config/`（内核配置/补丁、
rootfs 模板、`orangepi-growroot.service`、APT 源）、`README.md`、`SPEC.md`、`GOAL.md`、`流程.md`、
`docs/`、`reports/`。

构建流程（以 v1 为例；`03/04/05` 需要 root）：
```bash
bash scripts/00-preflight.sh
bash scripts/01-build-firmware.sh
bash scripts/02-build-kernel.sh v1
bash scripts/03-build-rootfs.sh v1
bash scripts/04-assemble-image.sh v1
bash scripts/05-verify-image.sh v1
```

静态验收：`reports/verify.log`，`PASS=104 FAIL=0`。

## 致谢 / 参考

- Allwinner H616/H618 HDMI 主线补丁：Barzin Lotfabadi（`BarzinL/h616-hdmi-mainline`）、
  The-going（TCON pad-select / H616 HDMI PHY）、Arun Iyengar（H616 GPU OPP 系列）
- Linux / U-Boot / TF-A / Debian / Mesa 社区
- 内核（GPL-2.0）与各 Debian 软件包遵循各自许可证
