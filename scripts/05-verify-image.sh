#!/usr/bin/env bash
# P5：对输出镜像做只读静态验收。
# 用法: bash scripts/05-verify-image.sh [v0|v1|gnome]（默认 v0）
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
require_root

if [[ -z "${OPZ3_PRIVATE_MNT_NS:-}" ]]; then
    require_cmd unshare
    export OPZ3_PRIVATE_MNT_NS=1
    exec unshare --mount --propagation private -- bash "$(readlink -f "$0")" "$@"
fi

VARIANT="${1:-v0}"
if [[ "$VARIANT" == "v0" ]]; then
    IMG_NAME="Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img"
    IMG_SIZE="$IMAGE_SIZE_BYTES"
    LOG="$PROJECT_ROOT/reports/verify-v0.log"
    STATE_NAME="verify-v0"
elif [[ "$VARIANT" == "gnome" ]]; then
    IMG_NAME="$GNOME_OUTPUT_IMAGE"
    IMG_SIZE="$GNOME_IMAGE_SIZE_BYTES"
    LOG="$PROJECT_ROOT/reports/verify-gnome.log"
    STATE_NAME="verify-gnome"
elif [[ "$VARIANT" == "v1" ]]; then
    IMG_NAME="$OUTPUT_IMAGE"
    IMG_SIZE="$IMAGE_SIZE_BYTES"
    LOG="$PROJECT_ROOT/reports/verify.log"
    STATE_NAME="verify-v1"
else
    die "未知变体: $VARIANT（支持 v0|v1|gnome）"
fi
MANIFEST_DIR="$WORK_DIR/manifest/$VARIANT"
IMG="$DIST_DIR/$IMG_NAME"
[[ -f "$IMG" ]] || die "缺少镜像: $IMG（先执行 04-assemble-image.sh $VARIANT）"
require_cmd losetup mount dtc mkimage sha256sum sfdisk

MNT="$WORK_DIR/verify-mnt"
mkdir -p "$MNT" "$PROJECT_ROOT/reports" "$MANIFEST_DIR"
PASS=0; FAIL=0
ck() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf 'PASS  %s\n' "$name"; PASS=$((PASS + 1))
    else
        printf 'FAIL  %s\n' "$name"; FAIL=$((FAIL + 1))
    fi
}
ck_not() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf 'FAIL  %s\n' "$name"; FAIL=$((FAIL + 1))
    else
        printf 'PASS  %s\n' "$name"; PASS=$((PASS + 1))
    fi
}
str_in_file() { grep -qF -- "$2" "$1"; }
video_codec_has_iommus() {
    awk '
        /video-codec@/ { f = 1; d = 0; seen = 0 }
        f {
            if (seen && /iommus/) found = 1
            o = gsub(/{/, "{"); c = gsub(/}/, "}"); d += o - c
            if (o > 0) seen = 1
            if (seen && d == 0) exit
        }
        END { exit !found }
    ' "$WORK_DIR/verify-dtb.dts"
}
gpu_opp_below_900mv() {
    awk '/opp-table-gpu/{f=1} f&&/opp-microvolt =/{print} f&&/^\t};/{exit}' \
        "$WORK_DIR/verify-dtb.dts" | grep -E 'opp-microvolt = <0x[0-9a-c]'
}

exec > >(tee "$LOG") 2>&1

log "静态验收 start: $IMG ($VARIANT)"

# ---------- 原始镜像层 ----------
ck "镜像大小 = $IMG_SIZE" test "$(stat -c %s "$IMG")" -eq "$IMG_SIZE"
ck "MBR 签名 0x55AA" bash -c "test \"\$(dd if='$IMG' bs=1 skip=510 count=2 status=none | od -An -tx1 | tr -d ' \n')\" = 55aa"
ck "SPL eGON.BT0 @ 8196" test "$(dd if="$IMG" bs=1 skip=8196 count=8 status=none)" = "eGON.BT0"
ck "U-Boot 横幅 @ 前 2MiB" bash -c "dd if='$IMG' bs=1M count=2 status=none | strings | grep -F 'U-Boot 20' >/dev/null"
ck "仅 1 个 MBR 分区" bash -c "test \"\$(sfdisk -d '$IMG' 2>/dev/null | grep -c 'start=')\" = 1"
ck "分区起点扇区 = 8192" bash -c "sfdisk -d '$IMG' 2>/dev/null | grep -Eq 'start= *8192'"

if mounts_under "$MNT"; then
    umount -R "$MNT" || die "无法清理残留挂载: $MNT"
fi
LOOP_DEV="$(losetup --find --show --read-only --offset "$ROOTFS_OFFSET_BYTES" "$IMG")"
cleanup() { umount "$MNT" 2>/dev/null || true; losetup -d "$LOOP_DEV" 2>/dev/null || true; }
trap cleanup EXIT
ck "ext4 UUID = $ROOTFS_UUID" bash -c "dumpe2fs -h '$LOOP_DEV' 2>/dev/null | grep -Eq 'Filesystem UUID: +$ROOTFS_UUID'"
mount -o ro "$LOOP_DEV" "$MNT"

# ---------- 启动链 ----------
ck "vmlinuz-$KERNEL_RELEASE 存在" test -f "$MNT/boot/vmlinuz-$KERNEL_RELEASE"
ck "/boot/Image -> vmlinuz-$KERNEL_RELEASE" test "$(readlink "$MNT/boot/Image")" = "vmlinuz-$KERNEL_RELEASE"
ck "内核 Image 含版本 7.4.0-opi1" grep -aqF -- 'Linux version 7.4.0-opi1' "$MNT/boot/vmlinuz-$KERNEL_RELEASE"
DTB="$MNT/boot/dtb-$KERNEL_RELEASE/allwinner/sun50i-h618-orangepi-zero3.dtb"
ck "DTB 存在" test -f "$DTB"
dtc -I dtb -O dts "$DTB" > "$WORK_DIR/verify-dtb.dts" 2>/dev/null
ck "DTB stdout-path = serial0" grep -q 'stdout-path = "serial0:115200n8"' "$WORK_DIR/verify-dtb.dts"
ck "DTB uart0 status okay" bash -c "awk '/uart@5000000|serial@5000000/{f=1} f&&/status = \"okay\"/{found=1} END{exit !found}' '$WORK_DIR/verify-dtb.dts'"
ck "DTB mmc0 status okay" bash -c "awk '/mmc@4020000/{f=1} f&&/status = \"okay\"/{found=1} END{exit !found}' '$WORK_DIR/verify-dtb.dts'"
ck "DTB AXP313 PMIC 节点存在" grep -q 'axp313a' "$WORK_DIR/verify-dtb.dts"
ck "DTB ethernet@5020000 status okay" bash -c "awk '/ethernet@5020000/{f=1} f&&/status = \"okay\"/{found=1} END{exit !found}' '$WORK_DIR/verify-dtb.dts'"
ck "initrd.img-$KERNEL_RELEASE 存在" test -f "$MNT/boot/initrd.img-$KERNEL_RELEASE"
ck "/boot/uInitrd -> uInitrd-$KERNEL_RELEASE" test "$(readlink "$MNT/boot/uInitrd")" = "uInitrd-$KERNEL_RELEASE"
ck "uInitrd 为 gzip legacy ramdisk" bash -c "mkimage -l '$MNT/boot/uInitrd-$KERNEL_RELEASE' | grep -F 'RAMDisk Image (gzip compressed)' >/dev/null"
ck "extlinux.conf 存在" test -f "$MNT/boot/extlinux/extlinux.conf"
for pat in 'kernel /boot/Image' 'initrd /boot/uInitrd' \
           'fdt /boot/dtb/allwinner/sun50i-h618-orangepi-zero3.dtb' \
           "root=UUID=$ROOTFS_UUID" 'console=ttyS0,115200' 'rootfstype=ext4' 'clk_ignore_unused' 'fw_devlink=off' \
           'timeout 50' 'cma=256M'; do
    ck "extlinux.conf: $pat" str_in_file "$MNT/boot/extlinux/extlinux.conf" "$pat"
done
ck "内核模块目录存在" test -f "$MNT/lib/modules/$KERNEL_RELEASE/modules.dep"
ck "模块 dwmac-sun8i 存在" bash -c "compgen -G '$MNT/lib/modules/$KERNEL_RELEASE/kernel/drivers/net/ethernet/stmicro/stmmac/dwmac-sun8i.ko*' >/dev/null"
ck "模块 motorcomm 存在" bash -c "compgen -G '$MNT/lib/modules/$KERNEL_RELEASE/kernel/drivers/net/phy/motorcomm.ko*' >/dev/null"
ck "模块目录无 build/source 链接" bash -c "test ! -e '$MNT/lib/modules/$KERNEL_RELEASE/build' && test ! -e '$MNT/lib/modules/$KERNEL_RELEASE/source'"
ck "网卡模块开机加载配置" str_in_file "$MNT/etc/modules-load.d/ethernet.conf" "dwmac-sun8i"

for opt in I2C_MV64XXX MFD_AXP20X MFD_AXP20X_I2C REGULATOR_AXP20X REGULATOR_FIXED_VOLTAGE \
           MMC_SUNXI MMC_BLOCK DMA_SUN6I DEVTMPFS_MOUNT SERIAL_8250 SERIAL_8250_DW \
           SERIAL_8250_CONSOLE EXT4_FS JBD2 \
           ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM CPUFREQ_DT NVMEM_SUNXI_SID; do
    ck "内核配置 $opt=y" str_in_file "$MNT/boot/config-$KERNEL_RELEASE" "CONFIG_$opt=y"
done

# ---------- rootfs ----------
ck "debian_version = 13.8" test "$(cat "$MNT/etc/debian_version")" = "13.8"
ck "os-release: ID=debian" str_in_file "$MNT/etc/os-release" "ID=debian"
ck "os-release: VERSION_CODENAME=trixie" str_in_file "$MNT/etc/os-release" "VERSION_CODENAME=trixie"
ck "os-release: VERSION_ID=\"13\"" str_in_file "$MNT/etc/os-release" 'VERSION_ID="13"'
ck "hostname = orangepizero3" test "$(cat "$MNT/etc/hostname")" = "orangepizero3"
ck "时区 Asia/Shanghai" test "$(readlink "$MNT/etc/localtime")" = "/usr/share/zoneinfo/Asia/Shanghai"
ck "fstab 含根分区 UUID" str_in_file "$MNT/etc/fstab" "UUID=$ROOTFS_UUID"
ck "initramfs COMPRESS=gzip" str_in_file "$MNT/etc/initramfs-tools/conf.d/90-orangepi.conf" "COMPRESS=gzip"
ck "initramfs MODULES=list" str_in_file "$MNT/etc/initramfs-tools/conf.d/90-orangepi.conf" "MODULES=list"
ck "root 用户存在" grep -q '^root:' "$MNT/etc/passwd"
ck "orangepi 用户存在" grep -q '^orangepi:' "$MNT/etc/passwd"
ck "root 有密码哈希" bash -c "awk -F: '\$1==\"root\" && length(\$2)>10{found=1} END{exit !found}' '$MNT/etc/shadow'"
ck "orangepi 有密码哈希" bash -c "awk -F: '\$1==\"orangepi\" && length(\$2)>10{found=1} END{exit !found}' '$MNT/etc/shadow'"
ck "orangepi 在 sudo/video/render 组" bash -c "for g in sudo video render; do grep -q \"^\$g:.*orangepi\" '$MNT/etc/group' || exit 1; done"
ck "ssh PermitRootLogin yes" str_in_file "$MNT/etc/ssh/sshd_config.d/10-orangepi-ssh.conf" "PermitRootLogin yes"
ck "ssh.service 已启用" bash -c "test -L '$MNT/etc/systemd/system/multi-user.target.wants/ssh.service' || test -L '$MNT/etc/systemd/system/ssh.service.wants/sshd.service' || ls '$MNT/etc/systemd/system/'*/wants/ssh.service >/dev/null 2>&1"
ck "networkd 已启用" test -L "$MNT/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
ck "resolved 已启用" bash -c "ls '$MNT'/etc/systemd/system/*.wants/systemd-resolved.service >/dev/null 2>&1"
ck "wired.network 存在" test -f "$MNT/etc/systemd/network/20-wired.network"
ck "serial-getty@ttyS0 已启用" test -L "$MNT/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"
ck "growroot 服务已启用" bash -c "ls '$MNT'/etc/systemd/system/*.wants/orangepi-growroot.service >/dev/null 2>&1"
ck "growroot 标记存在" test -f "$MNT/etc/orangepi-growroot"
ck "已安装包 systemd-timesyncd" grep -q '^systemd-timesyncd	' "$MANIFEST_DIR/packages.tsv"
ck "已安装包 fake-hwclock" grep -q '^fake-hwclock	' "$MANIFEST_DIR/packages.tsv"
ck "已安装包 tzdata" grep -q '^tzdata	' "$MANIFEST_DIR/packages.tsv"
ck "已安装包 cloud-guest-utils" grep -q '^cloud-guest-utils	' "$MANIFEST_DIR/packages.tsv"
ck "timesyncd 使用国内 NTP" str_in_file "$MNT/etc/systemd/timesyncd.conf.d/10-orangepi.conf" "ntp.aliyun.com"
ck "fake-hwclock 初始时间已写入" bash -c "test -s '$MNT/etc/fake-hwclock.data'"
ck "fake-hwclock-load 已启用" bash -c "ls '$MNT'/etc/systemd/system/*.wants/fake-hwclock-load.service >/dev/null 2>&1"
ck "fake-hwclock-save.timer 已启用" bash -c "ls '$MNT'/etc/systemd/system/*.wants/fake-hwclock-save.timer >/dev/null 2>&1"
ck "timesyncd 已启用" bash -c "ls '$MNT'/etc/systemd/system/*.wants/systemd-timesyncd.service >/dev/null 2>&1"
ck "rootfs 无残留 qemu-aarch64-static" test ! -e "$MNT/usr/bin/qemu-aarch64-static"

# ---------- v1 GPU 追加 ----------
if [[ "$VARIANT" == "v1" || "$VARIANT" == "gnome" ]]; then
    ck "内核配置 DRM_PANFROST=y" str_in_file "$MNT/boot/config-$KERNEL_RELEASE" "CONFIG_DRM_PANFROST=y"
    ck "内核配置 SUN50I_H6_PRCM_PPU=y" str_in_file "$MNT/boot/config-$KERNEL_RELEASE" "CONFIG_SUN50I_H6_PRCM_PPU=y"
    ck "DTB GPU status okay" bash -c "awk '/gpu@1800000/{f=1} f&&/status = \"okay\"/{found=1} END{exit !found}' '$WORK_DIR/verify-dtb.dts'"
    ck "DTB GPU mali-supply" bash -c "awk '/gpu@1800000/{f=1} f&&/mali-supply/{found=1} END{exit !found}' '$WORK_DIR/verify-dtb.dts'"
    ck "DTB GPU power-domains" bash -c "awk '/gpu@1800000/{f=1} f&&/power-domains/{found=1} END{exit !found}' '$WORK_DIR/verify-dtb.dts'"
    ck "DTB GPU OPP table" grep -q 'opp-table-gpu' "$WORK_DIR/verify-dtb.dts"
    ck_not "DTB GPU OPP 电压 >= 900mV" gpu_opp_below_900mv
    ck "DTB DCDC1 最低电压 900mV" grep -q 'regulator-min-microvolt = <0xdbba0>' "$WORK_DIR/verify-dtb.dts"
    for pkg in libgl1-mesa-dri libegl-mesa0 libgles2 libgbm1 kmscube glmark2-es2-drm; do
        ck "已安装包 $pkg" grep -q "^$pkg	" "$MANIFEST_DIR/packages.tsv"
    done
    ck "panfrost_dri.so 存在" bash -c "ls '$MNT'/usr/lib/*/dri/panfrost_dri.so >/dev/null 2>&1 || ls '$MNT'/usr/lib/dri/panfrost_dri.so >/dev/null 2>&1"
    # HDMI 输出（H616 HDMI 补丁）
    ck "DTB display-engine 存在" grep -q 'display-engine' "$WORK_DIR/verify-dtb.dts"
    ck "DTB hdmi@6000000 存在" grep -q 'hdmi@6000000' "$WORK_DIR/verify-dtb.dts"
    ck "DTB hdmi-phy@6010000 存在" grep -q 'hdmi-phy@6010000' "$WORK_DIR/verify-dtb.dts"
    ck "DTB tcon-top 存在" grep -q 'tcon-top@6510000' "$WORK_DIR/verify-dtb.dts"
    ck "模块 sun4i-tcon.ko.xz 存在" test -f "$MNT/lib/modules/$KERNEL_RELEASE/kernel/drivers/gpu/drm/sun4i/sun4i-tcon.ko.xz"
    ck "模块 sun8i-drm-hdmi.ko.xz 存在" test -f "$MNT/lib/modules/$KERNEL_RELEASE/kernel/drivers/gpu/drm/sun4i/sun8i-drm-hdmi.ko.xz"
    ck "modules.dep 含 sun8i-drm-hdmi" grep -q 'sun8i-drm-hdmi' "$MNT/lib/modules/$KERNEL_RELEASE/modules.dep"
    ck_not "DTB video-codec 无 iommus 属性" video_codec_has_iommus
fi

# ---------- gnome 桌面追加 ----------
if [[ "$VARIANT" == "gnome" ]]; then
    for pkg in gnome-core gnome-shell gdm3 libmutter-16-0 gnome-terminal xwayland fonts-noto-cjk zram-tools; do
        ck "已安装包 $pkg" grep -q "^$pkg	" "$MANIFEST_DIR/packages.tsv"
    done
    ck "gnome-shell 可执行" test -x "$MNT/usr/bin/gnome-shell"
    ck "display-manager -> gdm3" bash -c "readlink '$MNT/etc/systemd/system/display-manager.service' | grep -F gdm3 >/dev/null"
    ck "default.target = graphical" bash -c "readlink '$MNT/etc/systemd/system/default.target' | grep -F graphical.target >/dev/null"
    ck "graphical.target 单元存在" test -f "$MNT/usr/lib/systemd/system/graphical.target"
    ck "zramswap 已启用" bash -c "ls '$MNT'/etc/systemd/system/*.wants/zramswap.service >/dev/null 2>&1"
    ck "gdm3 daemon.conf 存在" test -f "$MNT/etc/gdm3/daemon.conf"
    ck "x11-common 已安装" grep -q '^x11-common	' "$MANIFEST_DIR/packages.tsv"
    ck "/tmp/.X11-unix 存在且 1777" bash -c "test \"\$(stat -c '%a' '$MNT/tmp/.X11-unix')\" = 1777"
    ck "/tmp/.ICE-unix 存在且 1777" bash -c "test \"\$(stat -c '%a' '$MNT/tmp/.ICE-unix')\" = 1777"
fi

cleanup
trap - EXIT
log "静态验收结果: PASS=$PASS FAIL=$FAIL"
{
    echo "date=$(date -Iseconds)"
    echo "variant=$VARIANT"
    echo "image=$IMG_NAME"
    echo "image_sha256=$(sha256sum "$IMG" | awk '{print $1}')"
    echo "pass=$PASS"
    echo "fail=$FAIL"
} > "$MANIFEST_DIR/verify-summary-$VARIANT.txt"
[[ "$FAIL" -eq 0 ]] || die "静态验收存在失败项（$FAIL）"
state_mark "$STATE_NAME"
log "P5 完成（$VARIANT）"
