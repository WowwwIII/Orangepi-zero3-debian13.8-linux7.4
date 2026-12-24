# 目标

## 一句话

为 **Orange Pi Zero 3（Allwinner H618，arm64）** 全新制作一个 **Debian 13.8（Trixie）server + 主线 Linux 7.4** 的可启动 SD 卡镜像，并**彻底解决 H618 GPU 长期不可用的问题**。

## 核心硬性需求：让 H618 GPU 真正可用

> 这是本项目的核心卖点与硬性验收项，**不可跳过、不可降级为“已知问题”**；未通过则整个项目视为未完成。

H618 的 GPU 为 **Mali-G31 MP2（Bifrost）**，主线用开源 **Panfrost** 驱动、无需固件。
7.4 上游已具备 `allwinner,sun50i-h616-mali` 兼容串、DTB 中 GPU 节点已启用并挂接
`mali-supply = <&reg_dcdc1>`，但 H618 长期“GPU 不可用”卡在以下三点，必须逐一解决：

1. **内核配置**：`CONFIG_SUN50I_H6_PRCM_PPU` 不在 arm64 defconfig 中，必须显式开启 `=y`；
   同时 `CONFIG_DRM_PANFROST=y`，以及 `PM_GENERIC_DOMAINS=y`、`PM_DEVFREQ=y`、
   `DEVFREQ_THERMAL=y`、`THERMAL=y`、`REGULATOR_AXP20X=y`、`MFD_AXP20X_I2C=y`、`I2C_MV64XXX=y`。
   （GPU 节点引用 `power-domains = <&prcm_ppu 2>`）
2. **PPU 驱动补丁（必选）**：7.4 的 `sun50i-h6-prcm-ppu.c` 在 probe 时若 PLL/ANA 等
   `GENPD_FLAG_ALWAYS_ON` 域读回 gated，会令 `pm_genpd_init()` 返回 `-EINVAL`，probe 回滚注销
   所有域（含 GPU），导致 provider 注册失败、panfrost 永久 deferred probe（只有 `card0`、
   无 `renderD128`）。必须打补丁：
   - 对 `FLAG_PPU_ALWAYS_ON` 域先执行 power_on 再注册；
   - 若仍读回 gated，则警告一次并强制按“已上电”注册，不再让 probe 失败；
   - GPU 域保持原有错误处理。
   - 备用回退（仅当驱动补丁意外失败）：从 GPU 节点删除 `power-domains` 属性以让 panfrost 绑定。
3. **用户态**：rootfs 安装 Mesa（Panfrost）与 EGL/GLES 用户态：
   `libgl1-mesa-dri`、`libegl-mesa0`、`libgles2`、`libgbm1`、`mesa-utils`、`kmscube`、
   `glmark2-es2-drm`、`glmark2-data`；创建 `render` 组并把 `orangepi` 加入 `video,render`。

**GPU 验收标准（全部满足才算通过）：**

- `dmesg | grep -iE 'panfrost|prcm|power.domain'` 无 deferred probe / 失败，panfrost 成功绑定；
- `/dev/dri/renderD128`（及 `card0`）存在，`/sys/kernel/debug/dri/*/name` 显示 `panfrost`；
- 上板运行 `kmscube`（接 HDMI 显示器）或 `glmark2-es2-drm`，输出
  `Mali-G31 (Panfrost)` 并成功完成渲染（不能回退到 llvmpipe/软件渲染）。
- HDMI 显示输出：`card1-HDMI-A-1` 为 `connected`、`fb0` 存在、1920x1080 可显示；
  `kmscube -D /dev/dri/card1` 与 `glmark2-es2-drm --winsys-options drm-device=/dev/dri/card1`
  能以 Mali-G31 (Panfrost) 渲染到 HDMI 显示器（见 `reports/hdmi-test.txt`）。
  （无显示器时可用 `eglinfo -B` + `EGL_PLATFORM=surfaceless peglgears` 验证 GPU。）

**GPU OPP/DVFS（已在 v1 加入）：** 回移 `sun50i-h616-gpu-opp.dtsi`（306–600 MHz，810–950 mV），
Zero 3 的 `dcdc1`（GPU 电源轨，与 VDD-SYS 共用）最低电压提高到 900 mV；panfrost devfreq
（simple_ondemand）可用。`gpu-thermal` cooling map 仍为可选增强。

**HDMI 输出（已在 v1 加入）：** 移植 H616/H618 主线 HDMI 补丁集（display-engine/mixer/TCON TOP/
TCON TV/HDMI TX/HDMI PHY 设备树节点、Orange Pi Zero 3 使能、TCON pad-select、H616 HDMI PHY），
`card1-HDMI-A-1` 1920x1080 输出可用，kmscube/glmark2 可经 Panfrost 渲染到 HDMI。

## 具体目标

1. **全新制作，不是移植**
   - 不使用、不修改 Orange Pi 厂商镜像；
   - rootfs 用 `debootstrap` 从 Debian 13.8 官方源从头生成；
   - 旧项目的厂商 6.1.31 / 定制 6.12 内核均不保留。

2. **内核：主线 Linux 7.4**
   - 源码来自 kernel.org 的 `linux-7.4.tar.xz`（7.4.0）；
   - 自编译 arm64 内核，本地版本号 `7.4.0-opi1`；
   - H618/Orange Pi Zero 3 的设备树与启动关键驱动使用内核内置（`=y`）；
   - 包含上面的 GPU 必选补丁。

3. **引导：全新主线引导链**
   - TF-A v2.16.0（`PLAT=sun50i_h616`）BL31；
   - 主线 U-Boot v2026.10（`orangepi_zero3_defconfig`）；
   - 生成 `u-boot-sunxi-with-spl.bin` 写入 SD 卡 8 KiB 偏移；
   - 单 ext4 分区，起始扇区 8192（4 MiB）。

4. **系统功能范围**
   - Debian 13.8 server，最小化安装；
   - 账号：`root` 与 `orangepi`（密码 `orangepi`），SSH 开启并允许 root 登录；
   - 串口 ttyS0 115200 控制台可登录；
   - 有线以太网、USB、SD 卡正常；
   - **不包含** Wi-Fi / 蓝牙、Docker、桌面环境。

5. **交付物**
   - `dist/Orangepizero3_debian_trixie_13.8_server_linux7.4.img`（4 GiB，可直接烧录 SD 卡）；
   - `.img.xz` 与 `.sha256`；
   - 可复现构建脚本与构建报告；
   - 上板验收记录。

## 成功标准

**基础启动与系统：**

- 插卡冷启动能一路走到登录提示符（串口与 SSH 均可登录）；
- `uname -r` 为 `7.4.0-opi1`；
- `/etc/debian_version` 为 `13.8`；
- 系统无阻塞性失败服务，`apt-get update` / `apt-get check` 正常；
- 重启与冷启动稳定。

**GPU（硬性，见上）：**

- `/dev/dri/renderD128` 存在，dmesg 中 panfrost 成功绑定（无 deferred probe）；
- `kmscube` 或 `glmark2-es2-drm` 输出 `Mali-G31 (Panfrost)` 并完成渲染（非软件渲染）。
