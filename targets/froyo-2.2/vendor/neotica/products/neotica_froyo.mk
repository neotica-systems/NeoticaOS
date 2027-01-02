#
# NeoticaOS 2.2 (Froyo) — Custom AOSP Firmware for the Neotica Ecosystem
#
# Built on AOSP android-2.2.3_r2.1 for the Goldfish ARM926EJ-S virtual board
# (MiniDroid QEMU 11 engine).
#
# Inherits core.mk directly (rather than sdk.mk / generic.mk) so AOSP's silent
# SdkSetup / Provision and SDK test clutter are omitted cleanly in favor of
# NeoticaSetup while preserving Goldfish vold.fstab, input methods, and Pico TTS.
#

$(call inherit-product, $(SRC_TARGET_DIR)/product/core.mk)

PRODUCT_PACKAGES += \
    AccountAndSyncSettings \
    DeskClock \
    Camera \
    Calculator \
    CertInstaller \
    DrmProvider \
    Email \
    Fallback \
    Gallery \
    Launcher2 \
    libneotica_tls \
    LiveWallpapersPicker \
    Music \
    Mms \
    QuickSearchBox \
    Settings \
    sqlite3

# Goldfish SD card volume config (goldfish_mmc.0 -> /mnt/sdcard), UI/camera sounds & NCER v1 trust store
PRODUCT_COPY_FILES += \
    system/core/rootdir/etc/vold.fstab:system/etc/vold.fstab \
    vendor/neotica/certs/cacerts-neotica-der.bin:system/etc/security/cacerts-neotica-der.bin \
    frameworks/base/data/sounds/effects/camera_click.ogg:system/media/audio/ui/camera_click.ogg \
    frameworks/base/data/sounds/effects/VideoRecord.ogg:system/media/audio/ui/VideoRecord.ogg \
    frameworks/base/data/etc/android.hardware.camera.autofocus.xml:system/etc/permissions/android.hardware.camera.autofocus.xml

# Pre-installed Neotica ecosystem apps (staged by scripts/fetch-prebuilt-apps.sh)
PRODUCT_COPY_FILES += \
    vendor/neotica/prebuilt/HoloMarket.apk:system/app/HoloMarket.apk \
    vendor/neotica/prebuilt/Neoverse.apk:system/app/Neoverse.apk \
    vendor/neotica/prebuilt/NeoticaSetup.apk:system/app/NeoticaSetup.apk \
    vendor/neotica/prebuilt/NeoticaKeyboard.apk:system/app/NeoticaKeyboard.apk

# Modern Unicode, dual-mode Color/Mono Emoji 18.0 (NeoticaEmoji) & FH-LTR fallback fonts
PRODUCT_COPY_FILES += \
    vendor/neotica/fonts/NeoticaEmoji.ttf:system/fonts/NeoticaEmoji.ttf \
    vendor/neotica/fonts/NotoSansFallback-Regular.ttf:system/fonts/NotoSansFallback-Regular.ttf \
    vendor/neotica/fonts/NotoSansSymbols-Regular.ttf:system/fonts/NotoSansSymbols-Regular.ttf \
    vendor/neotica/fonts/NotoSansSymbols2-Regular.ttf:system/fonts/NotoSansSymbols2-Regular.ttf \
    vendor/neotica/fonts/FHLTR-Regular.ttf:system/fonts/FHLTR-Regular.ttf

# Include available languages for Pico TTS in the system image
include external/svox/pico/lang/PicoLangDeDeInSystem.mk
include external/svox/pico/lang/PicoLangEnGBInSystem.mk
include external/svox/pico/lang/PicoLangEnUsInSystem.mk
include external/svox/pico/lang/PicoLangEsEsInSystem.mk
include external/svox/pico/lang/PicoLangFrFrInSystem.mk
include external/svox/pico/lang/PicoLangItItInSystem.mk

# Product identity (ro.product.name / device / brand / manufacturer / model)
PRODUCT_NAME := neotica_froyo
PRODUCT_DEVICE := generic
PRODUCT_BRAND := Neotica
PRODUCT_MANUFACTURER := Neotica
PRODUCT_MODEL := Neotica MiniDroid 2.2

# Default to English (US) while preserving multi-locale and mdpi/hdpi/ldpi resources
PRODUCT_LOCALES := \
    mdpi \
    hdpi \
    ldpi \
    en_US \
    en_GB \
    id_ID \
    ja_JP \
    fr_FR \
    de_DE \
    es_ES \
    it_IT \
    zh_CN \
    zh_TW \
    ko_KR \
    ru_RU

# Neotica build properties (values without spaces for build/core/Makefile foreach)
PRODUCT_PROPERTY_OVERRIDES += \
    ro.neotica.os=NeoticaOS \
    ro.neotica.codename=Froyo \
    ro.neotica.maintainer=Neotica \
    ro.neotica.color_emoji=1 \
    ro.neotica.emoji_sequences=1 \
    ro.neotica.tls13=1 \
    persist.neotica.emoji_style=color \
    persist.sys.language=en \
    persist.sys.country=US
