#!/usr/bin/env bash
# arm64 chroot 辅助函数（依赖 binfmt_misc qemu-aarch64）。

chroot_mount_env() {
    local root="${1:-$ROOTFS_DIR}"
    mkdir -p "$root/proc" "$root/sys" "$root/dev" "$root/dev/pts" "$root/tmp" "$root/run"
    install -m 0755 "$QEMU_BIN" "$root/usr/bin/qemu-aarch64-static"
    mountpoint -q "$root/proc"    || mount -t proc proc "$root/proc"
    mountpoint -q "$root/sys"     || mount -t sysfs sysfs "$root/sys"
    mountpoint -q "$root/dev"     || mount --bind /dev "$root/dev"
    mountpoint -q "$root/dev/pts" || mount --bind /dev/pts "$root/dev/pts"
}

chroot_umount_env() {
    local root="${1:-$ROOTFS_DIR}" m
    for m in "$root/dev/pts" "$root/dev" "$root/sys" "$root/proc"; do
        if mountpoint -q "$m"; then
            umount "$m" || umount -l "$m" || die "卸载失败: $m"
        fi
    done
    rm -f "$root/usr/bin/qemu-aarch64-static"
}

chroot_run() {
    local root="${1:-$ROOTFS_DIR}"; shift
    chroot "$root" /usr/bin/env -i \
        HOME=/root TERM=linux LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive \
        PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
        "$@"
}
