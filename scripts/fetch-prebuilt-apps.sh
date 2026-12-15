#!/usr/bin/env bash
set -euo pipefail

# Fetches and SHA-256 verifies prebuilt Neotica ecosystem APKs (such as
# HoloMarket) into <aosp_dir>/vendor/neotica/prebuilt/ so they can be copied
# into /system/app/ via PRODUCT_COPY_FILES without committing binary APKs to git.
#
# Usage:
#   ./scripts/fetch-prebuilt-apps.sh <target> <aosp_dir>
#
# Optional overrides:
#   HOLOMARKET_APK_PATH  Path to a local HoloMarket APK (skips download)

TARGET="${1:?Usage: fetch-prebuilt-apps.sh <target> <aosp_dir>}"
AOSP_DIR="${2:?Usage: fetch-prebuilt-apps.sh <target> <aosp_dir>}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_ENV="$ROOT/targets/$TARGET/target.env"

if [ ! -f "$TARGET_ENV" ]; then
    echo "ERROR: Unknown target '$TARGET' (missing $TARGET_ENV)" >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$TARGET_ENV"

PREBUILT_DIR="$AOSP_DIR/vendor/neotica/prebuilt"
CACHE_DIR="$AOSP_DIR/.neotica-prebuilt"

if [ -n "${HOLOMARKET_APK_URL:-}" ] || [ -n "${HOLOMARKET_APK_PATH:-}" ]; then
    mkdir -p "$PREBUILT_DIR" "$CACHE_DIR"
    DEST_APK="$PREBUILT_DIR/HoloMarket.apk"

    if [ -n "${HOLOMARKET_APK_PATH:-}" ]; then
        if [ ! -f "$HOLOMARKET_APK_PATH" ]; then
            echo "ERROR: HOLOMARKET_APK_PATH not found: $HOLOMARKET_APK_PATH" >&2
            exit 1
        fi
        echo "=== Staging local HoloMarket APK from $HOLOMARKET_APK_PATH ==="
        cp "$HOLOMARKET_APK_PATH" "$DEST_APK"
    else
        CACHED_APK="$CACHE_DIR/HoloMarket-${HOLOMARKET_VERSION:-latest}.apk"
        need_download=1
        if [ -f "$CACHED_APK" ] && [ -n "${HOLOMARKET_APK_SHA256:-}" ]; then
            actual_sha="$(sha256sum "$CACHED_APK" | awk '{print $1}')"
            if [ "$actual_sha" = "$HOLOMARKET_APK_SHA256" ]; then
                echo "=== Using cached HoloMarket ${HOLOMARKET_VERSION:-} APK (SHA-256 verified) ==="
                need_download=0
            else
                echo "WARN: Cached HoloMarket APK checksum mismatch; re-downloading..." >&2
                rm -f "$CACHED_APK"
            fi
        fi

        if [ "$need_download" = "1" ]; then
            echo "=== Downloading HoloMarket ${HOLOMARKET_VERSION:-} from $HOLOMARKET_APK_URL ==="
            tmp_apk="${CACHED_APK}.tmp"
            rm -f "$tmp_apk"
            curl -fSL --retry 4 --retry-delay 2 -o "$tmp_apk" "$HOLOMARKET_APK_URL"
            if [ -n "${HOLOMARKET_APK_SHA256:-}" ]; then
                actual_sha="$(sha256sum "$tmp_apk" | awk '{print $1}')"
                if [ "$actual_sha" != "$HOLOMARKET_APK_SHA256" ]; then
                    rm -f "$tmp_apk"
                    echo "ERROR: HoloMarket APK SHA-256 mismatch!" >&2
                    echo "  expected: $HOLOMARKET_APK_SHA256" >&2
                    echo "  actual:   $actual_sha" >&2
                    exit 1
                fi
                echo "Verified HoloMarket APK SHA-256: $actual_sha"
            fi
            mv "$tmp_apk" "$CACHED_APK"
        fi
        cp "$CACHED_APK" "$DEST_APK"
    fi

    chmod 0644 "$DEST_APK"
    ls -lh "$DEST_APK"
fi
