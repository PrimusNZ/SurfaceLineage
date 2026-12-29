# SurfaceLineage: product configuration shared by all Surface devices.
# A tablet with an optional keyboard/touchpad (Type Cover), booted by systemd-boot from a GPT disk.

# System, system_ext and product: the generic AOSP (GSI-style) partitions.
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, device/microsoft/surface-common/surface_system.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_system_ext.mk)
$(call inherit-product, device/microsoft/surface-common/surface_product.mk)

# Vendor base, GKI generic ramdisk (init_boot), emulated storage.
$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_vendor.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/generic_ramdisk.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/emulated_storage.mk)
$(call inherit-product, frameworks/native/build/tablet-10in-xhdpi-2048-dalvik-heap.mk)

PRODUCT_SHIPPING_API_LEVEL := 37
PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_COMPRESSED_APEX := false
PRODUCT_CHARACTERISTICS := tablet
DEVICE_MANIFEST_FILE += device/microsoft/surface-common/manifest.xml
PRODUCT_SOONG_NAMESPACES += vendor/surfacelineage/mesa

# ------------------------------------------------------------------ hardware features
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/tablet_core_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/tablet_core_hardware.xml \
    frameworks/native/data/etc/android.hardware.touchscreen.multitouch.jazzhand.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.touchscreen.multitouch.jazzhand.xml \
    frameworks/native/data/etc/android.hardware.usb.host.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.usb.host.xml \
    frameworks/native/data/etc/android.hardware.wifi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.xml \
    frameworks/native/data/etc/android.hardware.bluetooth.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth.xml \
    frameworks/native/data/etc/android.hardware.bluetooth_le.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth_le.xml \
    frameworks/native/data/etc/android.hardware.sensor.accelerometer.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.accelerometer.xml \
    frameworks/native/data/etc/android.hardware.sensor.gyroscope.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.gyroscope.xml \
    frameworks/native/data/etc/android.hardware.sensor.light.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.light.xml \
    frameworks/native/data/etc/android.hardware.sensor.compass.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.compass.xml \
    frameworks/native/data/etc/android.hardware.camera.external.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.external.xml \
    frameworks/native/data/etc/android.hardware.camera.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.xml \
    frameworks/native/data/etc/android.hardware.camera.front.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.front.xml \
    frameworks/native/data/etc/android.software.verified_boot.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.verified_boot.xml

# Lines of text that the boot animation shows under the tablet after an update (made by
# boot/animation/messages.js in the repo)
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/bootanimation/update-starting.png:$(TARGET_COPY_OUT_PRODUCT)/media/bootanimation-update-starting.png \
    device/microsoft/surface-common/bootanimation/update-failed.png:$(TARGET_COPY_OUT_PRODUCT)/media/bootanimation-update-failed.png

# ------------------------------------------------------------------ boot, init, storage
PRODUCT_PACKAGES += surface_dlkm_loader
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/fstab.surface:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.surface \
    device/microsoft/surface-common/fstab.surface:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.surface \
    device/microsoft/surface-common/fstab.surface_live:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.surface_live \
    device/microsoft/surface-common/fstab.surface_live:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.surface_live \
    device/microsoft/surface-common/init/surface-live-ram.sh:$(TARGET_COPY_OUT_VENDOR)/etc/surface-live-ram.sh \
    device/microsoft/surface-common/init/surface-grow-data.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/surface-grow-data.rc \
    device/microsoft/surface-common/init/surface-grow-data.sh:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/grow-data.sh \
    device/microsoft/surface-common/init/init.surface.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/hw/init.surface.rc \
    device/microsoft/surface-common/init/surface-defaults.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/surface-defaults.rc \
    device/microsoft/surface-common/init/surface-defaults.sh:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/defaults.sh \
    device/microsoft/surface-common/ueventd.surface.rc:$(TARGET_COPY_OUT_VENDOR)/etc/ueventd.rc

# Boot control: which of the two system copies starts, through systemd-boot (boot_control/)
PRODUCT_PACKAGES += android.hardware.boot-service.surface

# ------------------------------------------------------------------ graphics
# Mesa (vendor/surfacelineage/mesa, scripts/mesa-build.sh): crocus GLES + hasvk Vulkan on Haswell,
# iris GLES + anv Vulkan on Skylake and newer.
# minigbm allocates (i915 backend), drm_hwcomposer composes on the KMS device. SwiftShader is the
# fallback for VMs and unsupported GPUs (ro.hardware.egl/vulkan chosen in init.surface.rc).
PRODUCT_PACKAGES += \
    surfacelineage_mesa_intel \
    libdrm \
    android.hardware.graphics.allocator-service.minigbm \
    mapper.minigbm \
    android.hardware.composer.hwc3-service.drm \
    vulkan.pastel \
    libEGL_angle \
    libGLESv1_CM_angle \
    libGLESv2_angle
PRODUCT_REQUIRES_INSECURE_EXECMEM_FOR_SWIFTSHADER := true
# minigbm: build its gralloc library with the Intel (i915/xe) backend; the default "generic"
# backend cannot allocate on i915 ("Failed to initialize driver").
$(call soong_config_set,minigbm,platform,intel)
PRODUCT_VENDOR_PROPERTIES += ro.vendor.hwc.use_overlay_planes=false
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.vulkan.level-0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.level.xml \
    frameworks/native/data/etc/android.hardware.vulkan.version-1_1.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.version.xml \
    frameworks/native/data/etc/android.hardware.opengles.aep.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.opengles.aep.xml

# ------------------------------------------------------------------ sensors (IIO: HID sensor hub)
PRODUCT_PACKAGES += android.hardware.sensors-service.surface

# ------------------------------------------------------------------ display brightness
# One file per Surface panel, picked by the screen's ID: brightness levels in nits and the
# automatic brightness curve. A panel without a file uses the curve in the framework overlay.
PRODUCT_COPY_FILES += \
    $(foreach f,$(notdir $(wildcard device/microsoft/surface-common/displayconfig/display_id_*.xml)),\
        device/microsoft/surface-common/displayconfig/$(f):$(TARGET_COPY_OUT_VENDOR)/etc/displayconfig/$(f))

# ------------------------------------------------------------------ navigation
# Always show the 3-button navigation bar (no hardware navigation keys; also with the Type Cover)
PRODUCT_PRODUCT_PROPERTIES += qemu.hw.mainkeys=0

# ------------------------------------------------------------------ input
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/input/Vendor_1b96_Product_1b05.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_1b96_Product_1b05.idc \
    device/microsoft/surface-common/input/Vendor_1b96_Product_006a.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_1b96_Product_006a.idc \
    device/microsoft/surface-common/input/Vendor_1b96_Product_0021.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_1b96_Product_0021.idc \
    device/microsoft/surface-common/input/Vendor_1b96_Product_0023.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_1b96_Product_0023.idc \
    device/microsoft/surface-common/input/Vendor_045e_Product_07e8.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_045e_Product_07e8.idc \
    device/microsoft/surface-common/input/Surface_Pro_3_4_Buttons.kl:$(TARGET_COPY_OUT_VENDOR)/usr/keylayout/Surface_Pro_3_4_Buttons.kl
# Multi-touch and pen on models with an Intel touch controller (Surface Pro 4 and newer): iptsd, from
# scripts/iptsd-stage.sh. surface_touch starts it only where there is one.
PRODUCT_SOONG_NAMESPACES += vendor/surfacelineage/iptsd
PRODUCT_PACKAGES += surface_touch surfacelineage_iptsd surfacelineage_iptsd_presets

# ------------------------------------------------------------------ base HALs
PRODUCT_PACKAGES += \
    com.android.hardware.keymint.rust_nonsecure \
    com.android.hardware.gatekeeper.nonsecure \
    com.android.hardware.authsecret \
    com.android.hardware.dumpstate \
    com.android.hardware.memtrack \
    com.android.hardware.power \
    com.android.hardware.thermal \
    android.hardware.health-service.example \
    android.hardware.usb-service.example \
    android.hardware.lights-service.example
PRODUCT_VENDOR_PROPERTIES += ro.hardware.keystore_desede=true

# ------------------------------------------------------------------ audio (AOSP AIDL HAL, ALSA)
PRODUCT_PACKAGES += com.android.hardware.audio
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/audio/audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_policy_configuration.xml \
    device/microsoft/surface-common/audio/primary_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/primary_audio_policy_configuration.xml \
    frameworks/av/services/audiopolicy/config/bluetooth_with_le_audio_policy_configuration_7_0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/bluetooth_with_le_audio_policy_configuration_7_0.xml
# AOSP's r_submix, USB, volume tables and effects configs
$(call inherit-product, frameworks/av/services/audiopolicy/audio_policy_config_vendor_1.mk)
$(call inherit-product, hardware/interfaces/audio/aidl/default/audio_effects.mk)

# ------------------------------------------------------------------ Wi-Fi (wpa_supplicant, nl80211)
# AOSP's supplicant APEX: wpa_supplicant + hostapd, their init scripts and wpa_supplicant.conf
# No vendor Wi-Fi HAL (mwifiex has no vendor library): the framework drives wpa_supplicant and
# wificond directly over nl80211. The Marvell driver names its interfaces mlan0 and p2p0.
# wificond: Android 17's RELEASE_DISABLE_WIFICOND leaves it out for devices shipping after API 33,
# expecting a vendor Wi-Fi HAL instead; mwifiex has none, so add it back (as AOSP's desktop product does).
PRODUCT_PACKAGES += \
    wificond \
    com.android.hardware.wpa_supplicant \
    SurfaceLineageSettingsProviderOverlay \
    SurfaceLineageFrameworkOverlay \
    SurfaceLineageApertureOverlay \
    SurfaceLineageLauncherOverlay \
    SurfaceLineageWifiOverlay
# Wi-Fi Direct (P2P) is off for now: no wifi.direct feature or
# interface, so wpa_supplicant only manages mlan0 while Wi-Fi bring-up is debugged.
PRODUCT_VENDOR_PROPERTIES += \
    wifi.interface=mlan0

# ------------------------------------------------------------------ screen recording
# No hardware video encoder: record the screen at 1080x720 and at most 30 fps so software
# encoding keeps up (android/patches/frameworks/base).
PRODUCT_SYSTEM_EXT_PROPERTIES += \
    ro.surfacelineage.screenrecord.max_size=1080 \
    ro.surfacelineage.screenrecord.max_fps=30

# ------------------------------------------------------------------ time zone
# No phone network or location source: set the time zone from the public IP address over HTTPS
# (timezone/). Network time (NTP) is Android's default and needs nothing extra.
PRODUCT_PACKAGES += SurfaceLineageTimeZone

# ------------------------------------------------------------------ Bluetooth (HCI user channel)
PRODUCT_PACKAGES += android.hardware.bluetooth-service.default
PRODUCT_PRODUCT_PROPERTIES += bluetooth.device.class_of_device=90,1,12
# Bluetooth profiles for a tablet without telephony: audio out with media controls, HID devices,
# file sharing, tethering (needs CONFIG_BT_BNEP in the kernel, not yet), LE basics, hearing aids.
# No HFP/PBAP/MAP (phone calls, contacts, messages).
PRODUCT_PRODUCT_PROPERTIES += \
    bluetooth.profile.a2dp.source.enabled=true \
    bluetooth.profile.avrcp.target.enabled=true \
    bluetooth.profile.hid.host.enabled=true \
    bluetooth.profile.opp.enabled=true \
    bluetooth.profile.pan.nap.enabled=true \
    bluetooth.profile.pan.panu.enabled=true \
    bluetooth.profile.gatt.enabled=true \
    bluetooth.profile.asha.central.enabled=true

# ------------------------------------------------------------------ cameras (UVC)
PRODUCT_PACKAGES += android.hardware.camera.provider-V1-external-service
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/camera/external_camera_config.xml:$(TARGET_COPY_OUT_VENDOR)/etc/external_camera_config.xml

# ------------------------------------------------------------------ cameras (built in, Intel IPU3)
# libcamera (scripts/libcamera-stage.sh, built with the settings in BoardConfigCommon.mk) behind LineageOS's
# camera service. It finds no cameras on models with USB cameras.
PRODUCT_PACKAGES += \
    android.hardware.camera.provider-service.lineage \
    camera.libcamera \
    libcamera \
    libcamera-base \
    libcamera-cam \
    ipa_ipu3.so \
    ipa_ipu3.so.sign \
    ipu3_ipa_proxy
PRODUCT_VENDOR_PROPERTIES += ro.hardware.camera=libcamera
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/camera/libcamera.yaml:$(TARGET_COPY_OUT_VENDOR)/etc/libcamera/configuration.yaml \
    vendor/surfacelineage/libcamera/src/src/ipa/ipu3/data/uncalibrated.yaml:$(TARGET_COPY_OUT_VENDOR)/etc/libcamera/ipa/ipu3/uncalibrated.yaml

# ------------------------------------------------------------------ debugging (userdebug)
ifneq ($(TARGET_BUILD_VARIANT),user)
PRODUCT_PRODUCT_PROPERTIES += persist.logd.logpersistd=logcatd persist.logd.logpersistd.size=16
# Bigger log buffers so the boot log covers a whole test session
PRODUCT_PRODUCT_PROPERTIES += ro.logd.size=16M
# Bring-up: boot logs (see surface-bootlog.sh)
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/init/surface-bootlog.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/surface-bootlog.rc \
    device/microsoft/surface-common/init/surface-bootlog.sh:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/bootlog.sh
endif
PRODUCT_PRODUCT_PROPERTIES += ro.adb.secure=1
PRODUCT_VENDOR_PROPERTIES += media.c2.hal.selection=aidl
# Codec2 input surfaces (screen recording, camera/GPU-to-encoder) in-process: there is no OMX and
# no Codec2 InputSurface service, and without this mediaserver crashes in createInputSurface().
# Linear buffers from DMA-BUF heaps. Same as Cuttlefish.
PRODUCT_VENDOR_PROPERTIES += \
    debug.stagefright.c2inputsurface=-1 \
    debug.c2.use_dmabufheaps=1
# Note: Mesa's gralloc0 "CrOS API" path (gralloc.minigbm_intel + ro.hardware.gralloc) does NOT
# work here: buffers come from the stable-C mapper and are never registered with the gralloc0
# module, so every EGL image import failed and SurfaceFlinger crash-looped (2026-12-22).
# Instead, gralloc.surfacelineage (gralloc_shim/) gives Mesa's fallback the YUV plane layout of
# minigbm buffers through lock_ycbcr, so video frames can be imported.
PRODUCT_PACKAGES += gralloc.surfacelineage
PRODUCT_VENDOR_PROPERTIES += ro.hardware.gralloc=surfacelineage
# Audio diagnostics (userdebug)
PRODUCT_PACKAGES_DEBUG += tinymix tinyplay tinypcminfo

# Apps not shipped: Contacts (remove-packages/Android.mk)
PRODUCT_PACKAGES += SurfaceLineageRemovePackages

# Root: KernelSU is built into the kernel; the official manager app (scripts/kernelsu-stage.sh) is
# shipped unmodified and installed as a normal app on first boot.
PRODUCT_SOONG_NAMESPACES += vendor/surfacelineage/kernelsu
PRODUCT_PACKAGES += surfacelineage_kernelsu_apk
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/init/surface-ksu-install.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/surface-ksu-install.rc \
    device/microsoft/surface-common/init/surface-ksu-install.sh:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/ksu-install.sh

# ------------------------------------------------------------------ app stores
# F-Droid and Aurora Store (scripts/app-stores-stage.sh). surface-defaults.sh gives Aurora Store its
# permissions.
PRODUCT_SOONG_NAMESPACES += vendor/surfacelineage/app-stores
PRODUCT_PACKAGES += \
    SurfaceLineageFDroid \
    SurfaceLineageAuroraStore

# ------------------------------------------------------------------ keyboard
# Gboard, only when it has been staged (scripts/gboard-stage.sh). surface-defaults.sh makes it the
# default keyboard; the standard keyboard stays installed.
ifneq ($(wildcard vendor/surfacelineage/gboard/Android.bp),)
PRODUCT_SOONG_NAMESPACES += vendor/surfacelineage/gboard
PRODUCT_PACKAGES += SurfaceLineageGboard
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/keyboard/initial-package-stopped-states-gboard.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/sysconfig/initial-package-stopped-states-gboard.xml
endif

# ------------------------------------------------------------------ wallpaper
# Sets the lock screen picture on a new installation (wallpaper/). The home screen's default is in
# overlay/Framework.
PRODUCT_PACKAGES += SurfaceLineageWallpaper

# ------------------------------------------------------------------ installer
# Install SurfaceLineage app (shown only when running from the USB stick) and its root back end,
# which copies the live system to an internal drive (installer/).
PRODUCT_PACKAGES += SurfaceLineageInstaller
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/installer/installer.sh:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/installer.sh \
    device/microsoft/surface-common/installer/surfacelineage-installer.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/surfacelineage-installer.rc

# ------------------------------------------------------------------ updates
# Default update address, set in config.mk
include device/microsoft/surface-common/config.mk
# The Updater app is only included when an update address is set (normally in config.local.mk)
ifneq ($(strip $(SURFACELINEAGE_UPDATE_ADDRESS)),)
PRODUCT_PRODUCT_PROPERTIES += lineage.updater.uri=$(strip $(SURFACELINEAGE_UPDATE_ADDRESS))
else
PRODUCT_PACKAGES += SurfaceLineageNoUpdater
endif

# ------------------------------------------------------------------ DEVELOPMENT DEFAULTS
# Development only - turn off (SURFACELINEAGE_DEV_DEFAULTS := false) before a release. Also set
# SURFACELINEAGE_DEV_DEFAULTS=false when running scripts/lineage-image.sh (KernelSU shell root).
#  - Developer options and adb on at every boot, once setup is finished (dev/surfacelineage-dev.rc)
#  - adb over Wi-Fi on port 5555, trusting the build computer's adb key (dev/adb_keys) without pairing
SURFACELINEAGE_DEV_DEFAULTS ?= true
ifeq ($(SURFACELINEAGE_DEV_DEFAULTS),true)
PRODUCT_ADB_KEYS := device/microsoft/surface-common/dev/adb_keys
PRODUCT_PRODUCT_PROPERTIES += service.adb.tcp.port=5555
PRODUCT_COPY_FILES += \
    device/microsoft/surface-common/dev/surfacelineage-dev.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/surfacelineage-dev.rc \
    device/microsoft/surface-common/dev/surfacelineage-dev-defaults.sh:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/dev-defaults.sh \
    device/microsoft/surface-common/dev/ksu-allowlist-header-v4.bin:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/ksu-allowlist-header-v4.bin \
    device/microsoft/surface-common/dev/ksu-shell-entry-v4.bin:$(TARGET_COPY_OUT_PRODUCT)/etc/surfacelineage/ksu-shell-entry-v4.bin
endif

# Default volumes at 80% of each stream's steps: media 12 of 15, call 4 of 5, alarm and system 6 of 7
# (ring and notification are set on first start by surface-defaults.sh)
PRODUCT_PRODUCT_PROPERTIES += \
    ro.config.media_vol_default=12 \
    ro.config.vc_call_vol_default=4 \
    ro.config.alarm_vol_default=6 \
    ro.config.system_vol_default=6
