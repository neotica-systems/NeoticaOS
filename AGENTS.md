# AGENTS.md — NeoticaOS Contributor & Agent Guide

This repository builds custom AOSP firmware bundles for the **Neotica Retro Ecosystem** (consumed by **MiniDroid**, a QEMU 11 Goldfish Android emulator). Upstream AOSP source trees are **not** committed here; they are shallow-synced on demand, patched reproducibly, and compiled inside an open-source Docker toolchain.

---

## Architecture & Build Pipeline

Currently active targets:
- **`donut-1.6`** (`android-1.6_r2`, Goldfish ARM926EJ-S, 128 MB RAM, 320×480 HVGA, YAFFS2).
- **`froyo-2.2`** (`android-2.2.3_r2.1`, Goldfish ARM926EJ-S, 256 MB RAM, 320×480 HVGA, YAFFS2).

Build order (`scripts/build-firmware.sh <target>`):
1. `scripts/sync-aosp.py` — shallow-syncs upstream AOSP manifest (`android-1.6_r2_` / `android-2.2.3_r2.1`).
2. `scripts/apply-neotica.sh` —
   - Applies every `*.patch` under `targets/<target>/patches/<aosp-repo-relpath>/` in **sorted filename order** via `git -C <repo> apply` (idempotent; skips already-applied patches via `git apply --reverse --check`).
   - Copies shared `targets/common/overlay/` (e.g., `SkNeoticaColorEmoji.{h,cpp}`) followed by target-specific `targets/<target>/overlay/` recursively over the AOSP tree (`cp -R`) — target-specific recolored stock PNGs/9-patches and layouts.
   - Installs `targets/<target>/vendor/neotica/` into `<aosp>/vendor/neotica`.
3. `scripts/fetch-neotica-ui.sh` — fetches the pinned revision of **`neotica-systems/NeoticaUI`** (`NEOTICA_UI_REPO`, `NEOTICA_UI_REF`, `NEOTICA_UI_COMMIT` in `target.env`, or local `NEOTICA_UI_DIR` override) and runs its `scripts/install-aosp.sh <target> <aosp_dir>` to install shared OS-level UI components (`NeoticaUnlockSlider`, `NeoticaQuickToggles`, `NeoticaEmojiStyleObserver`, lockscreen/QS/Settings drawables & strings, boot animation textures, Browser/Settings icons, wallpaper, and static Unicode & Emoji fallback TTFs).
4. `scripts/fetch-neotica-tls.sh` — fetches the pinned revision of **`neotica-systems/NeoticaTLS`** (`NEOTICA_TLS_REPO`, `NEOTICA_TLS_REF`, `NEOTICA_TLS_COMMIT` in `target.env`, or local `NEOTICA_TLS_DIR` override) and runs its `scripts/install-aosp.sh <target> <aosp_dir>` to install `id.neotica.tls.*` (compiled into `core.jar` on `BOOTCLASSPATH`) and `vendor/neotica/tls/` (`libneotica_tls.so`).
5. `scripts/fetch-prebuilt-apps.sh` — downloads & SHA-256 verifies prebuilt artifacts pinned in `targets/<target>/target.env` (`HoloMarket`, `Neoverse`, `NeoticaSetup`, `NeoticaKeyboard`, `NeoticaEmoji.ttf`, `NeoticaCore` Rust staticlib + header, and `NeoticaCerts` BKS-v1 + NCER DER root CA bundles).
6. Docker build (`toolchains/aosp-legacy-ubuntu1404/Dockerfile`, Ubuntu 14.04 + GCC 4.4 + OpenJDK 6 + GNU Make 3.81) compiles `neotica_donut-eng` or `neotica_froyo-eng`.
7. `scripts/pack-firmware.sh` — validates YAFFS2/ramdisk alignment, `build.prop` branding, preinstalled APKs, BKS-v1 `cacerts.bks`, Rust TLS 1.3 (`libneotica_tls.so`, `cacerts-neotica-der.bin` `NCER` v1, `ro.neotica.tls13=1`), absence of stripped SDK clutter (`ApiDemos`, `Development`, `CustomLocale`, `GestureBuilder`), device-only search (`GlobalSearch.apk` on Donut / `QuickSearchBox.apk` on Froyo present, `GoogleSearch.apk` absent), and modern Unicode & Emoji fallback TTFs in `/system/fonts/`.

---

## How to Develop & Generate Patches

**Never hand-edit or hand-craft `.patch` files.** Always generate them with real `git diff` against upstream `android-1.6_r2`:

1. Shallow-clone only the needed upstream AOSP repo(s) (or run `python3 scripts/sync-aosp.py donut-1.6 /tmp/aosp`):
   ```bash
   git clone --depth 1 --branch android-1.6_r2 \
     https://android.googlesource.com/platform/frameworks/base /tmp/aosp/frameworks/base
   ```
2. Apply existing patches for that repo in sorted order, then create a local baseline commit (`base+existing patches`) so new edits produce a clean incremental diff.
3. Make edits and export the patch:
   ```bash
   git -C /tmp/aosp/<repo> diff > targets/donut-1.6/patches/<repo>/000N-description.patch
   # Use --binary if deleting or modifying binary files (e.g. PNGs):
   git -C /tmp/aosp/<repo> diff --binary > targets/donut-1.6/patches/<repo>/000N-description.patch
   ```
4. **Always verify before committing:**
   - Apply all patches for the modified repo from a clean `android-1.6_r2` checkout in sorted order, and run `git apply --reverse --check`.
   - Parse every modified or added `.xml` file with `xml.etree.ElementTree`.
   - Syntax-check scripts: `bash -n scripts/*.sh && bash -n targets/*/target.env && python3 -m py_compile scripts/*.py`.

### New files vs. patches
- **Modifying upstream AOSP files:** put a numbered patch in `targets/donut-1.6/patches/<aosp-repo-relpath>/`.
- **Adding brand-new files** (Java classes in globbed dirs like `frameworks/base/services/java/...` or `frameworks/policies/base/phone/...`, new XML drawables/layouts/strings, PNGs): place directly under `targets/donut-1.6/overlay/<aosp-relpath>`.

---

## Asset Generators

Generated binary assets live in `targets/donut-1.6/overlay/` and are reproducible via Python scripts (requires `Pillow`):
- `scripts/generate-boot-assets.py` — power-of-two OpenGL ES 1.0 boot animation PNGs.
- Root CA trust stores (`cacerts.bks` BKS-v1 + `cacerts-neotica-der.bin` NCER v1 DER) are built automatically by **`neotica-systems/NeoticaCerts`** and fetched/SHA-256 verified at build time by `scripts/fetch-prebuilt-apps.sh`.
- `scripts/generate-systemui-assets.py --aosp <pristine-aosp-tree>` — status bar, notification shade, Quick Toggles monochrome icons, lockscreen emblem/wordmark, pattern-unlock retints, Launcher search widget, and custom Browser & Settings icons.
  - **Important:** Pass a **pristine** `android-1.6_r2` tree to `--aosp` (before `overlay/` is copied over it), because it recolors stock AOSP `.png` and `.9.png` assets while preserving 9-patch 1px control borders.

---

## Pre-Installed System Apps & Ecosystem SSO

Binary APKs are **never committed to git**. Instead, Neotica ecosystem apps are downloaded and SHA-256 verified at build time, then copied into `/system/app/`.

### Included Neotica Ecosystem Apps (`/system/app/`)
| APK | Upstream Repo | Purpose & OS Integration |
| --- | --- | --- |
| `NeoticaSetup.apk` | `neotica-systems/NeoticaSetup` | Replaces AOSP's `SdkSetup.apk`. First-boot Setup Wizard & Neotica Account onboarding (`id.neotica.setup`). Exposes `NeoticaAccountProvider` (`content://id.neotica.setup.account/{profile,session}`, permission `id.neotica.permission.READ_NEOTICA_ACCOUNT`) for ecosystem-wide SSO. |
| `NeoticaKeyboard.apk` | `neotica-systems/NeoticaKeyboard` | Universal `minSdk 4` IME (`id.neotica.keyboard/.NeoticaImeService`) with Neotica Indigo UI and Emoji 17.0 picker. Replaces AOSP's `LatinIME`, `PinyinIME`, and `OpenWnn`. |
| `HoloMarket.apk` | `neotica/HoloMarket` | Retro app store. Pinned on the default homescreen dock (`Phone \| Contacts \| Browser \| HoloMarket` via `Launcher/0001`). Reads Neotica SSO from `NeoticaAccountProvider`. |
| `Neoverse.apk` | `neotica/Neoverse` | Community/social client (`NeoverseLegacy`). Reads Neotica SSO from `NeoticaAccountProvider`. |

### Settings & Global Sign-Out Integration
- `targets/donut-1.6/patches/packages/apps/Settings/0002-neotica-account-settings.patch` adds a top-level **Neotica Account** screen (`id.neotica.settings.ACCOUNT_SETTINGS`) in Settings.
- It reads account state from `NeoticaAccountProvider`, launches `id.neotica.setup/.ui.SetupWizardActivity` to sign in or switch accounts, and broadcasts `id.neotica.action.ACCOUNT_SIGNED_OUT` on sign-out so ecosystem apps clear their local sessions.

### How to Add or Update a Prebuilt System App
1. **Pin version, release URL, and SHA-256** in `targets/donut-1.6/target.env` (`<APP>_VERSION`, `<APP>_APK_URL`, `<APP>_APK_SHA256`).
2. **Stage in `scripts/fetch-prebuilt-apps.sh`** — calls `fetch_prebuilt_apk` to download, verify SHA-256, and copy into `<aosp>/vendor/neotica/prebuilt/<App>.apk`. Local builds can skip download with `<APP>_APK_PATH=/path/to/app.apk` (`HOLOMARKET_APK_PATH`, `NEOVERSE_APK_PATH`, `NEOTICASETUP_APK_PATH`, `NEOTICAKEYBOARD_APK_PATH`).
3. **Copy into `/system/app/`** via `PRODUCT_COPY_FILES` in `targets/donut-1.6/vendor/neotica/products/neotica_donut.mk`.
4. **Assert presence in `scripts/pack-firmware.sh`** so CI fails if the APK is missing from `$PRODUCT_OUT/system/app/`.

### Stripped vs. Kept AOSP System Apps
- **Omitted / stripped:** `SdkSetup.apk` (omitted by inheriting `core.mk` instead of `sdk.mk`), stock AOSP IMEs (`LatinIME`, `PinyinIME`, `OpenWnn` — replaced by `NeoticaKeyboard.apk`), `GoogleSearch.apk` (removed via `build/0003`), and SDK test clutter (`ApiDemos`, `Development`, `CustomLocale`, `GestureBuilder`, `gpstest`, `GPSEnable`, `SoftKeyboard`).
- **Kept & customized:** `GlobalSearch.apk` (pinned in `neotica_donut.mk` for on-device-only search), `Launcher.apk`, `Settings.apk`, and `Browser.apk` (custom NeoticaOS icon).

---

## Android 1.6 (Donut) Gotchas & Design Constraints

1. **Java 1.5 source level:** OpenJDK 6 compiles AOSP 1.6 with `-source 1.5 -target 1.5`.
   - Do **not** put `@Override` on methods implementing an interface (only on superclass overrides).
   - No diamond operator (`<>`), no try-with-resources, no lambdas.
2. **No `SystemUI.apk`:** In Android 1.6, the status bar and notification shade live inside `frameworks/base` (`services/java/com/android/server/status/*`, `core/res/res/layout/status_bar*.xml`), and the lockscreen lives in `frameworks/policies/base/phone/com/android/internal/policy/impl/*` + `frameworks/base/core/res/res/layout/keyguard_screen_*.xml`.
3. **`SystemServer` startup order (critical!):**
   - `new StatusBarService(context)` runs **before** `ConnectivityService` (`WIFI_SERVICE`), `NotificationManagerService`, and `AudioService` (`AUDIO_SERVICE`).
   - Never call `getSystemService(WIFI_SERVICE)` / `getSystemService(AUDIO_SERVICE)` or query system services inside `StatusBarService` construction — doing so throws an NPE (leaving `statusBar == null` and crashing `NotificationManagerService`, `PhoneApp`, `Mms`, `DownloadService`, and `MountListener`) and statically caches a null-backed `ApplicationContext.sWifiManager`.
   - Defer all system-service access and receiver/observer registration to `StatusBarService.systemReady()`, and check `ServiceManager.getService(...) != null` defensively.
4. **Status bar & icons:** Stock 1.6 `stat_sys` and third-party notification icons are dark glyphs designed for a light bar. The collapsed bar intentionally stays light (periwinkle-tinted gradient + `#788acc` hairline + `#24214a` text) so icons stay legible; the expanded shade uses dark Neotica indigo (`#1f1c42` / `#24214a` / `#292653`) with light text (`#f8f9ff` / `#c8d4ff`).
5. **Product makefiles (`neotica_donut.mk`):**
   - `$(filter-out ...)` does **not** work after `$(call inherit-product, ...)` because AOSP resolves `@inherit:` lazily. To drop a package from `core.mk` (like `GoogleSearch`), patch `build/target/product/core.mk`.
   - Modules with `LOCAL_MODULE_TAGS := eng` auto-install in `eng` builds even if omitted from `PRODUCT_PACKAGES` (e.g. `development/apps/Development` required patching `eng` → `user`).
6. **Product preferences:**
   - **Search:** Homescreen/global search is **on-device only** (`GlobalSearch.apk` kept; `GoogleSearch.apk` and Google search branding dropped).
   - **Launcher icons:** Keep stock AOSP icons except custom NeoticaOS icons for **Browser** and **Settings** (`HoloMarket` and `Neoverse` keep their own APK icons).
   - **Keyguard / Lockscreen:** `LockPatternKeyguardView` already paints the user wallpaper behind `LockScreen`, so `keyguard_screen_lock.xml` only needs a translucent scrim background (`@drawable/neotica_lock_scrim`). Always keep all view IDs bound by `LockScreen.java` in both portrait and `layout-land/` layouts, and keep the hardware **Menu** key working as an unlock fallback alongside `NeoticaUnlockSlider`.
7. **Skia 16-bit glyph ID ceiling, FreeType 2.3 fonts & NeoticaEmoji Color Emoji engine:**
   - In Android 1.6–2.2, `SkScalerContext::charToGlyphID()` sums `numGlyphs` across the base font and all fallback fonts into a 16-bit glyph ID (`<= 65,535`; anything above returns `0`/tofu). Stock Froyo already uses 52,012 glyphs (leaving 13,523 headroom), so fallback fonts (`NotoSansFallback-Regular.ttf`, `NotoSansSymbols-Regular.ttf`, `NotoSansSymbols2-Regular.ttf`, `FHLTR-Regular.ttf` from `NeoticaUI`, plus dual-mode `NeoticaEmoji.ttf` from `neotica-systems/NeoticaEmoji` replacing `OpenMoji-Black.ttf`) stay well within the ceiling (`59,690 / 65,535` on Froyo — 5,845 glyphs of headroom).
   - **Color Emoji & Sequences (`SkNeoticaColorEmoji.{h,cpp}` + `NeoticaCore` Rust + `external/skia/0002`):** `NeoticaEmoji.ttf` (downloaded & SHA-256 verified at build time by `scripts/fetch-prebuilt-apps.sh`) packs `CBLC`/`CBDT` format-17 Noto Color Emoji 18.0 PNGs, metric-matched monochrome `glyf` outlines, and a sorted binary `NEMO` v1 sequence table (flags, single-base skin tones, keycaps, ZWJ). All `CBLC`/`CBDT`/`NEMO` binary parsing, UTF-16 sequence detection/decoding, and premultiplied RGBA resampling live in **`neotica-systems/NeoticaCore`** (a `#![no_std]` Rust C99 staticlib `libneotica_core-armv5te.a` fetched & SHA-256 verified at build time and linked into `libsgl.so` / `libskia.so` and `libneotica_tls.so`). Skia adds `SkMask::kARGB32_Format`, ARGB32/RGB565/4444/A8 color blitters, UTF-16 sequence shaping, and `SkPaint::getTextWidthsUTF16()` for exact cluster width expansion in `Paint.cpp`.
   - **Live Color ↔ Monochrome switcher (zero reboot):** `build.prop` exposes `ro.neotica.color_emoji=1`, `ro.neotica.emoji_sequences=1`, and `persist.neotica.emoji_style=color`. `NeoticaEmojiStyleObserver` in `system_server` mirrors `Settings.System["neotica_emoji_style"]` (`"color"` | `"mono"`) → `persist.neotica.emoji_style` and broadcasts `id.neotica.action.EMOJI_STYLE_CHANGED` so both **Settings → Display** and `NeoticaKeyboard` (`WRITE_SETTINGS`) can switch live.
8. **System-Wide Rust TLS 1.3 (`NeoticaCore v0.4.0` + `NeoticaTLS` + `NeoticaCerts`):**
   - `NeoticaCore` `v0.4.0` (ABI v4) provides a zero-allocation `#![no_std]` Sans-I/O RFC 8446 TLS 1.3 client (`TLS_CHACHA20_POLY1305_SHA256`, `TLS_AES_128_GCM_SHA256`, `TLS_AES_256_GCM_SHA384` + X25519 + RSA-PSS/PKCS#1, ECDSA P-256, Ed25519 + X.509v3/`NCER` v1 validation).
   - `NeoticaTLS` (`scripts/fetch-neotica-tls.sh`) installs Java 1.5 JSSE classes (`id.neotica.tls.*`) into `dalvik/libcore/neotica-tls/` (compiled into `core.jar` on `BOOTCLASSPATH`) and builds `/system/lib/libneotica_tls.so` (linked against `libneotica_core.a`, verifying against `/system/etc/security/cacerts-neotica-der.bin`).
   - `dalvik/0001-neotica-tls13-provider.patch` registers `id.neotica.tls.NeoticaTlsProvider` at priority 1 and sets `ssl.SocketFactory.provider=id.neotica.tls.NeoticaSslSocketFactory` in `security.properties` (enabling TLS 1.3 for `HttpsURLConnection`, `SSLContext.getInstance("TLS")`, and `Apache HttpClient`). `frameworks/base/000{9,8}-neotica-browser-tls13.patch` routes `android.net.http.HttpsConnection` (`Browser.apk` / `WebView`) through `NeoticaSslSocketFactory` as well. `build.prop` exposes `ro.neotica.tls13=1`.

---

## Git, CI & Release Workflow

- **Branching:** Never push directly to `main` and never merge PRs autonomously. Always develop on a feature/fix branch and open a Pull Request against `main`.
- **CI:** `.github/workflows/ci.yml` runs on PRs touching `toolchains/**`, `scripts/**`, `targets/**`, or `ci.yml` (~8–12 min for full Docker AOSP build + firmware validation). Wait for CI to pass before asking the user to merge.
- **Releases:** `.github/workflows/release.yml` automatically builds and publishes a GitHub Release (`NeoticaOS-1.6-donut-firmware-<ver>.tar.gz`, `build.prop`, `SHA256SUMS.txt`) when a `v*` or `donut-v*` tag is pushed. **Never push a release tag without explicit user approval.**
