#!/usr/bin/env bash
set -euo pipefail

# Validates compiled NeoticaOS AOSP firmware images and packages them into a
# standalone GitHub Release archive matching the MiniDroid integration contract:
#   - <dist_dir>/NeoticaOS-<android_ver>-<slug>-firmware-<version>.tar.gz
#   - <dist_dir>/build.prop
#   - <dist_dir>/SHA256SUMS.txt
#
# Usage:
#   ./scripts/pack-firmware.sh <target> <aosp_dir> [version] [dist_dir]
# Example:
#   ./scripts/pack-firmware.sh donut-1.6 work/donut-1.6/aosp 0.1.0 dist

TARGET="${1:?Usage: pack-firmware.sh <target> <aosp_dir> [version] [dist_dir]}"
AOSP_DIR="${2:?Usage: pack-firmware.sh <target> <aosp_dir> [version] [dist_dir]}"
VERSION="${3:-0.1.0}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${4:-$ROOT/dist}"
TARGET_ENV="$ROOT/targets/$TARGET/target.env"

if [ ! -f "$TARGET_ENV" ]; then
    echo "ERROR: Unknown target '$TARGET' (missing $TARGET_ENV)" >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$TARGET_ENV"

PRODUCT_OUT="$AOSP_DIR/out/target/product/$PRODUCT_DEVICE"
KERNEL_SRC="$AOSP_DIR/$KERNEL_RELPATH"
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

# Validate system.img and userdata.img format
case "${SYSTEM_IMAGE_FORMAT:-yaffs2}" in
    yaffs2)
        for img_name in system.img userdata.img; do
            img_path="$PRODUCT_OUT/$img_name"
            img_bytes="$(wc -c < "$img_path" | tr -d ' ')"
            if [ "$img_bytes" -le 0 ] || [ $((img_bytes % 2112)) -ne 0 ]; then
                echo "ERROR: $img_name size ($img_bytes bytes) is not a valid YAFFS2 image (multiple of 2112 bytes)" >&2
                exit 1
            fi
        done
        ;;
    ext4)
        for img_name in system.img userdata.img; do
            img_path="$PRODUCT_OUT/$img_name"
            if ! python3 -c '
import struct, sys
with open(sys.argv[1], "rb") as f:
    f.seek(1080)
    magic = struct.unpack("<H", f.read(2))[0]
sys.exit(0 if magic == 0xEF53 else 1)
' "$img_path"; then
                echo "ERROR: $img_name does not contain a valid ext4 superblock (0xEF53 at offset 1080)" >&2
                exit 1
            fi
        done
        ;;
    *)
        echo "ERROR: Unsupported SYSTEM_IMAGE_FORMAT '${SYSTEM_IMAGE_FORMAT}'" >&2
        exit 1
        ;;
esac

# Verify ramdisk alignment fixup via Python gzip (avoids SIGPIPE under pipefail)
if [ "${CHECK_RAMDISK_ALIGNMENT:-0}" = "1" ]; then
    if ! python3 -c '
import gzip, sys
data = gzip.decompress(open(sys.argv[1], "rb").read())
sys.exit(0 if b"write /proc/cpu/alignment 2" in data else 1)
' "$RAMDISK_SRC"; then
        echo "ERROR: ramdisk.img init.rc does not contain \"write /proc/cpu/alignment 2\"" >&2
        exit 1
    fi
fi

# Verify expected NeoticaOS build.prop branding
echo "=== Verifying /system/build.prop branding ==="
grep -q "^ro.neotica.os=NeoticaOS$" "$BUILD_PROP_SRC"
if [ -n "${EXPECTED_PRODUCT_BRAND:-}" ]; then
    grep -q "^ro.product.brand=${EXPECTED_PRODUCT_BRAND}$" "$BUILD_PROP_SRC"
fi
if [ -n "${EXPECTED_PRODUCT_MANUFACTURER:-}" ]; then
    grep -q "^ro.product.manufacturer=${EXPECTED_PRODUCT_MANUFACTURER}$" "$BUILD_PROP_SRC"
fi
if [ -n "${EXPECTED_PRODUCT_MODEL:-}" ]; then
    grep -q "^ro.product.model=${EXPECTED_PRODUCT_MODEL}$" "$BUILD_PROP_SRC"
fi

if [ -n "${HOLOMARKET_APK_URL:-}" ] || [ -n "${HOLOMARKET_APK_PATH:-}" ]; then
    if [ ! -f "$PRODUCT_OUT/system/app/HoloMarket.apk" ]; then
        echo "ERROR: Expected pre-installed HoloMarket missing at $PRODUCT_OUT/system/app/HoloMarket.apk" >&2
        exit 1
    fi
    echo "Verified pre-installed /system/app/HoloMarket.apk ($(wc -c < "$PRODUCT_OUT/system/app/HoloMarket.apk" | tr -d ' ') bytes)"
fi

if [ -n "${NEOVERSE_APK_URL:-}" ] || [ -n "${NEOVERSE_APK_PATH:-}" ]; then
    if [ ! -f "$PRODUCT_OUT/system/app/Neoverse.apk" ]; then
        echo "ERROR: Expected pre-installed Neoverse missing at $PRODUCT_OUT/system/app/Neoverse.apk" >&2
        exit 1
    fi
    echo "Verified pre-installed /system/app/Neoverse.apk ($(wc -c < "$PRODUCT_OUT/system/app/Neoverse.apk" | tr -d ' ') bytes)"
fi

if [ -n "${NEOTICASETUP_APK_URL:-}" ] || [ -n "${NEOTICASETUP_APK_PATH:-}" ]; then
    if [ ! -f "$PRODUCT_OUT/system/app/NeoticaSetup.apk" ]; then
        echo "ERROR: Expected pre-installed NeoticaSetup missing at $PRODUCT_OUT/system/app/NeoticaSetup.apk" >&2
        exit 1
    fi
    if [ -f "$PRODUCT_OUT/system/app/SdkSetup.apk" ]; then
        echo "ERROR: AOSP SdkSetup.apk should not be present when NeoticaSetup is installed" >&2
        exit 1
    fi
    echo "Verified pre-installed /system/app/NeoticaSetup.apk ($(wc -c < "$PRODUCT_OUT/system/app/NeoticaSetup.apk" | tr -d ' ') bytes) and SdkSetup absent"
fi

if [ -n "${NEOTICAKEYBOARD_APK_URL:-}" ] || [ -n "${NEOTICAKEYBOARD_APK_PATH:-}" ]; then
    if [ ! -f "$PRODUCT_OUT/system/app/NeoticaKeyboard.apk" ]; then
        echo "ERROR: Expected pre-installed NeoticaKeyboard missing at $PRODUCT_OUT/system/app/NeoticaKeyboard.apk" >&2
        exit 1
    fi
    for stock_ime in LatinIME.apk PinyinIME.apk OpenWnn.apk; do
        if [ -f "$PRODUCT_OUT/system/app/$stock_ime" ]; then
            echo "ERROR: Stock AOSP IME should not be present when NeoticaKeyboard is installed: $PRODUCT_OUT/system/app/$stock_ime" >&2
            exit 1
        fi
    done
    echo "Verified pre-installed /system/app/NeoticaKeyboard.apk ($(wc -c < "$PRODUCT_OUT/system/app/NeoticaKeyboard.apk" | tr -d ' ') bytes) and stock IMEs absent"
fi

# Verify BKS-v1 root CA store when present
if [ -f "$PRODUCT_OUT/system/etc/security/cacerts.bks" ]; then
    python3 -c '
import struct, sys
data = open(sys.argv[1], "rb").read()
ver = struct.unpack_from(">I", data, 0)[0]
assert ver == 1 and len(data) > 1024, f"Invalid BKS-v1 cacerts.bks (ver={ver}, len={len(data)})"
print(f"Verified /system/etc/security/cacerts.bks (BKS-v1, {len(data)} bytes)")
' "$PRODUCT_OUT/system/etc/security/cacerts.bks"
fi

# Verify Rust TLS 1.3 JNI library, NCER v1 root CA bundle, and build.prop flag
if [ -n "${NEOTICA_TLS_REPO:-}" ] || [ -n "${NEOTICA_TLS_DIR:-}" ]; then
    TLS_SO="$PRODUCT_OUT/system/lib/libneotica_tls.so"
    if [ ! -s "$TLS_SO" ]; then
        echo "ERROR: Expected Rust TLS 1.3 JNI library missing at $TLS_SO" >&2
        exit 1
    fi
    NCER_BIN="$PRODUCT_OUT/system/etc/security/cacerts-neotica-der.bin"
    if [ ! -s "$NCER_BIN" ]; then
        echo "ERROR: Expected NCER v1 root CA bundle missing at $NCER_BIN" >&2
        exit 1
    fi
    python3 -c '
import struct, sys
elf = open(sys.argv[1], "rb").read(20)
assert elf[:4] == b"\x7fELF" and elf[4] == 1 and struct.unpack_from("<H", elf, 18)[0] == 40, "libneotica_tls.so is not a 32-bit ARM ELF"
ncer = open(sys.argv[2], "rb").read()
assert ncer[:4] == b"NCER", "Invalid NCER magic"
ver, count = struct.unpack_from(">II", ncer, 4)
assert ver == 1 and count >= 50, f"Invalid NCER v1 bundle (ver={ver}, count={count})"
print(f"Verified /system/lib/libneotica_tls.so (ARM ELF) and /system/etc/security/cacerts-neotica-der.bin (NCER v1, {count} roots, {len(ncer)} bytes)")
' "$TLS_SO" "$NCER_BIN"
    grep -q "^ro.neotica.tls13=1$" "$BUILD_PROP_SRC"
fi

# Verify SDK test clutter was stripped
for stripped_apk in ApiDemos.apk Development.apk CustomLocale.apk GestureBuilder.apk; do
    if [ -f "$PRODUCT_OUT/system/app/$stripped_apk" ]; then
        echo "ERROR: Stripped SDK test app should not be present: $PRODUCT_OUT/system/app/$stripped_apk" >&2
        exit 1
    fi
done

# Verify device-only search: local search app stays, Google web search is dropped
SEARCH_APK="${EXPECTED_SEARCH_APK:-GlobalSearch.apk}"
if [ ! -f "$PRODUCT_OUT/system/app/$SEARCH_APK" ]; then
    echo "ERROR: Expected on-device search missing at $PRODUCT_OUT/system/app/$SEARCH_APK" >&2
    exit 1
fi
if [ -f "$PRODUCT_OUT/system/app/GoogleSearch.apk" ]; then
    echo "ERROR: GoogleSearch.apk must not be present (NeoticaOS search is on-device only): $PRODUCT_OUT/system/app/GoogleSearch.apk" >&2
    exit 1
fi
echo "Verified device-only search ($SEARCH_APK present, GoogleSearch.apk absent)"

# Verify modern Unicode, dual-mode Color/Mono Emoji 18.0 (NeoticaEmoji) & FH-LTR fallback fonts
for font_file in NeoticaEmoji.ttf NotoSansFallback-Regular.ttf NotoSansSymbols-Regular.ttf NotoSansSymbols2-Regular.ttf FHLTR-Regular.ttf; do
    font_path="$PRODUCT_OUT/system/fonts/$font_file"
    if [ ! -s "$font_path" ]; then
        echo "ERROR: Expected Unicode/Emoji/FH-LTR fallback font missing or empty at $font_path" >&2
        exit 1
    fi
done
if [ -f "$PRODUCT_OUT/system/fonts/OpenMoji-Black.ttf" ]; then
    echo "ERROR: Legacy OpenMoji-Black.ttf should not be present when NeoticaEmoji.ttf is installed" >&2
    exit 1
fi
grep -q "^ro.neotica.color_emoji=1$" "$BUILD_PROP_SRC"
grep -q "^ro.neotica.emoji_sequences=1$" "$BUILD_PROP_SRC"
grep -q "^persist.neotica.emoji_style=color$" "$BUILD_PROP_SRC"
echo "Verified NeoticaEmoji.ttf (dual-mode Color+Mono Emoji 18.0), color_emoji properties, and Unicode/FH-LTR fallback fonts"

echo "=== Packaging standalone NeoticaOS ${TARGET_ANDROID_VERSION} (${TARGET_CODENAME}) firmware bundle (${VERSION}) ==="
mkdir -p "$DIST_DIR"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

BUNDLE_NAME="NeoticaOS-${TARGET_ANDROID_VERSION}-${TARGET_SLUG}-firmware-${VERSION}"
BUNDLE_DIR="$STAGE/$BUNDLE_NAME"
mkdir -p "$BUNDLE_DIR"

cp "$KERNEL_SRC" "$BUNDLE_DIR/kernel-qemu"
cp "$RAMDISK_SRC" "$BUNDLE_DIR/ramdisk.img"
cp "$SYSTEM_SRC" "$BUNDLE_DIR/system.img"
cp "$USERDATA_SRC" "$BUNDLE_DIR/userdata.img"
cp "$BUILD_PROP_SRC" "$BUNDLE_DIR/build.prop"

cat > "$BUNDLE_DIR/MANIFEST.txt" <<EOF
Firmware: NeoticaOS ${TARGET_ANDROID_VERSION} (${TARGET_CODENAME})
Target: ${TARGET_ID}
Ecosystem: Neotica Retro Ecosystem
Version: ${VERSION}
AOSP Base: ${TARGET_AOSP_BASE}
Target Machine: ${GOLDFISH_MACHINE_DESC}
CPU / RAM / Display: ${GOLDFISH_CPU} / ${GOLDFISH_RAM_MB} MB / ${GOLDFISH_DISPLAY}
Image Format: ${SYSTEM_IMAGE_FORMAT}
Files:
  - kernel-qemu   (AOSP prebuilt Goldfish ARM kernel)
  - ramdisk.img   (gzipped CPIO initrd)
  - system.img    (${SYSTEM_IMAGE_FORMAT} custom AOSP /system)
  - userdata.img  (${SYSTEM_IMAGE_FORMAT} initial /data)
  - build.prop    (NeoticaOS system properties)
EOF

(cd "$BUNDLE_DIR" && sha256sum kernel-qemu ramdisk.img system.img userdata.img build.prop > SHA256SUMS.txt)

ARCHIVE_PATH="$DIST_DIR/${BUNDLE_NAME}.tar.gz"
tar -C "$STAGE" -czf "$ARCHIVE_PATH" "$BUNDLE_NAME"
cp "$BUILD_PROP_SRC" "$DIST_DIR/build.prop"
(cd "$DIST_DIR" && sha256sum "$(basename "$ARCHIVE_PATH")" build.prop > SHA256SUMS.txt)

echo "=== Standalone firmware ready: $ARCHIVE_PATH ==="
ls -lh "$ARCHIVE_PATH" "$DIST_DIR/build.prop" "$DIST_DIR/SHA256SUMS.txt"
