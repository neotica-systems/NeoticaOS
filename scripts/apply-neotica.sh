#!/usr/bin/env bash
set -euo pipefail

# Applies NeoticaOS patches and vendor/neotica product overlay for a given
# target onto a synced AOSP source tree.
#
# Safe to re-run (idempotent): checks whether each patch is already applied.
#
# Usage:
#   ./scripts/apply-neotica.sh <target> <aosp_dir>
# Example:
#   ./scripts/apply-neotica.sh donut-1.6 work/donut-1.6/aosp

TARGET="${1:?Usage: apply-neotica.sh <target> <aosp_dir>}"
AOSP_DIR="${2:?Usage: apply-neotica.sh <target> <aosp_dir>}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="$ROOT/targets/$TARGET"
PATCHES_DIR="$TARGET_DIR/patches"
OVERLAY_SRC="$TARGET_DIR/overlay"
VENDOR_SRC="$TARGET_DIR/vendor/neotica"

if [ ! -f "$TARGET_DIR/target.env" ]; then
    echo "ERROR: Unknown target '$TARGET' (missing $TARGET_DIR/target.env)" >&2
    exit 1
fi

if [ ! -d "$AOSP_DIR/build/core" ]; then
    echo "ERROR: '$AOSP_DIR' does not look like a synced AOSP tree" >&2
    exit 1
fi

echo "=== Applying NeoticaOS ($TARGET) AOSP patches to $AOSP_DIR ==="

if [ -d "$PATCHES_DIR" ]; then
    # Walk all *.patch files under targets/<target>/patches/<aosp-repo-relpath>/
    while IFS= read -r patch_file; do
        rel_patch="${patch_file#"$PATCHES_DIR"/}"
        repo_rel="$(dirname "$rel_patch")"
        repo_dir="$AOSP_DIR/$repo_rel"

        if [ ! -d "$repo_dir" ]; then
            echo "ERROR: Target AOSP repo directory missing: $repo_dir (for $rel_patch)" >&2
            exit 1
        fi

        if git -C "$repo_dir" apply --reverse --check "$patch_file" >/dev/null 2>&1; then
            echo "  [skip] $rel_patch (already applied)"
        else
            echo "  [apply] $rel_patch"
            git -C "$repo_dir" apply "$patch_file"
        fi
    done < <(find "$PATCHES_DIR" -type f -name '*.patch' | sort)
else
    echo "  [info] No patches directory for $TARGET"
fi

COMMON_OVERLAY_SRC="$ROOT/targets/common/overlay"
if [ -d "$COMMON_OVERLAY_SRC" ]; then
    echo "=== Installing shared NeoticaOS common overlay ==="
    cp -R "$COMMON_OVERLAY_SRC"/. "$AOSP_DIR/"
fi

if [ -d "$OVERLAY_SRC" ]; then
    echo "=== Installing binary asset overlay ($TARGET) ==="
    cp -R "$OVERLAY_SRC"/. "$AOSP_DIR/"
fi

if [ -d "$VENDOR_SRC" ]; then
    echo "=== Installing vendor/neotica product overlay ($TARGET) ==="
    mkdir -p "$AOSP_DIR/vendor"
    rm -rf "$AOSP_DIR/vendor/neotica"
    cp -R "$VENDOR_SRC" "$AOSP_DIR/vendor/neotica"
fi

echo "=== NeoticaOS ($TARGET) customization applied cleanly ==="
