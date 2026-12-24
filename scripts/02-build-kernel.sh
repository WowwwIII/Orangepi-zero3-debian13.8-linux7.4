#!/usr/bin/env bash
# P2：配置并交叉编译 Linux 7.4 内核、DTB、模块，产出 Image。
# 用法: bash scripts/02-build-kernel.sh [v0|v1]（默认 v0；v1 追加 GPU 配置与 PPU 补丁）
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
state_require preflight
require_cmd make aarch64-linux-gnu-gcc depmod
VARIANT="${1:-v0}"
STATE_NAME="kernel-v0"
if [[ "$VARIANT" == "v1" ]]; then STATE_NAME="kernel"; fi

BUILD_DIR="$KERNEL_ARTIFACT_DIR/linux-build"
STAGE_DIR="$KERNEL_ARTIFACT_DIR/stage"
[[ -f "$KERNEL_SRC_DIR/Makefile" ]] || die "缺少内核源码: $KERNEL_SRC_DIR"
[[ -f "$KERNEL_CONFIG" ]] || die "缺少内核配置: $KERNEL_CONFIG"
mkdir -p "$BUILD_DIR" "$STAGE_DIR"

log "准备内核配置（$KERNEL_CONFIG -> $BUILD_DIR/.config，variant=$VARIANT）"
cp -f "$KERNEL_CONFIG" "$BUILD_DIR/.config"

if [[ "$VARIANT" == "v1" ]]; then
    shopt -s nullglob
    PATCH_DIR="$PROJECT_ROOT/config/kernel/patches"
    for p in "$PATCH_DIR"/*.patch; do
        if patch -p1 --dry-run -d "$KERNEL_SRC_DIR" < "$p" >/dev/null 2>&1; then
            log "应用补丁 $(basename "$p")"
            patch -p1 -d "$KERNEL_SRC_DIR" < "$p" > "$MANIFEST_DIR/patch-$(basename "$p").log" 2>&1
        elif patch -p1 -R --dry-run -d "$KERNEL_SRC_DIR" < "$p" >/dev/null 2>&1; then
            log "补丁已应用 $(basename "$p")"
        else
            die "补丁无法应用: $(basename "$p")"
        fi
    done
    shopt -u nullglob
    # GPU（Mali-G31 / Panfrost）
    "$KERNEL_SRC_DIR/scripts/config" --file "$BUILD_DIR/.config" \
        -e DRM -e DRM_PANFROST -e SUN50I_H6_PRCM_PPU \
        -e PM_GENERIC_DOMAINS -e PM_DEVFREQ -e DEVFREQ_THERMAL -e THERMAL
fi

make -C "$KERNEL_SRC_DIR" O="$BUILD_DIR" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    olddefconfig > "$MANIFEST_DIR/kernel-olddefconfig.log" 2>&1

# 启动/挂载关键选项必须内置
for opt in I2C_MV64XXX MFD_AXP20X MFD_AXP20X_I2C REGULATOR_AXP20X REGULATOR_FIXED_VOLTAGE \
           MMC_SUNXI MMC_BLOCK DMA_SUN6I DEVTMPFS_MOUNT SERIAL_8250 SERIAL_8250_DW \
           SERIAL_8250_CONSOLE EXT4_FS JBD2; do
    grep -q "^CONFIG_$opt=y$" "$BUILD_DIR/.config" || die "内核配置未内置: CONFIG_$opt=y"
done
grep -q '^CONFIG_LOCALVERSION="-opi1"$' "$BUILD_DIR/.config" || die "LOCALVERSION 未设置为 -opi1"
if [[ "$VARIANT" == "v1" ]]; then
    for opt in DRM_PANFROST SUN50I_H6_PRCM_PPU PM_GENERIC_DOMAINS PM_DEVFREQ DEVFREQ_THERMAL THERMAL; do
        grep -q "^CONFIG_$opt=y$" "$BUILD_DIR/.config" || die "GPU 配置未内置: CONFIG_$opt=y"
    done
fi

log "编译内核（Image dtbs modules，-j$(nproc)）"
make -C "$KERNEL_SRC_DIR" O="$BUILD_DIR" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    -j"$(nproc)" Image dtbs modules > "$MANIFEST_DIR/kernel-build.log" 2>&1 \
    || { tail -30 "$MANIFEST_DIR/kernel-build.log"; die "内核编译失败"; }

release="$(make -s -C "$KERNEL_SRC_DIR" O="$BUILD_DIR" ARCH=arm64 kernelrelease)"
[[ "$release" == "$KERNEL_RELEASE" ]] || die "kernelrelease 为 $release，期望 $KERNEL_RELEASE"
log "kernelrelease = $release"

log "安装模块到暂存目录"
rm -rf "$STAGE_DIR"; mkdir -p "$STAGE_DIR"
make -C "$KERNEL_SRC_DIR" O="$BUILD_DIR" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    INSTALL_MOD_PATH="$STAGE_DIR" modules_install > "$MANIFEST_DIR/kernel-modules-install.log" 2>&1

mkdir -p "$KERNEL_ARTIFACT_DIR/dtb/allwinner"
install -m 0644 "$BUILD_DIR/arch/arm64/boot/Image" "$KERNEL_ARTIFACT_DIR/Image"
install -m 0644 "$BUILD_DIR/arch/arm64/boot/dts/allwinner/sun50i-h618-orangepi-zero3.dtb" \
    "$KERNEL_ARTIFACT_DIR/dtb/allwinner/sun50i-h618-orangepi-zero3.dtb"
cp -f "$BUILD_DIR/.config" "$KERNEL_ARTIFACT_DIR/config-7.4.0-opi1"
if [[ "$VARIANT" == "v1" ]]; then
    cp -f "$BUILD_DIR/.config" "$KERNEL_CONFIG"
fi

{
    echo "variant=$VARIANT"
    echo "kernel_release=$release"
    echo "kernel_source=linux-7.4.tar.xz (7.4.0 mainline, kernel.org)"
    sha256sum "$KERNEL_ARTIFACT_DIR/Image" \
              "$KERNEL_ARTIFACT_DIR/dtb/allwinner/sun50i-h618-orangepi-zero3.dtb" \
        | sed "s|/var/tmp/opz3-linux7.4-work/||"
} > "$MANIFEST_DIR/kernel-summary-$VARIANT.txt"

state_mark "$STATE_NAME"
log "P2 完成（$VARIANT）: $KERNEL_ARTIFACT_DIR/Image ($(stat -c %s "$KERNEL_ARTIFACT_DIR/Image") bytes)"
