#!/usr/bin/env bash
set -euo pipefail

# Applies NeoticaOS 1.6 (Donut) patches and vendor/neotica product overlay onto
# a synced AOSP android-1.6_r2 source tree.
#
# Safe to re-run (idempotent): checks whether each patch is already applied.
#
# Usage:
#   ./firmware/neotica-donut/scripts/apply-neotica.sh <aosp_dir>

AOSP_DIR="${1:?Usage: apply-neotica.sh <aosp_dir>}"
FW_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PATCHES_DIR="$FW_DIR/patches"
VENDOR_SRC="$FW_DIR/vendor/neotica"

if [ ! -d "$AOSP_DIR/build/core" ]; then
    echo "ERROR: '$AOSP_DIR' does not look like a synced AOSP 1.6 tree" >&2
    exit 1
fi

echo "=== Applying NeoticaOS 1.6 AOSP patches to $AOSP_DIR ==="

# Walk all *.patch files under patches/<aosp-repo-relpath>/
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

echo "=== Installing vendor/neotica product overlay ==="
mkdir -p "$AOSP_DIR/vendor"
rm -rf "$AOSP_DIR/vendor/neotica"
cp -R "$VENDOR_SRC" "$AOSP_DIR/vendor/neotica"

echo "=== NeoticaOS 1.6 customization applied cleanly ==="
