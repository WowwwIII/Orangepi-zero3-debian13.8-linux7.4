#!/usr/bin/env bash
# P0：检查宿主工具、源码、binfmt 与磁盘空间。
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

fail=0
check() {
    local msg="$1"; shift
    if "$@" >/dev/null 2>&1; then
        log "OK   $msg"
    else
        log "FAIL $msg"
        fail=1
    fi
}
have_cmd() { command -v "$1" >/dev/null 2>&1; }

log "检查宿主工具"
for c in make aarch64-linux-gnu-gcc flex bison swig mkimage dtc debootstrap \
         qemu-aarch64-static rsync xz xzcat gpg e2fsck mkfs.ext4 losetup sfdisk \
         parted blockdev sha256sum unshare depmod patch tar; do
    check "命令 $c" have_cmd "$c"
done

log "检查源码"
check "Linux 7.4 源码" test -f "$KERNEL_SRC_DIR/Makefile"
check "U-Boot 源码 ($UBOOT_DEFCONFIG)" test -f "$UBOOT_SRC_DIR/configs/$UBOOT_DEFCONFIG"
check "TF-A 源码 (sun50i_h616)" test -d "$TFA_SRC_DIR/plat/allwinner/sun50i_h616"
check "TF-A dtc 子模块" test -f "$TFA_SRC_DIR/contrib/dtc/libfdt/Makefile.libfdt"

log "检查 binfmt (qemu-aarch64)"
check "binfmt qemu-aarch64" test -e /proc/sys/fs/binfmt_misc/qemu-aarch64

log "检查磁盘空间（/var/tmp 需 >= 12 GiB 可用）"
avail_kb="$(df -Pk /var/tmp | awk 'NR==2 {print $4}')"
if (( avail_kb >= 12 * 1024 * 1024 )); then
    log "OK   /var/tmp 可用 $((avail_kb / 1024 / 1024)) GiB"
else
    log "FAIL /var/tmp 可用仅 $((avail_kb / 1024 / 1024)) GiB"
    fail=1
fi

[[ "$fail" -eq 0 ]] || die "preflight 未通过"
mkdir -p "$WORK_DIR" "$MANIFEST_DIR" "$STATE_DIR"
state_mark preflight
log "P0 完成"
