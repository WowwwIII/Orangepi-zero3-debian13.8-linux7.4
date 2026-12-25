#!/usr/bin/env bash
# P4：组装 SD 镜像：写入 u-boot-sunxi-with-spl.bin、MBR 分区、ext4 根分区。
# 用法: bash scripts/04-assemble-image.sh [v0|v1|gnome]（默认 v0）
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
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
        IMG_NAME="Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img"
        IMG_SIZE="$IMAGE_SIZE_BYTES"
        STATE_NAME="image-$VARIANT"
        ;;
    v1)
        KERNEL_VARIANT="v1"
        IMG_NAME="$OUTPUT_IMAGE"
        IMG_SIZE="$IMAGE_SIZE_BYTES"
        STATE_NAME="image-$VARIANT"
        ;;
    gnome)
        KERNEL_VARIANT="v1"
        IMG_NAME="$GNOME_OUTPUT_IMAGE"
        IMG_SIZE="$GNOME_IMAGE_SIZE_BYTES"
        STATE_NAME="image-$VARIANT"
        ;;
    *) die "未知变体: $VARIANT（支持 v0|v1|gnome）" ;;
esac

ROOTFS_DIR="$WORK_DIR/rootfs-$VARIANT"
KERNEL_ARTIFACT_DIR="$WORK_DIR/kernel-$KERNEL_VARIANT"
MANIFEST_DIR="$WORK_DIR/manifest/$VARIANT"
RSUM="$MANIFEST_DIR/rootfs-summary.txt"

state_require "rootfs-$VARIANT"
require_cmd truncate parted mkfs.ext4 e2fsck losetup rsync dd xz sha256sum

getv() { awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$2"; }
[[ -f "$RSUM" ]] || die "缺少 rootfs 摘要: $RSUM（先执行 03-build-rootfs.sh $VARIANT）"
[[ "$(getv variant "$RSUM")" == "$VARIANT" ]] || die "rootfs 变体不匹配: $(getv variant "$RSUM")"
[[ "$(getv kernel_image_sha256 "$RSUM")" == \
   "$(sha256sum "$KERNEL_ARTIFACT_DIR/Image" | awk '{print $1}')" ]] \
    || die "rootfs 与当前内核产物不一致，请先重跑 03-build-rootfs.sh $VARIANT"

[[ -f "$UBOOT_WITH_SPL" ]] || die "缺少 $UBOOT_WITH_SPL"
[[ -d "$ROOTFS_DIR" ]] || die "缺少 rootfs: $ROOTFS_DIR"
mounts_under "$ROOTFS_DIR" && die "rootfs 仍有残留挂载: $ROOTFS_DIR"

WORK_IMG="$WORK_DIR/$IMG_NAME"
MNT="$WORK_DIR/mnt"
if mounts_under "$MNT"; then
    umount -R "$MNT" || die "无法清理 $MNT 的残留挂载"
fi
rm -f "$WORK_IMG" "$WORK_IMG.xz" "$WORK_IMG.sha256" "$WORK_IMG.xz.sha256"
mkdir -p "$WORK_DIR" "$MNT" "$MANIFEST_DIR" "$DIST_DIR"

log "创建 $IMG_SIZE 字节空白镜像"
truncate -s "$IMG_SIZE" "$WORK_IMG"

log "写入 MBR 分区（起点 4 MiB）"
parted -s "$WORK_IMG" mklabel msdos mkpart primary ext4 4MiB 100%
start="$(sfdisk -d "$WORK_IMG" 2>/dev/null | awk 'index($0, "'"$WORK_IMG"'1 :")==1 {print}' | sed -nE 's/.*start=[[:space:]]*([0-9]+).*/\1/p')"
[[ "$start" == "$ROOTFS_PART_START_SECTOR" ]] || die "分区起点异常: $start"
nparts="$(sfdisk -d "$WORK_IMG" 2>/dev/null | grep -c "start=" || true)"
[[ "$nparts" == "1" ]] || die "应只有 1 个分区，实际 $nparts"

log "写入 U-Boot SPL（偏移 8 KiB，分区表创建之后写入）"
dd if="$UBOOT_WITH_SPL" of="$WORK_IMG" bs=1024 seek=8 conv=notrunc status=none
[[ "$(dd if="$WORK_IMG" bs=1 skip=8196 count=8 status=none)" == "eGON.BT0" ]] \
    || die "SPL eGON.BT0 头未写入正确位置"

log "创建 offset loop 设备并格式化 ext4"
LOOP_DEV="$(losetup --find --show --offset "$ROOTFS_OFFSET_BYTES" "$WORK_IMG")"
cleanup() { umount "$MNT" 2>/dev/null || true; losetup -d "$LOOP_DEV" 2>/dev/null || true; }
trap cleanup EXIT
mkfs.ext4 -F -U "$ROOTFS_UUID" -L rootfs "$LOOP_DEV" > "$MANIFEST_DIR/mkfs.log" 2>&1

log "挂载并写入 rootfs（rsync）"
mount "$LOOP_DEV" "$MNT"
rsync -aHAX --numeric-ids --info=stats2 "$ROOTFS_DIR/" "$MNT/" > "$MANIFEST_DIR/rsync.log" 2>&1
sync
umount "$MNT"
trap - EXIT

log "e2fsck -fn"
e2fsck -fn "$LOOP_DEV" > "$MANIFEST_DIR/e2fsck.log" 2>&1 || { tail -10 "$MANIFEST_DIR/e2fsck.log"; losetup -d "$LOOP_DEV"; die "e2fsck 失败"; }
losetup -d "$LOOP_DEV"

log "生成校验与压缩"
( cd "$WORK_DIR" && sha256sum "$IMG_NAME" > "$IMG_NAME.sha256" )
log "xz 压缩（-T0 -6）"
xz -T0 -6 -f -k "$WORK_IMG"
( cd "$WORK_DIR" && sha256sum "$IMG_NAME.xz" > "$IMG_NAME.xz.sha256" )
cp -f "$WORK_DIR/$IMG_NAME" "$WORK_DIR/$IMG_NAME.xz" "$WORK_DIR/$IMG_NAME.sha256" "$WORK_DIR/$IMG_NAME.xz.sha256" "$DIST_DIR/"

{
    echo "variant=$VARIANT"
    echo "image=$IMG_NAME"
    echo "image_bytes=$(stat -c %s "$WORK_IMG")"
    echo "image_sha256=$(sha256sum "$WORK_IMG" | awk '{print $1}')"
    echo "xz_bytes=$(stat -c %s "$WORK_IMG.xz")"
    echo "xz_sha256=$(sha256sum "$WORK_IMG.xz" | awk '{print $1}')"
    echo "rootfs_uuid=$ROOTFS_UUID"
    echo "partition_start_sector=$ROOTFS_PART_START_SECTOR"
    echo "uboot_offset_bytes=8192"
    echo "uboot_sha256=$(sha256sum "$UBOOT_WITH_SPL" | awk '{print $1}')"
} > "$MANIFEST_DIR/image-summary-$VARIANT.txt"
cp -f "$MANIFEST_DIR/image-summary-$VARIANT.txt" "$MANIFEST_DIR/image-summary.txt"

state_mark "$STATE_NAME"
log "P4 完成: $DIST_DIR/$IMG_NAME"
