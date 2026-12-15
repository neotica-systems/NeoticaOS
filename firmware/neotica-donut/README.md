# NeoticaOS 1.6 (Custom AOSP Donut Firmware)

Custom **Android 1.6 (Donut / `android-1.6_r2`)** firmware built directly from AOSP source for the **Neotica Retro Ecosystem**, packaged both as a standalone Goldfish firmware bundle and as a dedicated side-by-side MiniDroid APK (**NeoticaOS 1.6**, `id.neotica.minidroid.neotica.donut`).

> **Isolated from the existing MiniDroid pipeline:** Stock SDK flavors (`sooner`, `base`, `cupcake`, `donut`, ..., `wear71`) and `.github/workflows/ci.yml` / `.github/workflows/release.yml` remain completely unchanged.

## What's Customized in AOSP

- **Vendor Product (`vendor/neotica/products/neotica_donut.mk`):**
  - `ro.product.brand=Neotica`
  - `ro.product.manufacturer=Neotica`
  - `ro.product.model=Neotica MiniDroid 1.6`
  - `ro.neotica.os=NeoticaOS`, `ro.neotica.version`, `ro.neotica.ecosystem`
  - `en_US` default locale baked into `build.prop`
- **Settings → About phone (`patches/packages/apps/Settings/`):**
  - Displays **NeoticaOS version**, **Ecosystem**, **Manufacturer**, **Model number**, and custom **Build number** directly inside the Settings app.
- **Goldfish / QEMU 11 Compatibility (`patches/system/core/`):**
  - Sets `write /proc/cpu/alignment 2` natively in `init.rc` (ARMv5 unaligned access fixup instead of `SIGBUS`, eliminating binary ramdisk patching).
  - Fixes the upstream AOSP 1.6 `getprop.ro.kernel.android.qemud` typo in `init.goldfish.sh`.
- **Reproducible Open-Source Legacy Toolchain (`Dockerfile`, `patches/build/`, `patches/development/`):**
  - Builds inside an `ubuntu:14.04` container with `gcc-4.4`, `openjdk-6-jdk` (`-source 1.5 -target 1.5`), GNU Make 3.81, and zero proprietary Oracle JDK binaries.
  - Uses AOSP's own `prebuilt/android-arm/kernel/kernel-qemu` rather than Google's proprietary SDK zip.

## Directory Layout

```text
firmware/neotica-donut/
├── Dockerfile                # Ubuntu 14.04 + GCC 4.4 + OpenJDK 6 AOSP 1.6 builder
├── patches/                  # Git patches mapped 1:1 to AOSP repo paths
│   ├── build/
│   ├── development/
│   ├── packages/apps/Settings/
│   └── system/core/
├── vendor/neotica/           # AOSP vendor product overlay (neotica_donut)
└── scripts/
    ├── sync-aosp.py          # Parallel shallow sync of android-1.6_r2 (132 repos, ~2.1 GB)
    ├── apply-neotica.sh      # Idempotently applies patches + vendor overlay
    ├── build-firmware.sh     # End-to-end Docker AOSP build + packaging
    └── pack-minidroid.sh     # Creates standalone .tar.gz bundle + MiniDroid APK assets
```

## Building Locally

Requires **Docker**, **Python 3**, and **Git** (~6 GB free disk space):

```bash
# 1. Build custom AOSP 1.6 firmware + stage assets into android-app/app/src/neoticaDonut/assets/images/
NEOTICA_VERSION=0.1.0 ./firmware/neotica-donut/scripts/build-firmware.sh

# 2. (Optional) Build the standalone side-by-side NeoticaOS 1.6 APK (debug or release)
./scripts/build-apk.sh neoticaDonut release
```

### Standalone Artifacts Produced

- `firmware/neotica-donut/dist/NeoticaOS-1.6-donut-firmware-<version>.tar.gz` (`kernel-qemu`, `ramdisk.img`, `system.img`, `userdata.img`, `build.prop`, `SHA256SUMS.txt`)
- `android-app/app/build/outputs/apk/neoticaDonut/release/app-neoticaDonut-release.apk` (`id.neotica.minidroid.neotica.donut`, port offset `110`)

## Separate GitHub Actions Workflow

Managed by `.github/workflows/neotica-firmware-donut.yml`:

- **Manual run (`workflow_dispatch`):** Run from the GitHub Actions tab with custom `neotica_version`, `build_variant` (`eng` / `userdebug` / `user`), and optional `publish_release=true`.
- **Automatic CI:** Triggers only on changes to `firmware/neotica-donut/**` or `.github/workflows/neotica-firmware-donut.yml`.
- **Releases:** Pushing a tag matching `neotica-donut-v*` (or running manually with `publish_release: true`) publishes a GitHub Release with `make_latest: false` so it never interferes with MiniDroid's main `v*` releases or MiniDroid Hub's latest-version check.

## Extending for Future Neotica Ecosystem Customizations

- **Add AOSP source patches:** Drop a `.patch` file under `patches/<aosp-repo-path>/` (applied in sorted filename order by `apply-neotica.sh`).
- **Pre-install Neotica apps or system configs:** Add prebuilt modules / `PRODUCT_COPY_FILES` / `PRODUCT_PACKAGES` to `vendor/neotica/products/neotica_donut.mk`.
