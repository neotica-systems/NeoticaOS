#!/usr/bin/env bash
set -euo pipefail

# Fetches a pinned revision of neotica-systems/NeoticaUI and installs its
# shared OS-level UI components (NeoticaUnlockSlider, NeoticaQuickToggles,
# boot animation textures, icons, wallpaper, and drawables) into an AOSP tree.
#
# Usage:
#   ./scripts/fetch-neotica-ui.sh <target> <aosp_dir>
#
# Optional local override (skip network clone):
#   NEOTICA_UI_DIR  Path to a local checkout of neotica-systems/NeoticaUI

TARGET="${1:?Usage: fetch-neotica-ui.sh <target> <aosp_dir>}"
AOSP_DIR="${2:?Usage: fetch-neotica-ui.sh <target> <aosp_dir>}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_ENV="$ROOT/targets/$TARGET/target.env"

if [ ! -f "$TARGET_ENV" ]; then
    echo "ERROR: Unknown target '$TARGET' (missing $TARGET_ENV)" >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$TARGET_ENV"

if [ -z "${NEOTICA_UI_REPO:-}" ] && [ -z "${NEOTICA_UI_DIR:-}" ]; then
    echo "=== Skipping NeoticaUI (not configured for $TARGET) ==="
    exit 0
fi

UI_DIR=""
if [ -n "${NEOTICA_UI_DIR:-}" ]; then
    if [ ! -x "$NEOTICA_UI_DIR/scripts/install-aosp.sh" ]; then
        echo "ERROR: Local NEOTICA_UI_DIR missing scripts/install-aosp.sh: $NEOTICA_UI_DIR" >&2
        exit 1
    fi
    echo "=== Using local NeoticaUI checkout from $NEOTICA_UI_DIR ==="
    UI_DIR="$NEOTICA_UI_DIR"
else
    REF="${NEOTICA_UI_REF:-main}"
    CACHE_DIR="$AOSP_DIR/.neotica-ui/${REF}"
    NEED_CLONE=1

    if [ -d "$CACHE_DIR/.git" ]; then
        if [ -n "${NEOTICA_UI_COMMIT:-}" ]; then
            ACTUAL_COMMIT="$(git -C "$CACHE_DIR" rev-parse HEAD 2>/dev/null || true)"
            if [ "$ACTUAL_COMMIT" = "$NEOTICA_UI_COMMIT" ]; then
                echo "=== Using cached NeoticaUI ($REF @ ${ACTUAL_COMMIT:0:12}) ==="
                NEED_CLONE=0
            else
                echo "WARN: Cached NeoticaUI commit mismatch; re-cloning..." >&2
                rm -rf "$CACHE_DIR"
            fi
        else
            echo "=== Using cached NeoticaUI ($REF) ==="
            NEED_CLONE=0
        fi
    fi

    if [ "$NEED_CLONE" = "1" ]; then
        echo "=== Fetching NeoticaUI ($REF) from $NEOTICA_UI_REPO ==="
        mkdir -p "$(dirname "$CACHE_DIR")"
        rm -rf "$CACHE_DIR"
        git clone --depth 1 --branch "$REF" "$NEOTICA_UI_REPO" "$CACHE_DIR"
        if [ -n "${NEOTICA_UI_COMMIT:-}" ]; then
            ACTUAL_COMMIT="$(git -C "$CACHE_DIR" rev-parse HEAD)"
            if [ "$ACTUAL_COMMIT" != "$NEOTICA_UI_COMMIT" ]; then
                echo "ERROR: NeoticaUI commit mismatch for $REF!" >&2
                echo "  expected: $NEOTICA_UI_COMMIT" >&2
                echo "  actual:   $ACTUAL_COMMIT" >&2
                rm -rf "$CACHE_DIR"
                exit 1
            fi
            echo "Verified NeoticaUI commit: $ACTUAL_COMMIT"
        fi
    fi
    UI_DIR="$CACHE_DIR"
fi

"$UI_DIR/scripts/install-aosp.sh" "$TARGET" "$AOSP_DIR"
