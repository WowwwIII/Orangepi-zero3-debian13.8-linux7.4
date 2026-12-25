# SPEC：Orange Pi Zero 3 全新构建 Debian 13.8 + Linux 7.4

- 目标平台：Orange Pi Zero 3（Allwinner H618，arm64）
- 目标系统：Debian 13.8（Trixie，server）
- 目标内核：Linux 7.4（主线 7.4.0）
- 构建方式：**全新制作**（非移植、非原地升级），rootfs 由 `debootstrap` 从头生成
- 状态：v1.3 构建与静态验收完成（2026-12-25）

---

## 1. 目标

产出一个可烧录 SD 卡、在 Orange Pi Zero 3 上直接启动的全新 Debian 13.8 系统镜像：

1. `Orangepizero3_debian_trixie_13.8_server_linux7.4.img`（4 GiB raw）及 `.img.xz`、`.sha256`；
2. 主线 **Linux 7.4.0** 内核（自编译，含 H618/Zero3 板级支持）；
3. 主线 **U-Boot v2026.10** + **TF-A v2.16.0** BL31 组成的新引导链；
4. 可复现的构建脚本与构建报告（`reports/`）。

### 成功标准

- 板子从 SD 卡冷启动到登录提示符（串口 ttyS0 115200 与 SSH 均可登录）；
- `uname -r` 为 7.4.0 内核（本地版本号形如 `7.4.0-opi1`）；
- `/etc/debian_version` 为 `13.8`，`/etc/os-release` 为 Debian 13 / trixie；
- 有线以太网（YT8531C PHY，`dwmac-sun8i` + `motorcomm` 驱动）、USB、SD 卡、串口正常；
- 无阻塞性 systemd failed 单元；`apt-get update` / `apt-get check` 正常；
- 连续重启与冷启动稳定。

## 2. 范围（明确不包含）

- **不包含 Wi-Fi / 蓝牙**：不需要 UWE5622 驱动、固件、Wi-Fi DTS 补丁和蓝牙 HCI quirk；
- **不包含 Docker**；
- **不包含桌面环境**（仅 server）；
- 不做厂商镜像升级/移植，不保留厂商 6.1.31 内核与 6.12 内核；
- 不追踪 Debian 官方内核安全更新（本地 7.4 内核需按本流程重建）。

## 3. 技术方案

### 3.1 引导链（全新）

| 组件 | 版本 | 说明 |
|---|---|---|
| TF-A | v2.16.0 | `PLAT=sun50i_h616`，产出 `bl31.bin` |
| U-Boot | v2026.10 | `orangepi_zero3_defconfig`，带 `BL31` 编出 `u-boot-sunxi-with-spl.bin` |
| 写入位置 | SD 卡偏移 8 KiB（扇区 16） | 含 SPL（eGON）+ U-Boot proper + BL31 |
| 分区布局 | MBR，单分区 ext4，起始扇区 8192（4 MiB） | 与 H618 BROM 约定一致 |
| 启动入口 | `/boot` 下内核、DTB、uInitrd + `extlinux/extlinux.conf` | `timeout 50`；cmdline 含 `clk_ignore_unused fw_devlink=off cma=256M` |

### 3.2 内核

- 源码：kernel.org 主线 `linux-7.4.tar.xz`（2026-12-20 发布），已下载到 `~/opz3-kernel/linux-7.4`；
- 配置：以上一个项目的 Debian 6.12 arm64 配置为基线，对 7.4 执行 `olddefconfig`，按变体分别保存为
  `config/kernel/config-7.4.0-opi1-v0`（最小系统，不含 GPU/HDMI）与 `config/kernel/config-7.4.0-opi1-v1`
  （GPU + HDMI），并确认启动关键驱动为内置（`=y`）：`I2C_MV64XXX`、`MFD_AXP20X`、`MFD_AXP20X_I2C`、
  `REGULATOR_AXP20X`、`REGULATOR_FIXED_VOLTAGE`、`MMC_SUNXI`、`DMA_SUN6I`、`DEVTMPFS_MOUNT`；
  CPU 调频相关 `ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM`、`CPUFREQ_DT`、`NVMEM_SUNXI_SID` 同样内置（480–1416 MHz）；
- 本地版本：`CONFIG_LOCALVERSION="-opi1"` 写入配置 → `7.4.0-opi1`，脚本用 `make O="$BUILD_DIR" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-` 构建并校验；
- 补丁：`config/kernel/patches/` 共 7 个（PPU always-on 修复、GPU OPP/DCDC1 900mV、H616 display/HDMI 节点、
  Zero3 HDMI 使能、TCON pad-select（quirk 保护）、H616 HDMI PHY、IOMMU 消费者移除）。
  `02-build-kernel.sh` 用源码树内 `.opz3-patches` 标记记录已应用补丁，v0 会反向撤销，v1 幂等应用；
  v0 不应用补丁；
- 模块安装使用 `INSTALL_MOD_STRIP=1` 去除调试信息，rootfs 不保留 `build`/`source` 链接；
- initramfs 压缩固定 gzip；`uInitrd`（legacy image）在 P3 由 `mkimage` 生成。

### 3.2.1 GPU（Mali-G31 / Panfrost）方案

H618 GPU 为 Mali-G31 MP2（Bifrost），主线用 **Panfrost** 驱动，无需固件。7.4 上游已包含
`allwinner,sun50i-h616-mali` 兼容串、GPU DTB 节点（`status = "okay"` + Zero3 的
`mali-supply = <&reg_dcdc1>`）。H618“GPU 长期不可用”的主要原因是电源域链路：

1. **`CONFIG_SUN50I_H6_PRCM_PPU` 默认未开启**：arm64 defconfig 不含该选项，缺少 H616 PRCM
   power-domain provider，GPU 节点引用 `power-domains = <&prcm_ppu 2>` 会永久 deferred probe。
   → 内核配置强制 `CONFIG_SUN50I_H6_PRCM_PPU=y`、`CONFIG_DRM_PANFROST=y`。
2. **7.4 PPU 驱动的 always-on 域缺陷**：`sun50i-h6-prcm-ppu.c` 的 probe 对 PLL/ANA
   （`GENPD_FLAG_ALWAYS_ON`）用 `pm_genpd_init(..., !power_status)`；若上电时某 always-on 域
   读回为 gated，`pm_genpd_init()` 返回 `-EINVAL`，probe 失败并移除已注册域（包括 GPU），
   provider 不注册，panfrost 再次永远 deferred probe（`supplier 7010250.power-controller not ready`）。
   → 需要本地补丁 `config/kernel/patches/0001-...`：
   - 对 `FLAG_PPU_ALWAYS_ON` 域，注册前先执行 power_on，再读状态初始化；
   - 若仍读回 gated，则警告一次并按“已开启”强制注册（不再让 probe 失败）；
   - GPU 域保持正常错误处理。
   - 备用回退（仅当驱动修复意外失败）：从 GPU 节点删除 `power-domains` 属性（可工作但非正规修复）。

配置与用户态：

- 内核：`DRM=y`、`DRM_PANFROST=y`、`SUN50I_H6_PRCM_PPU=y`、`PM_GENERIC_DOMAINS=y`、
  `PM_DEVFREQ=y`、`DEVFREQ_THERMAL=y`、`THERMAL=y`、`REGULATOR_AXP20X=y`、`MFD_AXP20X_I2C=y`、
  `I2C_MV64XXX=y`；
- DTB 验收：解编译 `sun50i-h618-orangepi-zero3.dtb`，确认 `gpu@1800000` 的
  `status = "okay"`、`mali-supply`、`power-domains = <&prcm_ppu 2>`；
- rootfs 安装 Mesa（trixie 25.0.7）：`libgl1-mesa-dri`、`libegl-mesa0`、`libgles2`、`libgbm1`、
  `mesa-utils`、`kmscube`、`glmark2-es2-drm`、`glmark2-data`，可选 `vulkan-tools`、
  `mesa-vulkan-drivers`、`drm-info`；
- 权限：创建 `render` 组并把 `orangepi` 加入 `video,render`，确保 `/dev/dri/renderD128` 可访问；
- 第二阶段（GPU DVFS/温控）：回移 2026-11 的 `sun50i-h616-gpu-opp.dtsi`
  （306–600 MHz，目标/最小电压 900–950 mV，最高 990 mV；补丁 0002 已将原 810–950 mV 全部对齐到
  ≥900 mV）与 `gpu-thermal` cooling map；Zero3 的 GPU 电源轨与 VDD-SYS 共用（AXP313 DCDC1），
  `reg_dcdc1` 最小值保持 900 mV；未做 GPU thermal cooling map，不影响“GPU 可用”。

验收：

- `dmesg | grep -iE 'panfrost|prcm|power.domain'`：无 deferred probe/失败，panfrost 成功绑定；
- `/dev/dri/renderD128`（及 `card0`）存在，`/sys/kernel/debug/dri/*/name` 显示 `panfrost`；
- `kmscube`（接 HDMI 显示器）或 `glmark2-es2-drm` 能输出 `Mali-G31 (Panfrost)` 并完成渲染；
- 可选：`cat /sys/class/devfreq/*/cur_freq` 在 306–600 MHz 间变化。

### 3.3 rootfs

- `debootstrap --arch=arm64 --components=main trixie` 从 Debian 镜像（华为云）构建 Debian 13.8；
  实际安装包清单见 `配置`（含 `systemd-sysv`、`systemd-resolved`、`systemd-timesyncd`、`fake-hwclock`、
  `openssh-server`、`sudo`、`initramfs-tools`、`locales`、`tzdata`、`cloud-guest-utils` 等，未安装 `console-setup`）；
- APT 源：`trixie`、`trixie-updates`、`trixie-security`；
- 账号：`root` 与 `orangepi`（密码沿用 `orangepi`），SSH 开启并允许 root 登录；
- 串口：ttyS0 115200 8N1，控制台登录（systemd serial-getty）；
- 主机名：`orangepizero3`；`LANG=C.UTF-8`；时区 `Asia/Shanghai`（安装 `tzdata`）；
- 有线网卡模块开机加载：`/etc/modules-load.d/ethernet.conf`（`dwmac-sun8i`、`motorcomm`）；
- 首启自动扩展分区到整张 SD 卡：`cloud-guest-utils` + `orangepi-growroot.service`
  （首次启动执行 `growpart /dev/mmcblk0 1` + `resize2fs /dev/mmcblk0p1`，成功后删除 `/etc/orangepi-growroot`）。

### 3.4 镜像组装

- 4 GiB raw 镜像：写入 `u-boot-sunxi-with-spl.bin`（8 KiB 偏移）、写入 MBR、格式化 ext4（固定 UUID）、rsync 写入 rootfs；
- `/boot` 为 rootfs 内普通目录，包含 `Image`（指向 `vmlinuz-7.4.0-opi1`）、`dtb/allwinner/sun50i-h618-orangepi-zero3.dtb`、
  `uInitrd` 与 `extlinux/extlinux.conf`；
- 变体独立：`v0`（最小系统）、`v1`（GPU + HDMI server）、`gnome`（GNOME 桌面），各自使用独立的
  `kernel-*`/`rootfs-*`/`manifest/<variant>`/状态文件；
- `03/04/05` 在 `unshare --mount --propagation private` 的私有挂载命名空间中运行，不污染宿主挂载表，
  残留挂载通过 `/proc/self/mountinfo` 递归检测；
- 输出 `.img`、`.img.xz`、`.sha256` 到 `dist/`。

### 3.5 路径约定

项目目录含空格，构建产物与源码统一放在无空格路径：

| 内容 | 路径 |
|---|---|
| 工作目录（loop 挂载、日志、manifest） | `/var/tmp/opz3-linux7.4-work` |
| 内核源码 | `~/opz3-kernel/linux-7.4` |
| U-Boot 源码 | `~/opz3-kernel/u-boot` |
| TF-A 源码 | `~/opz3-kernel/trusted-firmware-a` |

## 4. 构建阶段

构建阶段、脚本、变体与产物状态统一见 [流程.md](流程.md)。

## 5. 风险与备注

- 主线 U-Boot/内核与 H618 的配合需实板验证（已知社区可用）；
- TF-A/U-Boot 版本为当前最新稳定版，若 H618 平台编译或启动异常，可回退到 U-Boot v2026.07 / TF-A v2.14；
- 项目目录含空格，所有脚本必须正确加引号；内核/U-Boot 编译一律在无空格源码路径执行；
- U-Boot 启动配置已确定为 `extlinux/extlinux.conf`，由 U-Boot 直接加载 `/boot/Image`、`/boot/uInitrd` 与 DTB。
