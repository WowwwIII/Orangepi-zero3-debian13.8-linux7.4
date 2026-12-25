#!/usr/bin/env bash
# P1：交叉编译 TF-A BL31 (sun50i_h616) 与主线 U-Boot (orangepi_zero3_defconfig)，
#     产出 u-boot-sunxi-with-spl.bin。
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
state_require preflight
require_cmd make aarch64-linux-gnu-gcc

[[ -f "$TFA_SRC_DIR/contrib/dtc/libfdt/Makefile.libfdt" ]] || die "TF-A 缺少 dtc 子模块"
mkdir -p "$TFA_BUILD_DIR" "$UBOOT_BUILD_DIR" "$MANIFEST_DIR"

TFA_BUILD_TYPE="${TFA_BUILD_TYPE:-release}"
TFA_DEBUG=0
[[ "$TFA_BUILD_TYPE" == "debug" ]] && TFA_DEBUG=1

log "编译 TF-A BL31 ($TF_A_TAG, PLAT=sun50i_h616, $TFA_BUILD_TYPE)"
make -C "$TFA_SRC_DIR" CROSS_COMPILE=aarch64-linux-gnu- PLAT=sun50i_h616 \
    BUILD_BASE="$TFA_BUILD_DIR" DEBUG="$TFA_DEBUG" bl31 -j"$(nproc)" \
    > "$MANIFEST_DIR/tfa-build.log" 2>&1 || { tail -20 "$MANIFEST_DIR/tfa-build.log"; die "TF-A 编译失败"; }
BL31="$TFA_BUILD_DIR/sun50i_h616/$TFA_BUILD_TYPE/bl31.bin"
[[ -f "$BL31" ]] || die "未生成 $BL31"
log "TF-A BL31: $BL31 ($(stat -c %s "$BL31") bytes)"

log "编译 U-Boot ($UBOOT_TAG, $UBOOT_DEFCONFIG)"
make -C "$UBOOT_SRC_DIR" O="$UBOOT_BUILD_DIR" CROSS_COMPILE=aarch64-linux-gnu- \
    "$UBOOT_DEFCONFIG" > "$MANIFEST_DIR/uboot-build.log" 2>&1 || die "U-Boot defconfig 失败"
make -C "$UBOOT_SRC_DIR" O="$UBOOT_BUILD_DIR" CROSS_COMPILE=aarch64-linux-gnu- \
    BL31="$BL31" -j"$(nproc)" >> "$MANIFEST_DIR/uboot-build.log" 2>&1 \
    || { tail -20 "$MANIFEST_DIR/uboot-build.log"; die "U-Boot 编译失败"; }

[[ -f "$UBOOT_WITH_SPL" ]] || die "未生成 $UBOOT_WITH_SPL"
log "U-Boot: $UBOOT_WITH_SPL ($(stat -c %s "$UBOOT_WITH_SPL") bytes)"
{
    echo "tfa_tag=$TF_A_TAG"
    echo "uboot_tag=$UBOOT_TAG"
    echo "defconfig=$UBOOT_DEFCONFIG"
    sha256sum "$BL31" "$UBOOT_WITH_SPL" | sed "s|$HOME/||;s|/var/tmp/||"
} > "$MANIFEST_DIR/firmware-summary.txt"

state_mark firmware
log "P1 完成"
