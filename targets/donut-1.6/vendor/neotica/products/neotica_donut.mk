#
# NeoticaOS 1.6 (Donut) — Custom AOSP Firmware for the Neotica Ecosystem
#
# Built on AOSP android-1.6_r2 for the Goldfish ARM926EJ-S virtual board
# (MiniDroid QEMU 11 engine).
#

$(call inherit-product, $(SRC_TARGET_DIR)/product/sdk.mk)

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

# Pre-installed Neotica ecosystem apps (staged by scripts/fetch-prebuilt-apps.sh)
PRODUCT_COPY_FILES += \
    vendor/neotica/prebuilt/HoloMarket.apk:system/app/HoloMarket.apk \
    vendor/neotica/prebuilt/Neoverse.apk:system/app/Neoverse.apk
