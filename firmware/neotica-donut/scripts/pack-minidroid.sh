#!/usr/bin/env bash
set -euo pipefail

# Packages compiled NeoticaOS 1.6 (AOSP Donut) images into:
#   1. Raw firmware archive under <dist_dir>/NeoticaOS-1.6-donut-firmware-<version>.tar.gz
#   2. MiniDroid APK assets under android-app/app/src/neoticaDonut/assets/images/
#
# Usage:
#   ./firmware/neotica-donut/scripts/pack-minidroid.sh <aosp_dir> [version] [dist_dir]

AOSP_DIR="${1:?Usage: pack-minidroid.sh <aosp_dir> [version] [dist_dir]}"
VERSION="${2:-0.1.0}"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
DIST_DIR="${3:-$ROOT/firmware/neotica-donut/dist}"
ASSETS_DIR="$ROOT/android-app/app/src/neoticaDonut/assets/images"

PRODUCT_OUT="$AOSP_DIR/out/target/product/generic"
KERNEL_SRC="$AOSP_DIR/prebuilt/android-arm/kernel/kernel-qemu"
RAMDISK_SRC="$PRODUCT_OUT/ramdisk.img"
SYSTEM_SRC="$PRODUCT_OUT/system.img"
USERDATA_SRC="$PRODUCT_OUT/userdata.img"
BUILD_PROP_SRC="$PRODUCT_OUT/system/build.prop"

for f in "$KERNEL_SRC" "$RAMDISK_SRC" "$SYSTEM_SRC" "$USERDATA_SRC" "$BUILD_PROP_SRC"; do
    if [ ! -f "$f" ]; then
        echo "ERROR: Missing expected AOSP build artifact: $f" >&2
        exit 1
    fi
done

# Sanity-check YAFFS2 page alignment (2048 B data + 64 B OOB = 2112 B/page)
SYS_BYTES="$(wc -c < "$SYSTEM_SRC" | tr -d ' ')"
if [ "$SYS_BYTES" -le 0 ] || [ $((SYS_BYTES % 2112)) -ne 0 ]; then
    echo "ERROR: system.img size ($SYS_BYTES bytes) is not a valid YAFFS2 image (multiple of 2112 bytes)" >&2
    exit 1
fi

# Verify ramdisk alignment fixup (ARMv5 unaligned access fixup mode = 2)
if ! python3 -c 'import gzip, sys; sys.exit(0 if b"write /proc/cpu/alignment 2" in gzip.decompress(open(sys.argv[1], "rb").read()) else 1)' "$RAMDISK_SRC"; then
    echo "ERROR: ramdisk.img init.rc does not contain 'write /proc/cpu/alignment 2'" >&2
    exit 1
fi

# 1. Stage compressed images into MiniDroid neoticaDonut flavor assets
echo "=== Packing NeoticaOS 1.6 assets into $ASSETS_DIR ==="
rm -rf "$ASSETS_DIR"
mkdir -p "$ASSETS_DIR"
cp "$KERNEL_SRC" "$ASSETS_DIR/kernel-qemu"
cp "$RAMDISK_SRC" "$ASSETS_DIR/ramdisk.img"
gzip -6 -c "$SYSTEM_SRC" > "$ASSETS_DIR/system.img.z"
gzip -6 -c "$USERDATA_SRC" > "$ASSETS_DIR/userdata.img.z"
ls -lh "$ASSETS_DIR"

# 2. Create standalone raw NeoticaOS firmware archive
echo "=== Packaging standalone NeoticaOS 1.6 firmware bundle ($VERSION) ==="
mkdir -p "$DIST_DIR"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

BUNDLE_NAME="NeoticaOS-1.6-donut-firmware-${VERSION}"
BUNDLE_DIR="$STAGE/$BUNDLE_NAME"
mkdir -p "$BUNDLE_DIR"

cp "$KERNEL_SRC" "$BUNDLE_DIR/kernel-qemu"
cp "$RAMDISK_SRC" "$BUNDLE_DIR/ramdisk.img"
cp "$SYSTEM_SRC" "$BUNDLE_DIR/system.img"
cp "$USERDATA_SRC" "$BUNDLE_DIR/userdata.img"
cp "$BUILD_PROP_SRC" "$BUNDLE_DIR/build.prop"

cat > "$BUNDLE_DIR/MANIFEST.txt" <<EOF
Firmware: NeoticaOS 1.6 (Donut)
Ecosystem: Neotica Retro Ecosystem
Version: ${VERSION}
AOSP Base: android-1.6_r2
Target Machine: Goldfish ARM926EJ-S (MiniDroid QEMU 11)
Files:
  - kernel-qemu   (AOSP prebuilt Goldfish ARM kernel)
  - ramdisk.img   (initrd with ARM alignment fixup)
  - system.img    (YAFFS2 2048+64B custom AOSP /system)
  - userdata.img  (YAFFS2 initial /data)
  - build.prop    (NeoticaOS system properties)
EOF

(cd "$BUNDLE_DIR" && sha256sum kernel-qemu ramdisk.img system.img userdata.img build.prop > SHA256SUMS.txt)

ARCHIVE_PATH="$DIST_DIR/${BUNDLE_NAME}.tar.gz"
tar -C "$STAGE" -czf "$ARCHIVE_PATH" "$BUNDLE_NAME"
cp "$BUILD_PROP_SRC" "$DIST_DIR/build.prop"
(cd "$DIST_DIR" && sha256sum "$(basename "$ARCHIVE_PATH")" > "SHA256SUMS-firmware.txt")

echo "=== Standalone firmware ready: $ARCHIVE_PATH ==="
ls -lh "$ARCHIVE_PATH"
