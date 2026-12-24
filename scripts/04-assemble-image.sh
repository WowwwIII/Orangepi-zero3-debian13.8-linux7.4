#!/usr/bin/env bash
# P4：组装 4 GiB SD 镜像：写入 u-boot-sunxi-with-spl.bin、MBR 分区、ext4 根分区。
# 用法: bash scripts/04-assemble-image.sh [v0|v1]（默认 v0）
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
require_root
VARIANT="${1:-v0}"
if [[ "$VARIANT" == "v0" ]]; then
    state_require rootfs-v0
    IMG_NAME="Orangepizero3_debian_trixie_13.8_server_linux7.4-v0.img"
    IMG_SIZE="$IMAGE_SIZE_BYTES"
    STATE_NAME="image-v0"
elif [[ "$VARIANT" == "gnome" ]]; then
    state_require rootfs-gnome
    IMG_NAME="$GNOME_OUTPUT_IMAGE"
    IMG_SIZE="$GNOME_IMAGE_SIZE_BYTES"
    STATE_NAME="image-gnome"
else
    state_require rootfs
    IMG_NAME="$OUTPUT_IMAGE"
    IMG_SIZE="$IMAGE_SIZE_BYTES"
    STATE_NAME="image"
fi
require_cmd truncate parted mkfs.ext4 e2fsck losetup rsync dd xz sha256sum

[[ -f "$UBOOT_WITH_SPL" ]] || die "缺少 $UBOOT_WITH_SPL"
[[ -d "$ROOTFS_DIR" ]] || die "缺少 rootfs"
findmnt -rn "$ROOTFS_DIR" >/dev/null 2>&1 && die "rootfs 仍挂载"
findmnt -rn "$WORK_DIR/mnt" >/dev/null 2>&1 && umount "$WORK_DIR/mnt" || true

WORK_IMG="$WORK_DIR/$IMG_NAME"
MNT="$WORK_DIR/mnt"
rm -f "$WORK_IMG" "$WORK_IMG.xz" "$WORK_IMG.sha256"
mkdir -p "$WORK_DIR" "$MNT" "$MANIFEST_DIR"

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
mkdir -p "$DIST_DIR"
( cd "$WORK_DIR" && sha256sum "$IMG_NAME" > "$IMG_NAME.sha256" )
log "xz 压缩（-T0 -6）"
xz -T0 -6 -f -k "$WORK_IMG"
( cd "$WORK_DIR" && sha256sum "$IMG_NAME.xz" > "$IMG_NAME.xz.sha256" )
cp -f "$WORK_DIR/$IMG_NAME" "$WORK_DIR/$IMG_NAME.xz" "$WORK_DIR/$IMG_NAME.sha256" "$DIST_DIR/"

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
