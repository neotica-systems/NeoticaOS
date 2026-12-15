#!/usr/bin/env bash
set -euo pipefail

# End-to-end builder for NeoticaOS 1.6 (Custom AOSP Donut firmware for MiniDroid).
#
# Steps:
#   1. Builds the Ubuntu 14.04 + GCC 4.4 + OpenJDK 6 Docker image
#   2. Shallow-syncs AOSP android-1.6_r2 into <aosp_dir>
#   3. Applies NeoticaOS patches + vendor/neotica product overlay
#   4. Compiles system.img, ramdisk.img, and userdata.img inside Docker
#   5. Packs standalone firmware tar.gz + MiniDroid neoticaDonut APK assets
#
# Environment variables (all optional):
#   AOSP_DIR             Where to sync/build AOSP (default: firmware/neotica-donut/work/aosp)
#   DIST_DIR             Output dir for raw firmware bundle (default: firmware/neotica-donut/dist)
#   DOCKER_IMAGE         Docker image tag (default: neotica-aosp16-builder:latest)
#   NEOTICA_VERSION      Semantic firmware version (default: 0.1.0)
#   NEOTICA_BUILD_ID     Short BUILD_ID token (default: NEOTICA)
#   NEOTICA_ECOSYSTEM    Ecosystem label shown in About Phone (default: Neotica Retro Ecosystem)
#   BUILD_VARIANT        AOSP lunch variant: eng | userdebug | user (default: eng)
#   SYNC_JOBS            Parallel git clone jobs (default: 8)
#   MAKE_JOBS            Parallel make jobs inside Docker (default: nproc)
#   SKIP_DOCKER_BUILD    Set to 1 if DOCKER_IMAGE is already built

FW_DIR="$(cd "$(dirname "$0")/.." && pwd)"
AOSP_DIR="${AOSP_DIR:-$FW_DIR/work/aosp}"
DIST_DIR="${DIST_DIR:-$FW_DIR/dist}"
DOCKER_IMAGE="${DOCKER_IMAGE:-neotica-aosp16-builder:latest}"
NEOTICA_VERSION="${NEOTICA_VERSION:-0.1.0}"
NEOTICA_BUILD_ID="${NEOTICA_BUILD_ID:-NEOTICA}"
NEOTICA_ECOSYSTEM="${NEOTICA_ECOSYSTEM:-Neotica Retro Ecosystem}"
BUILD_VARIANT="${BUILD_VARIANT:-eng}"
SYNC_JOBS="${SYNC_JOBS:-8}"
MAKE_JOBS="${MAKE_JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
SKIP_DOCKER_BUILD="${SKIP_DOCKER_BUILD:-0}"

case "$BUILD_VARIANT" in
    eng|userdebug|user) ;;
    *)
        echo "ERROR: Invalid BUILD_VARIANT '$BUILD_VARIANT' (expected: eng, userdebug, or user)" >&2
        exit 1
        ;;
esac

NEOTICA_OS_VERSION_LABEL="NeoticaOS 1.6 (${NEOTICA_VERSION})"
NEOTICA_DISPLAY_ID="NeoticaOS-1.6-${NEOTICA_VERSION} (${NEOTICA_BUILD_ID})"

echo "============================================================"
echo "  Building NeoticaOS 1.6 Custom AOSP Firmware"
echo "  Product:   neotica_donut-${BUILD_VARIANT}"
echo "  Version:   ${NEOTICA_OS_VERSION_LABEL}"
echo "  Display:   ${NEOTICA_DISPLAY_ID}"
echo "  Ecosystem: ${NEOTICA_ECOSYSTEM}"
echo "  AOSP Dir:  ${AOSP_DIR}"
echo "============================================================"

if [ "$SKIP_DOCKER_BUILD" != "1" ]; then
    echo "=== Building Docker toolchain image ($DOCKER_IMAGE) ==="
    docker build -t "$DOCKER_IMAGE" "$FW_DIR"
fi

mkdir -p "$AOSP_DIR"
python3 "$FW_DIR/scripts/sync-aosp.py" "$AOSP_DIR" --jobs "$SYNC_JOBS"
"$FW_DIR/scripts/apply-neotica.sh" "$AOSP_DIR"

HOST_UID="$(id -u)"
HOST_GID="$(id -g)"

echo "=== Compiling NeoticaOS 1.6 inside Docker (make -j${MAKE_JOBS}) ==="
docker run --rm \
    -v "$AOSP_DIR:/aosp" \
    -w /aosp \
    -e "HOST_UID=$HOST_UID" \
    -e "HOST_GID=$HOST_GID" \
    -e "MAKE_JOBS=$MAKE_JOBS" \
    -e "BUILD_VARIANT=$BUILD_VARIANT" \
    -e "NEOTICA_BUILD_ID=$NEOTICA_BUILD_ID" \
    -e "NEOTICA_OS_VERSION=$NEOTICA_OS_VERSION_LABEL" \
    -e "NEOTICA_ECOSYSTEM=$NEOTICA_ECOSYSTEM" \
    -e "NEOTICA_DISPLAY_ID=$NEOTICA_DISPLAY_ID" \
    -e "USER=neotica" \
    -e "NEOTICA_BUILD_USER=neotica" \
    -e "NEOTICA_BUILD_HOST=neotica-ecosystem" \
    "$DOCKER_IMAGE" \
    bash -c '
        set -eo pipefail
        cleanup_perms() {
            chmod -R u+rwX,go+rX out/target/product/generic 2>/dev/null || true
            if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
                chown -R "${HOST_UID}:${HOST_GID}" out 2>/dev/null || true
            fi
        }
        trap cleanup_perms EXIT

        source build/envsetup.sh
        lunch "neotica_donut-${BUILD_VARIANT}"
        # Force build.prop regeneration so updated Neotica version metadata is always baked in
        rm -f out/target/product/generic/system/build.prop
        make -j"${MAKE_JOBS}" systemimage ramdisk userdataimage
        chmod 0644 out/target/product/generic/*.img out/target/product/generic/system/build.prop
    '

"$FW_DIR/scripts/pack-minidroid.sh" "$AOSP_DIR" "$NEOTICA_VERSION" "$DIST_DIR"
