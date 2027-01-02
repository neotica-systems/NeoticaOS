#!/usr/bin/env bash
set -euo pipefail

# Fetches a pinned revision of neotica-systems/NeoticaTLS and installs its
# Java 1.5 JSSE TLS 1.3 provider and C99 JNI shim into an AOSP tree.
#
# Usage:
#   ./scripts/fetch-neotica-tls.sh <target> <aosp_dir>
#
# Optional local override (skip network clone):
#   NEOTICA_TLS_DIR  Path to a local checkout of neotica-systems/NeoticaTLS

TARGET="${1:?Usage: fetch-neotica-tls.sh <target> <aosp_dir>}"
AOSP_DIR="${2:?Usage: fetch-neotica-tls.sh <target> <aosp_dir>}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_ENV="$ROOT/targets/$TARGET/target.env"

if [ ! -f "$TARGET_ENV" ]; then
    echo "ERROR: Unknown target '$TARGET' (missing $TARGET_ENV)" >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$TARGET_ENV"

if [ -z "${NEOTICA_TLS_REPO:-}" ] && [ -z "${NEOTICA_TLS_DIR:-}" ]; then
    echo "=== Skipping NeoticaTLS (not configured for $TARGET) ==="
    exit 0
fi

TLS_DIR=""
if [ -n "${NEOTICA_TLS_DIR:-}" ]; then
    if [ ! -x "$NEOTICA_TLS_DIR/scripts/install-aosp.sh" ]; then
        echo "ERROR: Local NEOTICA_TLS_DIR missing scripts/install-aosp.sh: $NEOTICA_TLS_DIR" >&2
        exit 1
    fi
    echo "=== Using local NeoticaTLS checkout from $NEOTICA_TLS_DIR ==="
    TLS_DIR="$NEOTICA_TLS_DIR"
else
    REF="${NEOTICA_TLS_REF:-main}"
    # Keep the clone cache OUTSIDE $AOSP_DIR so AOSP's findleaves scan does not
    # pick up the raw jni/Android.mk alongside the installed vendor/neotica/tls/Android.mk.
    CACHE_DIR="${AOSP_DIR%/}.neotica-tls/${REF}"
    NEED_CLONE=1

    if [ -d "$CACHE_DIR/.git" ]; then
        if [ -n "${NEOTICA_TLS_COMMIT:-}" ]; then
            ACTUAL_COMMIT="$(git -C "$CACHE_DIR" rev-parse HEAD 2>/dev/null || true)"
            if [ "$ACTUAL_COMMIT" = "$NEOTICA_TLS_COMMIT" ]; then
                echo "=== Using cached NeoticaTLS ($REF @ ${ACTUAL_COMMIT:0:12}) ==="
                NEED_CLONE=0
            else
                echo "WARN: Cached NeoticaTLS commit mismatch; re-cloning..." >&2
                rm -rf "$CACHE_DIR"
            fi
        else
            echo "=== Using cached NeoticaTLS ($REF) ==="
            NEED_CLONE=0
        fi
    fi

    if [ "$NEED_CLONE" = "1" ]; then
        echo "=== Fetching NeoticaTLS ($REF) from $NEOTICA_TLS_REPO ==="
        mkdir -p "$(dirname "$CACHE_DIR")"
        rm -rf "$CACHE_DIR"
        git clone --depth 1 --branch "$REF" "$NEOTICA_TLS_REPO" "$CACHE_DIR"
        if [ -n "${NEOTICA_TLS_COMMIT:-}" ]; then
            ACTUAL_COMMIT="$(git -C "$CACHE_DIR" rev-parse HEAD)"
            if [ "$ACTUAL_COMMIT" != "$NEOTICA_TLS_COMMIT" ]; then
                echo "ERROR: NeoticaTLS commit mismatch for $REF!" >&2
                echo "  expected: $NEOTICA_TLS_COMMIT" >&2
                echo "  actual:   $ACTUAL_COMMIT" >&2
                rm -rf "$CACHE_DIR"
                exit 1
            fi
            echo "Verified NeoticaTLS commit: $ACTUAL_COMMIT"
        fi
    fi
    TLS_DIR="$CACHE_DIR"
fi

"$TLS_DIR/scripts/install-aosp.sh" "$TARGET" "$AOSP_DIR"
