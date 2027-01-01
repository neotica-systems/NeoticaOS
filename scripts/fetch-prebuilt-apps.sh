#!/usr/bin/env bash
set -euo pipefail

# Fetches and SHA-256 verifies prebuilt Neotica ecosystem APKs (such as
# HoloMarket and Neoverse) into <aosp_dir>/vendor/neotica/prebuilt/ so they can
# be copied into /system/app/ via PRODUCT_COPY_FILES without committing binary
# APKs to git.
#
# Usage:
#   ./scripts/fetch-prebuilt-apps.sh <target> <aosp_dir>
#
# Optional local overrides (skip download):
#   HOLOMARKET_APK_PATH       Path to a local HoloMarket APK
#   NEOVERSE_APK_PATH         Path to a local Neoverse APK
#   NEOTICASETUP_APK_PATH     Path to a local NeoticaSetup APK
#   NEOTICAKEYBOARD_APK_PATH  Path to a local NeoticaKeyboard APK
#   NEOTICAEMOJI_TTF_PATH     Path to a local NeoticaEmoji TTF font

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

fetch_prebuilt_apk() {
    local app_name="$1"
    local version="$2"
    local url="$3"
    local expected_sha="$4"
    local local_override="$5"

    if [ -z "$url" ] && [ -z "$local_override" ]; then
        return 0
    fi

    mkdir -p "$PREBUILT_DIR" "$CACHE_DIR"
    local dest_apk="$PREBUILT_DIR/${app_name}.apk"

    if [ -n "$local_override" ]; then
        if [ ! -f "$local_override" ]; then
            echo "ERROR: Local override for ${app_name} not found: $local_override" >&2
            exit 1
        fi
        echo "=== Staging local ${app_name} APK from $local_override ==="
        cp "$local_override" "$dest_apk"
    else
        local cached_apk="$CACHE_DIR/${app_name}-${version:-latest}.apk"
        local need_download=1
        if [ -f "$cached_apk" ] && [ -n "$expected_sha" ]; then
            local actual_sha
            actual_sha="$(sha256sum "$cached_apk" | awk '{print $1}')"
            if [ "$actual_sha" = "$expected_sha" ]; then
                echo "=== Using cached ${app_name} ${version:-} APK (SHA-256 verified) ==="
                need_download=0
            else
                echo "WARN: Cached ${app_name} APK checksum mismatch; re-downloading..." >&2
                rm -f "$cached_apk"
            fi
        fi

        if [ "$need_download" = "1" ]; then
            echo "=== Downloading ${app_name} ${version:-} from $url ==="
            local tmp_apk="${cached_apk}.tmp"
            rm -f "$tmp_apk"
            curl -fSL --retry 4 --retry-delay 2 -o "$tmp_apk" "$url"
            if [ -n "$expected_sha" ]; then
                local actual_sha
                actual_sha="$(sha256sum "$tmp_apk" | awk '{print $1}')"
                if [ "$actual_sha" != "$expected_sha" ]; then
                    rm -f "$tmp_apk"
                    echo "ERROR: ${app_name} APK SHA-256 mismatch!" >&2
                    echo "  expected: $expected_sha" >&2
                    echo "  actual:   $actual_sha" >&2
                    exit 1
                fi
                echo "Verified ${app_name} APK SHA-256: $actual_sha"
            fi
            mv "$tmp_apk" "$cached_apk"
        fi
        cp "$cached_apk" "$dest_apk"
    fi

    chmod 0644 "$dest_apk"
    ls -lh "$dest_apk"
}

fetch_prebuilt_apk \
    "HoloMarket" \
    "${HOLOMARKET_VERSION:-}" \
    "${HOLOMARKET_APK_URL:-}" \
    "${HOLOMARKET_APK_SHA256:-}" \
    "${HOLOMARKET_APK_PATH:-}"

fetch_prebuilt_apk \
    "Neoverse" \
    "${NEOVERSE_VERSION:-}" \
    "${NEOVERSE_APK_URL:-}" \
    "${NEOVERSE_APK_SHA256:-}" \
    "${NEOVERSE_APK_PATH:-}"

fetch_prebuilt_apk \
    "NeoticaSetup" \
    "${NEOTICASETUP_VERSION:-}" \
    "${NEOTICASETUP_APK_URL:-}" \
    "${NEOTICASETUP_APK_SHA256:-}" \
    "${NEOTICASETUP_APK_PATH:-}"

fetch_prebuilt_apk \
    "NeoticaKeyboard" \
    "${NEOTICAKEYBOARD_VERSION:-}" \
    "${NEOTICAKEYBOARD_APK_URL:-}" \
    "${NEOTICAKEYBOARD_APK_SHA256:-}" \
    "${NEOTICAKEYBOARD_APK_PATH:-}"

FONTS_DIR="$AOSP_DIR/vendor/neotica/fonts"

fetch_prebuilt_font() {
    local font_name="$1"
    local version="$2"
    local url="$3"
    local expected_sha="$4"
    local local_override="$5"

    if [ -z "$url" ] && [ -z "$local_override" ]; then
        return 0
    fi

    mkdir -p "$FONTS_DIR" "$CACHE_DIR"
    local dest_ttf="$FONTS_DIR/${font_name}.ttf"

    if [ -n "$local_override" ]; then
        if [ ! -f "$local_override" ]; then
            echo "ERROR: Local override for ${font_name} not found: $local_override" >&2
            exit 1
        fi
        echo "=== Staging local ${font_name} font from $local_override ==="
        cp "$local_override" "$dest_ttf"
    else
        local cached_ttf="$CACHE_DIR/${font_name}-${version:-latest}.ttf"
        local need_download=1
        if [ -f "$cached_ttf" ] && [ -n "$expected_sha" ]; then
            local actual_sha
            actual_sha="$(sha256sum "$cached_ttf" | awk '{print $1}')"
            if [ "$actual_sha" = "$expected_sha" ]; then
                echo "=== Using cached ${font_name} ${version:-} font (SHA-256 verified) ==="
                need_download=0
            else
                echo "WARN: Cached ${font_name} font checksum mismatch; re-downloading..." >&2
                rm -f "$cached_ttf"
            fi
        fi

        if [ "$need_download" = "1" ]; then
            echo "=== Downloading ${font_name} ${version:-} from $url ==="
            local tmp_ttf="${cached_ttf}.tmp"
            rm -f "$tmp_ttf"
            curl -fSL --retry 4 --retry-delay 2 -o "$tmp_ttf" "$url"
            if [ -n "$expected_sha" ]; then
                local actual_sha
                actual_sha="$(sha256sum "$tmp_ttf" | awk '{print $1}')"
                if [ "$actual_sha" != "$expected_sha" ]; then
                    rm -f "$tmp_ttf"
                    echo "ERROR: ${font_name} font SHA-256 mismatch!" >&2
                    echo "  expected: $expected_sha" >&2
                    echo "  actual:   $actual_sha" >&2
                    exit 1
                fi
                echo "Verified ${font_name} font SHA-256: $actual_sha"
            fi
            mv "$tmp_ttf" "$cached_ttf"
        fi
        cp "$cached_ttf" "$dest_ttf"
    fi

    chmod 0644 "$dest_ttf"
    ls -lh "$dest_ttf"
}

fetch_prebuilt_font \
    "NeoticaEmoji" \
    "${NEOTICAEMOJI_VERSION:-}" \
    "${NEOTICAEMOJI_TTF_URL:-}" \
    "${NEOTICAEMOJI_TTF_SHA256:-}" \
    "${NEOTICAEMOJI_TTF_PATH:-}"
