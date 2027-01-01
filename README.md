<div align="center">
  <p>
    <img src="assets/branding/neoticaos-emblem.png" alt="NeoticaOS Emblem" width="88" />
  </p>
  <p>
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="assets/branding/neoticaos-wordmark.png" />
      <source media="(prefers-color-scheme: light)" srcset="assets/branding/neoticaos-wordmark-light.png" />
      <img src="assets/branding/neoticaos-wordmark-light.png" alt="NeoticaOS" height="36" />
    </picture>
  </p>
  <p>
    <strong>Custom AOSP firmware built from source for the Neotica Retro Ecosystem</strong><br />
    Developed by <img src="assets/branding/neotica-systems-emblem.png" alt="Neotica Systems" width="16" align="absmiddle" /> <strong>Neotica Systems</strong> — the operating system, firmware, and low-level R&amp;D division of <img src="assets/branding/neotica-logo.png" alt="Neotica" width="16" align="absmiddle" /> <strong>Neotica</strong>.
  </p>
</div>

---

Upstream AOSP source trees are **not** committed to this repository; instead, they are shallow-synced on demand at build time (~48s for AOSP 1.6), patched reproducibly, and compiled inside a 100% open-source Docker toolchain. Versioned GitHub Release firmware bundles are consumed directly by **MiniDroid**.

---

## Ecosystem Architecture

```mermaid
flowchart LR
    AOSP["Upstream AOSP\nandroid.googlesource.com\n(android-1.6_r2, etc.)"] -->|"Shallow sync (~48s, 2.1 GB)"| NOS["neotica-systems/NeoticaOS\n(Docker + patches + vendor/neotica)"]
    NOS -->|"GitHub Actions Release\n(tar.gz + SHA256SUMS)"| REL["GitHub Releases\nNeoticaOS-1.6-donut-firmware-vX.Y.Z.tar.gz"]
    REL -->|"Fetched in seconds"| MD["MiniDroid\n(QEMU 11 Goldfish + Kotlin App)"]
    MD -->|"Gradle Release APK (~1m)"| APK["NeoticaOS-1.6-arm64-v8a.apk\nid.neotica.minidroid.neotica.donut"]
```

---

## Supported Targets

| Target | Status | AOSP Manifest Tag | Goldfish CPU / RAM | Display | Toolchain |
| --- | --- | --- | --- | --- | --- |
| `donut-1.6` | Verified | `android-1.6_r2_` (`android-1.6_r2`) | `arm926` / 128 MB | `320×480` | `toolchains/aosp-legacy-ubuntu1404` |
| `froyo-2.2` | Verified | `android-2.2.3_r2.1` | `arm926` / 256 MB | `320×480` | `toolchains/aosp-legacy-ubuntu1404` |
| `gingerbread-2.3` | Planned | `android-2.3.7_r1` | `arm926` / 256 MB | `320×480` | `toolchains/aosp-legacy-ubuntu1404` |
| `ics-4.0` | Planned | `android-4.0.4_r2.1` | `cortex-a8` / 512 MB | `480×800` | `toolchains/aosp-legacy-ubuntu1404` |

### What's Customized in `donut-1.6` & `froyo-2.2`
- **Shared OS UI Components ([`neotica-systems/NeoticaUI`](https://github.com/neotica-systems/NeoticaUI)):**
  - Fetched at build time from a pinned git tag/commit via `scripts/fetch-neotica-ui.sh` and installed across Android targets (`donut-1.6`, `froyo-2.2`, and future versions): `NeoticaUnlockSlider`, `NeoticaQuickToggles`, lockscreen & Quick Toggles drawables/icons, OpenGL ES boot animation textures, custom **Browser** & **Settings** icons (`mdpi` + `hdpi`), and the NeoticaOS monochrome shark wallpaper.
- **Vendor Product Overlay (`targets/<target>/vendor/neotica/`):**
  - Inherits from `$(SRC_TARGET_DIR)/product/core.mk` with Goldfish storage config (`vold.conf` / `vold.fstab`), input methods, and Pico TTS — cleanly omitting AOSP's silent `SdkSetup` / `Provision` and SDK test clutter (`ApiDemos`, `Development`, `CustomLocale`, `GestureBuilder`, `gpstest`, `GPSEnable`, `SoftKeyboard`).
  - Sets `ro.product.brand=Neotica`, `ro.product.manufacturer=Neotica`, `ro.product.model=Neotica MiniDroid <ver>`, `ro.neotica.os=NeoticaOS`, `ro.neotica.version`, and `ro.neotica.ecosystem`.
  - Pre-installs **[NeoticaSetup](https://github.com/neotica-systems/NeoticaSetup)** (`/system/app/NeoticaSetup.apk` — first-boot Setup Wizard & Neotica Account onboarding), **[NeoticaKeyboard](https://github.com/neotica-systems/NeoticaKeyboard)** (`/system/app/NeoticaKeyboard.apk` — Neotica Indigo keyboard with Emoji 17.0 picker, replacing `LatinIME`/`PinyinIME`/`OpenWnn`), **[HoloMarket](https://github.com/neotica/HoloMarket)** (`/system/app/HoloMarket.apk`, SSO-enabled), and **[Neoverse](https://github.com/neotica/Neoverse)** (`/system/app/Neoverse.apk`, SSO-enabled) at build time with SHA-256 verification via `scripts/fetch-prebuilt-apps.sh`.
- **Modern Root CA Trust Store (`targets/<target>/overlay/dalvik/libcore/security/src/main/files/cacerts.bks`):**
  - Bundles 80 modern Mozilla-trusted RSA root certificates (ISRG Root X1 / Let's Encrypt, DigiCert, Google Trust Services, GlobalSign, Sectigo, Amazon, etc.) in Android 1.6/2.2-compatible **BKS-v1** format via `scripts/generate-cacerts-bks.py`.
- **Modern Unicode, Monochrome Emoji 17.0 & FH-LTR Fallback Fonts:**
  - Registers five static, FreeType 2.3-compatible fallback TTFs from `NeoticaUI` (`NotoSansFallback-Regular.ttf`, `OpenMoji-Black.ttf`, `NotoSansSymbols-Regular.ttf`, `NotoSansSymbols2-Regular.ttf`, `FHLTR-Regular.ttf`) in Skia's `gSystemFonts[]` fallback chain (`external/skia/0001`), adding ~6,500 glyphs across modern currencies (`₹ ₿ ₽ ₺`), Vietnamese, extended scripts, modern symbols, single-codepoint monochrome Emoji through **Emoji 17.0** (with zero-width `U+FE0E`/`U+FE0F`/`U+200D`/tag controls and BMP PUA stripped), and the FH-LTR 2016 abugida script (`U+E000..U+E041`).
  - Fixes Android 1.6/2.2 `Paint.cpp` (`dotextwidths()`) UTF-16 surrogate-pair width expansion (`frameworks/base` patch) and guards unpaired surrogates in `SkUtils.cpp` so supplementary-plane characters (`U+10000+`) wrap and align accurately in `TextView` / `StaticLayout`.
- **Default Homescreen, Wallpaper & Icons:**
  - Pins **HoloMarket** alongside **Browser** on the default homescreen (`Launcher` on Donut, `Launcher2` on Froyo).
  - Sets the custom NeoticaOS monochrome shark photo as the default wallpaper (`default_wallpaper.jpg`) and adds it first in the Launcher **Wallpaper gallery**.
  - Replaces the **Browser** and **Settings** launcher icons with NeoticaOS-styled indigo icons while keeping other stock AOSP app icons intact.
- **On-Device-Only Search:**
  - Drops Google web-search branding, suggestions, and settings (`GlobalSearch.apk` on Donut, `QuickSearchBox.apk` on Froyo) with a NeoticaOS indigo search widget (`Search this device`).
- **SystemUI & Lockscreen:**
  - Restyles the status bar (periwinkle-tinted light bar for legibility with stock icons) and notification shade (indigo header with a **Settings** gear button, **Quick Toggles** strip for **Wi-Fi**, **Sound**, **Brightness**, and **Rotation**, title bars, drag handle, and periwinkle-tinted rows).
  - Redesigns the lockscreen with a translucent indigo wallpaper scrim, NeoticaOS wordmark, hero clock/date, charging/alarm info pills, the shared touch **Slide to unlock** emblem slider (with hardware Menu-key fallback), and retinted pattern/password/SIM unlock screens.
  - Target-specific stock 9-patch recoloring via `scripts/generate-systemui-assets.py`.
- **Custom NeoticaOS Boot Animation:**
  - Renders the **NeoticaOS** emblem inside a continuously orbiting shimmer frame, the **NeoticaOS** wordmark with a sweeping periwinkle-white glow, a looping 5-pill wave loader, and a subtle **Neotica Systems** footer using native OpenGL ES 1.0 (`glDrawTexiOES`) power-of-two textures.
- **Settings:**
  - Adds a top-level **Neotica Account** screen showing account status, username, ecosystem SSO status, **Sign in / Switch account**, and **Sign out** actions.
  - Adds **NeoticaOS version**, **Ecosystem**, and **Manufacturer** rows natively in **Settings → About phone**.
- **Goldfish / QEMU 11 Compatibility:**
  - Sets `write /proc/cpu/alignment 2` in `init.rc` so ARMv5 unaligned accesses are fixed up by the kernel instead of raising `SIGBUS` under QEMU 11.
  - Fixes upstream Donut's `getprop.ro.kernel.android.qemud` typo in `init.goldfish.sh`.
- **Open-Source Legacy Toolchain (`toolchains/aosp-legacy-ubuntu1404/Dockerfile`):**
  - Uses official `ubuntu:14.04` packages (`gcc-4.4`, `openjdk-6-jdk` with `-source 1.5 -target 1.5`, GNU Make 3.81) with zero proprietary Oracle JDK binaries.
  - Uses AOSP's prebuilt `prebuilt/android-arm/kernel/kernel-qemu` directly.

---

## Repository Layout

```text
neotica-systems/NeoticaOS/
├── .github/workflows/
│   ├── ci.yml                              # Path-filtered CI validation & firmware builds (donut-1.6 + froyo-2.2)
│   └── release.yml                         # Publishes firmware tar.gz + build.prop + SHA256SUMS.txt
├── assets/
│   └── branding/                           # Neotica, Neotica Systems, and NeoticaOS brand assets
├── toolchains/
│   └── aosp-legacy-ubuntu1404/
│       └── Dockerfile                      # Ubuntu 14.04 + GCC 4.4 + OpenJDK 6 + Make 3.81
├── scripts/
│   ├── sync-aosp.py                        # Parallel shallow AOSP manifest syncer (Python 3)
│   ├── apply-neotica.sh                    # Idempotent git-apply patcher + overlay/vendor installer
│   ├── fetch-neotica-ui.sh                 # Fetches & verifies pinned neotica-systems/NeoticaUI shared UI components
│   ├── fetch-prebuilt-apps.sh              # Fetches & SHA-256 verifies prebuilt apps (HoloMarket, Neoverse, NeoticaSetup)
│   ├── generate-boot-assets.py             # Generates power-of-two NeoticaOS boot animation PNGs
│   ├── generate-cacerts-bks.py             # Generates Android 1.6/2.2 compatible BKS-v1 modern RSA CA store
│   ├── generate-systemui-assets.py         # Recolors target-specific stock AOSP status bar, shade & search 9-patches
│   ├── build-firmware.sh                   # End-to-end Docker AOSP firmware builder
│   └── pack-firmware.sh                    # Validates YAFFS2/ext4 + ramdisk & builds release .tar.gz
└── targets/
    ├── donut-1.6/                          # Android 1.6 (Donut / android-1.6_r2)
    └── froyo-2.2/                          # Android 2.2.3 (Froyo / android-2.2.3_r2.1)
        ├── target.env                      # Target metadata (manifest tag, product, NeoticaUI pin, prebuilt apps)
        ├── patches/                        # Git patches mapped 1:1 to AOSP repo paths
        ├── overlay/                        # Target-specific overlays (recolored 9-patches, cacerts.bks)
        └── vendor/neotica/                 # AOSP vendor product overlay
```

---

## Building Locally

Requires **Docker**, **Python 3**, and **Git** (~6 GB free disk space):

```bash
NEOTICA_VERSION=0.1.0 ./scripts/build-firmware.sh donut-1.6
```

Optional environment variables:
- `BUILD_VARIANT`: `eng` (default, root ADB) | `userdebug` | `user`
- `AOSP_DIR`: Custom directory for synced AOSP source & build tree (default: `work/<target>/aosp`)
- `DIST_DIR`: Output directory for release artifacts (default: `dist`)
- `SYNC_JOBS`: Parallel git clone workers (default: `8`)
- `MAKE_JOBS`: Parallel `make` jobs inside Docker (default: `nproc`)
- `SKIP_DOCKER_BUILD=1`: Reuse an already-built `DOCKER_IMAGE`

---

## Release Artifact Contract (MiniDroid Integration)

Each release publishes:
- `NeoticaOS-<android_ver>-<slug>-firmware-<version>.tar.gz` (e.g. `NeoticaOS-1.6-donut-firmware-0.1.0.tar.gz`)
- `build.prop`
- `SHA256SUMS.txt`

Inside `NeoticaOS-<android_ver>-<slug>-firmware-<version>/`:
- `kernel-qemu` — ARM Goldfish kernel
- `ramdisk.img` — Gzipped CPIO initrd (`write /proc/cpu/alignment 2` verified for ARMv5 targets)
- `system.img` — Validated YAFFS2 (`size % 2112 == 0`) or ext4 (`0xEF53` at offset `1080`) image
- `userdata.img` — Initial `/data` image
- `build.prop` — Copy of `/system/build.prop`
- `MANIFEST.txt` & `SHA256SUMS.txt`

### Fetching from MiniDroid

```bash
NEOTICAOS_REPO="${NEOTICAOS_REPO:-neotica-systems/NeoticaOS}"
NEOTICAOS_TAG="${NEOTICAOS_TAG:-latest}"
API_URL="https://api.github.com/repos/$NEOTICAOS_REPO/releases/$NEOTICAOS_TAG"
[ "$NEOTICAOS_TAG" != "latest" ] && API_URL="https://api.github.com/repos/$NEOTICAOS_REPO/releases/tags/$NEOTICAOS_TAG"

TARBALL_URL="$(curl -fsSL -H "Accept: application/vnd.github+json" "$API_URL" | python3 -c '
import json, sys
rel = json.load(sys.stdin)
assets = [a for a in rel.get("assets", []) if "donut-firmware" in a.get("name", "") and a["name"].endswith(".tar.gz")]
print(assets[0]["browser_download_url"])
')"
curl -fSL -o firmware.tar.gz "$TARBALL_URL"
tar -xzf firmware.tar.gz --strip-components=1 -C "$WORK_DIR"
cp "$WORK_DIR/kernel-qemu" "$ASSETS/kernel-qemu"
cp "$WORK_DIR/ramdisk.img" "$ASSETS/ramdisk.img"
gzip -6 -c "$WORK_DIR/system.img" > "$ASSETS/system.img.z"
gzip -6 -c "$WORK_DIR/userdata.img" > "$ASSETS/userdata.img.z"
```

---

## GitHub Actions Workflows

- **[`.github/workflows/ci.yml`](.github/workflows/ci.yml):** Runs script/target validation and path-filtered firmware builds on pushes and pull requests to `main`, or on demand via `workflow_dispatch`.
- **[`.github/workflows/release.yml`](.github/workflows/release.yml):** Builds and publishes GitHub Releases when pushing `v*` or `donut-v*` tags, or manually via `workflow_dispatch` with `publish_release: true`.

---

## Brand Identity

| Asset | Preview | Identity & Usage |
| --- | :---: | --- |
| [`neotica-logo.png`](assets/branding/neotica-logo.png) | <img src="assets/branding/neotica-logo.png" alt="Neotica Logo" width="40" /> | **Neotica** — Parent company primary emblem |
| [`neotica-systems-emblem.png`](assets/branding/neotica-systems-emblem.png) | <img src="assets/branding/neotica-systems-emblem.png" alt="Neotica Systems Emblem" width="40" /> | **Neotica Systems** — OS, firmware, and low-level R&D division |
| [`neoticaos-emblem.png`](assets/branding/neoticaos-emblem.png) | <img src="assets/branding/neoticaos-emblem.png" alt="NeoticaOS Emblem" width="40" /> | **NeoticaOS** — Custom AOSP firmware emblem |
| [`neoticaos-wordmark.png`](assets/branding/neoticaos-wordmark.png) / [`neoticaos-wordmark-light.png`](assets/branding/neoticaos-wordmark-light.png) | <picture><source media="(prefers-color-scheme: dark)" srcset="assets/branding/neoticaos-wordmark.png" /><source media="(prefers-color-scheme: light)" srcset="assets/branding/neoticaos-wordmark-light.png" /><img src="assets/branding/neoticaos-wordmark-light.png" alt="NeoticaOS Wordmark" height="22" /></picture> | **NeoticaOS Wordmark** — Dark-background original and light-background variant |
