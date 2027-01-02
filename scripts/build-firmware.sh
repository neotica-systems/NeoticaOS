#!/usr/bin/env bash
set -euo pipefail

# End-to-end Docker AOSP builder for NeoticaOS custom firmware targets.
#
# Usage:
#   ./scripts/build-firmware.sh [target]
# Example:
#   NEOTICA_VERSION=0.1.0 ./scripts/build-firmware.sh donut-1.6
#
# Steps:
#   1. Loads targets/<target>/target.env
#   2. Builds the target's Docker toolchain image (unless SKIP_DOCKER_BUILD=1)
#   3. Shallow-syncs the pinned AOSP manifest into <AOSP_DIR>
#   4. Applies NeoticaOS patches + vendor/neotica product overlay
#   5. Compiles firmware images inside Docker
#   6. Validates and packages standalone release .tar.gz + build.prop + SHA256SUMS.txt
#
# Environment variables (all optional):
#   AOSP_DIR             Where to sync/build AOSP (default: work/<target>/aosp)
#   DIST_DIR             Output dir for release firmware artifacts (default: dist)
#   DOCKER_IMAGE         Docker image tag (default: from target.env)
#   NEOTICA_VERSION      Semantic firmware version (default: 0.1.0)
#   NEOTICA_BUILD_ID     Short BUILD_ID token (default: NEOTICA)
#   NEOTICA_ECOSYSTEM    Ecosystem label shown in About Phone (default: Neotica Retro Ecosystem)
#   BUILD_VARIANT        AOSP lunch variant: eng | userdebug | user (default: eng)
#   SYNC_JOBS            Parallel git clone jobs (default: 8)
#   MAKE_JOBS            Parallel make jobs inside Docker (default: nproc)
#   SKIP_DOCKER_BUILD    Set to 1 if DOCKER_IMAGE is already built

TARGET="${1:-donut-1.6}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="$ROOT/targets/$TARGET"
TARGET_ENV="$TARGET_DIR/target.env"

if [ ! -f "$TARGET_ENV" ]; then
    echo "ERROR: Unknown target '$TARGET' (missing $TARGET_ENV)" >&2
    echo "Available targets:" >&2
    find "$ROOT/targets" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort | sed 's/^/  - /' >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$TARGET_ENV"

AOSP_DIR="${AOSP_DIR:-$ROOT/work/$TARGET_ID/aosp}"
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
DOCKER_IMAGE="${DOCKER_IMAGE:-$DEFAULT_DOCKER_IMAGE}"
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

NEOTICA_OS_VERSION_LABEL="NeoticaOS ${TARGET_ANDROID_VERSION} (${NEOTICA_VERSION})"
NEOTICA_DISPLAY_ID="NeoticaOS-${TARGET_ANDROID_VERSION}-${NEOTICA_VERSION} (${NEOTICA_BUILD_ID})"

echo "============================================================"
echo "  Building NeoticaOS ${TARGET_ANDROID_VERSION} (${TARGET_CODENAME}) Custom AOSP Firmware"
echo "  Target:    ${TARGET_ID}"
echo "  Product:   ${LUNCH_PRODUCT}-${BUILD_VARIANT}"
echo "  AOSP Tag:  ${MANIFEST_TAG} (${TARGET_AOSP_BASE})"
echo "  Version:   ${NEOTICA_OS_VERSION_LABEL}"
echo "  Display:   ${NEOTICA_DISPLAY_ID}"
echo "  Ecosystem: ${NEOTICA_ECOSYSTEM}"
echo "  AOSP Dir:  ${AOSP_DIR}"
echo "  Dist Dir:  ${DIST_DIR}"
echo "============================================================"

if [ "$SKIP_DOCKER_BUILD" != "1" ]; then
    echo "=== Building Docker toolchain image ($DOCKER_IMAGE from $TOOLCHAIN_DIR) ==="
    docker build -t "$DOCKER_IMAGE" "$ROOT/$TOOLCHAIN_DIR"
fi

mkdir -p "$AOSP_DIR"
python3 "$ROOT/scripts/sync-aosp.py" "$AOSP_DIR" \
    --manifest-url "$MANIFEST_URL" \
    --manifest-tag "$MANIFEST_TAG" \
    --aosp-base "$AOSP_BASE_URL" \
    --jobs "$SYNC_JOBS"

"$ROOT/scripts/apply-neotica.sh" "$TARGET_ID" "$AOSP_DIR"
"$ROOT/scripts/fetch-neotica-ui.sh" "$TARGET_ID" "$AOSP_DIR"
"$ROOT/scripts/fetch-neotica-tls.sh" "$TARGET_ID" "$AOSP_DIR"
"$ROOT/scripts/fetch-prebuilt-apps.sh" "$TARGET_ID" "$AOSP_DIR"

HOST_UID="$(id -u)"
HOST_GID="$(id -g)"

echo "=== Compiling NeoticaOS ${TARGET_ANDROID_VERSION} inside Docker (make -j${MAKE_JOBS} ${MAKE_TARGETS}) ==="
docker run --rm \
    -v "$AOSP_DIR:/aosp" \
    -w /aosp \
    -e "HOST_UID=$HOST_UID" \
    -e "HOST_GID=$HOST_GID" \
    -e "MAKE_JOBS=$MAKE_JOBS" \
    -e "BUILD_VARIANT=$BUILD_VARIANT" \
    -e "LUNCH_PRODUCT=$LUNCH_PRODUCT" \
    -e "PRODUCT_DEVICE=$PRODUCT_DEVICE" \
    -e "MAKE_TARGETS=$MAKE_TARGETS" \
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
        PRODUCT_OUT="out/target/product/${PRODUCT_DEVICE}"
        cleanup_perms() {
            chmod -R u+rwX,go+rX "$PRODUCT_OUT" 2>/dev/null || true
            if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
                chown -R "${HOST_UID}:${HOST_GID}" out 2>/dev/null || true
            fi
        }
        trap cleanup_perms EXIT

        source build/envsetup.sh
        lunch "${LUNCH_PRODUCT}-${BUILD_VARIANT}"
        # Force build.prop regeneration so updated Neotica version metadata is always baked in
        rm -f "${PRODUCT_OUT}/system/build.prop"
        # shellcheck disable=SC2086
        make -j"${MAKE_JOBS}" ${MAKE_TARGETS}
        chmod 0644 "${PRODUCT_OUT}"/*.img "${PRODUCT_OUT}/system/build.prop"
    '

"$ROOT/scripts/pack-firmware.sh" "$TARGET_ID" "$AOSP_DIR" "$NEOTICA_VERSION" "$DIST_DIR"
