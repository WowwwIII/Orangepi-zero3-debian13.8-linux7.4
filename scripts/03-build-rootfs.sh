#!/usr/bin/env bash
# P3：debootstrap 构建 Debian 13.8 arm64 rootfs（v0/v1/gnome），
#     配置源、账号、SSH、网络、串口 getty，并安装自编译的 7.4 内核与 initramfs。
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/chroot.sh"
require_root

if [[ -z "${OPZ3_PRIVATE_MNT_NS:-}" ]]; then
    require_cmd unshare
    export OPZ3_PRIVATE_MNT_NS=1
    exec unshare --mount --propagation private -- bash "$(readlink -f "$0")" "$@"
fi

VARIANT="${1:-v0}"
case "$VARIANT" in
    v0)
        KERNEL_VARIANT="v0"
        VARIANT_LABEL="v0-minimal"
        STATE_NAME="rootfs-v0"
        ;;
    v1)
        KERNEL_VARIANT="v1"
        VARIANT_LABEL="v1-gpu"
        STATE_NAME="rootfs-v1"
        ;;
    gnome)
        KERNEL_VARIANT="v1"
        VARIANT_LABEL="gnome"
        STATE_NAME="rootfs-gnome"
        ;;
    *) die "未知变体: $VARIANT（支持 v0|v1|gnome）" ;;
esac

KERNEL_ARTIFACT_DIR="$WORK_DIR/kernel-$KERNEL_VARIANT"
ROOTFS_DIR="$WORK_DIR/rootfs-$VARIANT"
MANIFEST_DIR="$WORK_DIR/manifest/$VARIANT"
ROOTFS="$ROOTFS_DIR"
state_require "kernel-$KERNEL_VARIANT"
require_cmd debootstrap rsync mkimage xz depmod

KSUM="$WORK_DIR/manifest/$KERNEL_VARIANT/kernel-summary-$KERNEL_VARIANT.txt"
[[ -f "$KSUM" ]] || die "缺少内核构建摘要: $KSUM（先执行 02-build-kernel.sh $KERNEL_VARIANT）"
[[ "$(awk -F= '$1 == "variant" { print $2; exit }' "$KSUM")" == "$KERNEL_VARIANT" ]] \
    || die "内核产物变体不匹配: $KSUM"

mkdir -p "$MANIFEST_DIR"
cleanup() {
    chroot_umount_env "$ROOTFS" 2>/dev/null || true
}
trap cleanup EXIT

if mounts_under "$ROOTFS"; then
    log "$ROOTFS 存在残留挂载，尝试卸载"
    findmnt -rn -R "$ROOTFS" || true
    chroot_umount_env "$ROOTFS" 2>/dev/null || true
    if mounts_under "$ROOTFS"; then
        die "$ROOTFS 仍有残留挂载，拒绝清理；请先手工执行 umount -R $ROOTFS"
    fi
fi

OLD_ROOTFS="$ROOTFS.old.$$"
if [[ -e "$ROOTFS" ]]; then
    mv "$ROOTFS" "$OLD_ROOTFS" || die "无法移走 $ROOTFS（可能仍有挂载）"
fi
mkdir -p "$ROOTFS"

log "debootstrap Debian $DEBIAN_VERSION ($DEBIAN_SUITE, $DEBIAN_ARCH)"
debootstrap --arch="$DEBIAN_ARCH" --keyring="$DEBIAN_KEYRING" --components=main \
    "$DEBIAN_SUITE" "$ROOTFS" "$DEBIAN_MIRROR" > "$MANIFEST_DIR/debootstrap.log" 2>&1 \
    || { tail -30 "$MANIFEST_DIR/debootstrap.log"; die "debootstrap 失败"; }

log "写入 APT 源"
sed -e "s|@DEBIAN_MIRROR@|$DEBIAN_MIRROR|g" \
    -e "s|@DEBIAN_SECURITY_MIRROR@|$DEBIAN_SECURITY_MIRROR|g" \
    "$PROJECT_ROOT/config/apt/debian.sources.trixie" > "$ROOTFS/etc/apt/sources.list.d/debian.sources"
rm -f "$ROOTFS/etc/apt/sources.list"

log "挂载 chroot 环境"
chroot_mount_env "$ROOTFS"

log "apt-get update"
chroot_run "$ROOTFS" apt-get update > "$MANIFEST_DIR/apt-update.log" 2>&1

log "apt-get upgrade"
chroot_run "$ROOTFS" apt-get -y --no-install-recommends upgrade > "$MANIFEST_DIR/apt-upgrade.log" 2>&1

log "安装基础软件包"
PKGS=(systemd-sysv systemd-resolved systemd-timesyncd udev kmod dbus openssh-server sudo iproute2 iputils-ping
      initramfs-tools locales ca-certificates vim-tiny less rsync e2fsprogs
      usbutils pciutils procps fake-hwclock tzdata cloud-guest-utils)
if [[ "$VARIANT" == "v1" || "$VARIANT" == "gnome" ]]; then
    # Mali-G31 / Panfrost 用户态（Mesa 25）+ 验证工具
    PKGS+=(libgl1-mesa-dri libegl-mesa0 libgles2 libgbm1 mesa-utils
           kmscube glmark2-es2-drm glmark2-data)
fi
if [[ "$VARIANT" == "gnome" ]]; then
    # GNOME 桌面（Wayland + Panfrost）+ 中文字体 + zram 交换
    PKGS+=(gnome-core gnome-terminal fonts-noto-cjk zram-tools)
fi
chroot_run "$ROOTFS" apt-get -y --no-install-recommends install "${PKGS[@]}" \
    > "$MANIFEST_DIR/apt-install.log" 2>&1 \
    || { tail -30 "$MANIFEST_DIR/apt-install.log"; die "基础包安装失败"; }

log "系统标识、时区与网络/账号配置"
install -m 0644 "$PROJECT_ROOT/config/rootfs/hostname" "$ROOTFS/etc/hostname"
install -m 0644 "$PROJECT_ROOT/config/rootfs/hosts" "$ROOTFS/etc/hosts"
sed -e "s|@ROOTFS_UUID@|$ROOTFS_UUID|g" \
    "$PROJECT_ROOT/config/rootfs/fstab.template" > "$ROOTFS/etc/fstab"
printf 'LANG=C.UTF-8\n' > "$ROOTFS/etc/default/locale"
ln -sfn /usr/share/zoneinfo/Asia/Shanghai "$ROOTFS/etc/localtime"
printf 'Asia/Shanghai\n' > "$ROOTFS/etc/timezone"

# 有线网络：systemd-networkd DHCP（按 Type=ether 匹配，不依赖接口名）
mkdir -p "$ROOTFS/etc/systemd/network"
install -m 0644 "$PROJECT_ROOT/config/rootfs/20-wired.network" \
    "$ROOTFS/etc/systemd/network/20-wired.network"
rm -f "$ROOTFS/etc/resolv.conf"
ln -sfn /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"

# 网卡驱动/PHY 模块开机加载
mkdir -p "$ROOTFS/etc/modules-load.d"
printf 'dwmac-sun8i\nmotorcomm\n' > "$ROOTFS/etc/modules-load.d/ethernet.conf"

# SSH
mkdir -p "$ROOTFS/etc/ssh/sshd_config.d"
install -m 0644 "$PROJECT_ROOT/config/rootfs/10-orangepi-ssh.conf" \
    "$ROOTFS/etc/ssh/sshd_config.d/10-orangepi-ssh.conf"
chroot_run "$ROOTFS" ssh-keygen -A >/dev/null

# initramfs 固定 gzip
mkdir -p "$ROOTFS/etc/initramfs-tools/conf.d"
install -m 0644 "$PROJECT_ROOT/config/rootfs/initramfs-orangepi.conf" \
    "$ROOTFS/etc/initramfs-tools/conf.d/90-orangepi.conf"

# 时间同步：无 RTC 电池，用 fake-hwclock 恢复上次时间 + systemd-timesyncd NTP 校正
mkdir -p "$ROOTFS/etc/systemd/timesyncd.conf.d"
install -m 0644 "$PROJECT_ROOT/config/rootfs/10-orangepi-timesync.conf" \
    "$ROOTFS/etc/systemd/timesyncd.conf.d/10-orangepi.conf"
date -u +'%Y-%m-%d %H:%M:%S' > "$ROOTFS/etc/fake-hwclock.data"

# 首启扩容：growpart + resize2fs（成功后删除 /etc/orangepi-growroot 标记）
install -m 0644 "$PROJECT_ROOT/config/rootfs/orangepi-growroot.service" \
    "$ROOTFS/etc/systemd/system/orangepi-growroot.service"
touch "$ROOTFS/etc/orangepi-growroot"

log "创建账号（root/$ROOT_PASSWORD, $USER_NAME/$USER_PASSWORD）"
printf 'root:%s\n' "$ROOT_PASSWORD" | chroot_run "$ROOTFS" chpasswd
if ! chroot_run "$ROOTFS" getent group render >/dev/null 2>&1; then
    chroot_run "$ROOTFS" groupadd render
fi
chroot_run "$ROOTFS" useradd -m -s /bin/bash -G sudo,video,render "$USER_NAME"
printf '%s:%s\n' "$USER_NAME" "$USER_PASSWORD" | chroot_run "$ROOTFS" chpasswd

if [[ "$VARIANT" == "v1" || "$VARIANT" == "gnome" ]]; then
    log "配置 DRM render 节点权限（render 组）"
    mkdir -p "$ROOTFS/etc/udev/rules.d"
    cat > "$ROOTFS/etc/udev/rules.d/99-dri-render.rules" <<'RULE'
SUBSYSTEM=="drm", KERNEL=="renderD*", GROUP="render", MODE="0660"
SUBSYSTEM=="drm", KERNEL=="card[0-9]*", GROUP="video", MODE="0660"
RULE
fi

log "启用服务（ssh / networkd / resolved / timesyncd / fake-hwclock / growroot / serial-getty@ttyS0）"
chroot_run "$ROOTFS" systemctl enable ssh.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable systemd-networkd.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable systemd-networkd.socket >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable systemd-resolved.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable systemd-timesyncd.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable fake-hwclock-load.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable fake-hwclock-save.timer >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable fake-hwclock-save.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable orangepi-growroot.service >/dev/null 2>&1 || true
chroot_run "$ROOTFS" systemctl enable serial-getty@ttyS0.service >/dev/null 2>&1 || true
if [[ "$VARIANT" == "gnome" ]]; then
    log "启用 GDM3 / graphical.target / zramswap"
    chroot_run "$ROOTFS" systemctl enable gdm3.service >/dev/null 2>&1 || true
    chroot_run "$ROOTFS" systemctl set-default graphical.target >/dev/null 2>&1 || true
    chroot_run "$ROOTFS" systemctl enable zramswap.service >/dev/null 2>&1 || true
fi

log "安装内核 $KERNEL_RELEASE 到 rootfs"
[[ -f "$KERNEL_ARTIFACT_DIR/Image" ]] || die "缺少 $KERNEL_ARTIFACT_DIR/Image"
[[ -d "$KERNEL_ARTIFACT_DIR/stage/lib/modules/$KERNEL_RELEASE" ]] || die "缺少内核模块暂存目录"
mkdir -p "$ROOTFS/boot/dtb-$KERNEL_RELEASE/allwinner" "$ROOTFS/lib/modules"
install -m 0644 "$KERNEL_ARTIFACT_DIR/Image" "$ROOTFS/boot/vmlinuz-$KERNEL_RELEASE"
install -m 0644 "$KERNEL_ARTIFACT_DIR/dtb/allwinner/sun50i-h618-orangepi-zero3.dtb" \
    "$ROOTFS/boot/dtb-$KERNEL_RELEASE/allwinner/sun50i-h618-orangepi-zero3.dtb"
install -m 0644 "$KERNEL_ARTIFACT_DIR/config-7.4.0-opi1" "$ROOTFS/boot/config-$KERNEL_RELEASE"
ln -sfn "vmlinuz-$KERNEL_RELEASE" "$ROOTFS/boot/Image"
ln -sfn "dtb-$KERNEL_RELEASE" "$ROOTFS/boot/dtb"
rsync -a "$KERNEL_ARTIFACT_DIR/stage/lib/modules/$KERNEL_RELEASE/" \
    "$ROOTFS/lib/modules/$KERNEL_RELEASE/"
rm -f "$ROOTFS/lib/modules/$KERNEL_RELEASE/build" \
      "$ROOTFS/lib/modules/$KERNEL_RELEASE/source"

log "depmod + update-initramfs"
depmod -a -b "$ROOTFS" "$KERNEL_RELEASE"
chroot_run "$ROOTFS" update-initramfs -c -k "$KERNEL_RELEASE" \
    > "$MANIFEST_DIR/update-initramfs.log" 2>&1 \
    || { tail -20 "$MANIFEST_DIR/update-initramfs.log"; die "update-initramfs 失败"; }

log "生成 uInitrd（legacy gzip ramdisk）"
mkimage -A arm64 -O linux -T ramdisk -C gzip \
    -d "$ROOTFS/boot/initrd.img-$KERNEL_RELEASE" "$ROOTFS/boot/uInitrd-$KERNEL_RELEASE" \
    > "$MANIFEST_DIR/mkimage.log" 2>&1
ln -sfn "uInitrd-$KERNEL_RELEASE" "$ROOTFS/boot/uInitrd"

log "写入 extlinux.conf"
mkdir -p "$ROOTFS/boot/extlinux"
sed -e "s|@ROOTFS_UUID@|$ROOTFS_UUID|g" -e "s|@KERNEL_RELEASE@|$KERNEL_RELEASE|g" \
    "$PROJECT_ROOT/config/rootfs/extlinux.conf.template" > "$ROOTFS/boot/extlinux/extlinux.conf"

log "清理 apt 缓存与临时文件"
chroot_run "$ROOTFS" apt-get clean >/dev/null 2>&1 || true
rm -rf "$ROOTFS/var/lib/apt/lists/"* "$ROOTFS/var/cache/apt/archives/"*.deb \
       "$ROOTFS/tmp/"* "$ROOTFS/var/tmp/"* "$ROOTFS/usr/bin/qemu-aarch64-static" 2>/dev/null || true

if [[ "$VARIANT" == "gnome" ]]; then
    # /tmp 为 ext4，tmpfiles 的 D! 规则不会自动建 X11 socket 目录，预置避免 GDM/Xwayland 首次启动失败
    mkdir -p "$ROOTFS/tmp/.X11-unix" "$ROOTFS/tmp/.ICE-unix"
    chmod 1777 "$ROOTFS/tmp/.X11-unix" "$ROOTFS/tmp/.ICE-unix"
    chown root:root "$ROOTFS/tmp/.X11-unix" "$ROOTFS/tmp/.ICE-unix"
fi

log "导出包清单"
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W \
    -f='${Package}\t${Version}\t${Status}\n' > "$MANIFEST_DIR/packages.tsv"
cp -a "$ROOTFS/var/lib/dpkg/status" "$MANIFEST_DIR/dpkg-status"

chroot_umount_env "$ROOTFS"
if mounts_under "$ROOTFS"; then
    die "chroot 卸载后仍有残留挂载: $ROOTFS"
fi
trap - EXIT

{
    echo "variant=$VARIANT"
    echo "variant_label=$VARIANT_LABEL"
    echo "kernel_variant=$KERNEL_VARIANT"
    echo "kernel_release=$KERNEL_RELEASE"
    echo "kernel_image_sha256=$(sha256sum "$ROOTFS/boot/vmlinuz-$KERNEL_RELEASE" | awk '{print $1}')"
    echo "dtb_sha256=$(sha256sum "$ROOTFS/boot/dtb-$KERNEL_RELEASE/allwinner/sun50i-h618-orangepi-zero3.dtb" | awk '{print $1}')"
    echo "initrd_sha256=$(sha256sum "$ROOTFS/boot/initrd.img-$KERNEL_RELEASE" | awk '{print $1}')"
    echo "uinitrd_sha256=$(sha256sum "$ROOTFS/boot/uInitrd-$KERNEL_RELEASE" | awk '{print $1}')"
    echo "debian_version=$(cat "$ROOTFS/etc/debian_version" 2>/dev/null || echo unknown)"
    echo "rootfs_size_bytes=$(du -sb "$ROOTFS" | awk '{print $1}')"
} > "$MANIFEST_DIR/rootfs-summary.txt"

if [[ -n "${OLD_ROOTFS:-}" && -e "$OLD_ROOTFS" ]]; then
    rm -rf "$OLD_ROOTFS"
fi

state_mark "$STATE_NAME"
log "P3 完成（$VARIANT_LABEL）: $ROOTFS"
