#
# NeoticaOS 1.6 (Donut) — Custom AOSP Firmware for the Neotica Ecosystem
#
# Built on AOSP android-1.6_r2 for the Goldfish ARM926EJ-S virtual board
# (MiniDroid QEMU 11 engine).
#
# Inherits core.mk directly (rather than sdk.mk) so AOSP's silent SdkSetup is
# omitted cleanly in favor of NeoticaSetup while preserving Goldfish vold.conf,
# input methods, and Pico TTS language data.
#

$(call inherit-product, $(SRC_TARGET_DIR)/product/core.mk)

PRODUCT_PACKAGES += \
    AlarmClock \
    Camera \
    Calculator \
    DrmProvider \
    Email \
    Fallback \
    GlobalSearch \
    Launcher \
    Music \
    Mms \
    Settings \
    sqlite3

# Goldfish SD card volume config (goldfish_mmc.0 -> /sdcard)
PRODUCT_COPY_FILES += \
    development/data/etc/vold.conf:system/etc/vold.conf

# Pre-installed Neotica ecosystem apps (staged by scripts/fetch-prebuilt-apps.sh)
PRODUCT_COPY_FILES += \
    vendor/neotica/prebuilt/HoloMarket.apk:system/app/HoloMarket.apk \
    vendor/neotica/prebuilt/Neoverse.apk:system/app/Neoverse.apk \
    vendor/neotica/prebuilt/NeoticaSetup.apk:system/app/NeoticaSetup.apk \
    vendor/neotica/prebuilt/NeoticaKeyboard.apk:system/app/NeoticaKeyboard.apk

# Modern Unicode, monochrome Emoji 17.0 & FH-LTR fallback fonts (installed by NeoticaUI)
PRODUCT_COPY_FILES += \
    vendor/neotica/fonts/NotoSansFallback-Regular.ttf:system/fonts/NotoSansFallback-Regular.ttf \
    vendor/neotica/fonts/OpenMoji-Black.ttf:system/fonts/OpenMoji-Black.ttf \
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
PRODUCT_NAME := neotica_donut
PRODUCT_DEVICE := generic
PRODUCT_BRAND := Neotica
PRODUCT_MANUFACTURER := Neotica
PRODUCT_MODEL := Neotica MiniDroid 1.6

# Default to English (US) while preserving multi-locale support
PRODUCT_LOCALES := \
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
    ro.neotica.codename=Donut \
    ro.neotica.maintainer=Neotica \
    persist.sys.language=en \
    persist.sys.country=US
