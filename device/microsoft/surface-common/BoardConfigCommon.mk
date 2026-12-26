# SurfaceLineage: board configuration shared by all Surface devices (x86_64, UEFI, GKI).
# Devices set SURFACE_KERNEL_DIR (staged by scripts/aosp-stage-kernel.sh) before including this.

include build/make/target/board/BoardConfigMainlineCommon.mk

TARGET_ARCH := x86_64
TARGET_ARCH_VARIANT := silvermont
TARGET_CPU_ABI := x86_64
TARGET_BOARD_PLATFORM := surface
TARGET_BOOTLOADER_BOARD_NAME := surface
TARGET_NO_BOOTLOADER := true

# Boot animation, instead of LineageOS's own (made by boot/animation/render.js in the repo)
TARGET_BOOTANIMATION := device/microsoft/surface-common/bootanimation/bootanimation.zip

# ------------------------------------------------------------------ kernel and modules
ifeq ($(wildcard $(SURFACE_KERNEL_DIR)/kernel),)
$(error SurfaceLineage kernel not staged in '$(SURFACE_KERNEL_DIR)': run scripts/aosp-stage-kernel.sh)
endif
BOARD_USES_GENERIC_KERNEL_IMAGE := true
BOARD_KERNEL_VERSION := $(strip $(shell cat $(SURFACE_KERNEL_DIR)/kernel_release))

# GKI modules (signed, from the same Kleaf dist as the kernel) -> system_dlkm
BOARD_USES_SYSTEM_DLKMIMAGE := true
BOARD_SYSTEM_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_SYSTEM_DLKM := system_dlkm
BOARD_SYSTEM_KERNEL_MODULES := $(wildcard $(SURFACE_KERNEL_DIR)/system_dlkm/*.ko)

# First stage: only what is needed to reach the disk (SATA for the internal SSD; USB storage,
# NVMe and the filesystems are built into the GKI). Devices list them in SURFACE_RAMDISK_MODULES.
BOARD_VENDOR_RAMDISK_KERNEL_MODULES := \
    $(addprefix $(SURFACE_KERNEL_DIR)/vendor_dlkm/,$(SURFACE_RAMDISK_MODULES))
BOARD_DO_NOT_STRIP_VENDOR_RAMDISK_MODULES := true

# Everything else -> vendor_dlkm, loaded by init (init.surface.rc)
BOARD_USES_VENDOR_DLKMIMAGE := true
BOARD_VENDOR_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm
BOARD_VENDOR_KERNEL_MODULES := \
    $(filter-out $(BOARD_VENDOR_RAMDISK_KERNEL_MODULES),$(wildcard $(SURFACE_KERNEL_DIR)/vendor_dlkm/*.ko))

# ------------------------------------------------------------------ boot images
# systemd-boot loads the kernel and the ramdisks directly (no boot.img parsing); the images are
# still built so the ramdisks come out of the standard build. The kernel command line and bootconfig
# used are in scripts/lineage-bootfs.sh and scripts/lineage-image.sh.
BOARD_BOOT_HEADER_VERSION := 4
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_INIT_BOOT_HEADER_VERSION := 4
BOARD_MKBOOTIMG_INIT_ARGS += --header_version $(BOARD_INIT_BOOT_HEADER_VERSION)
BOARD_RAMDISK_USE_LZ4 := true
BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_INIT_BOOT_IMAGE_PARTITION_SIZE := 8388608
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_FLASH_BLOCK_SIZE := 4096
BOARD_KERNEL_CMDLINE += firmware_class.path=/vendor/firmware log_buf_len=1M
BOARD_BOOTCONFIG += androidboot.hardware=surface
# SELinux permissive until the hardware bring-up is done; the policy stays.
BOARD_BOOTCONFIG += androidboot.selinux=permissive

# ------------------------------------------------------------------ partitions
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_USES_SYSTEM_EXTIMAGE := true
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
BOARD_USES_PRODUCTIMAGE := true
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_PRODUCT := product
BOARD_USES_VENDORIMAGE := true
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_VENDOR := vendor
BOARD_USES_METADATA_PARTITION := true
TARGET_USERIMAGES_USE_F2FS := true
BOARD_USERDATAIMAGE_FILE_SYSTEM_TYPE := f2fs
BOARD_USERDATAIMAGE_PARTITION_SIZE := 2147483648

BOARD_SUPER_PARTITION_SIZE := 8589934592
BOARD_SUPER_PARTITION_GROUPS := surface_dynamic_partitions
BOARD_SURFACE_DYNAMIC_PARTITIONS_PARTITION_LIST := system system_ext product vendor vendor_dlkm system_dlkm
# Two full copies of the system: each may use up to half of super (4 GiB less 4 MiB for metadata)
BOARD_SURFACE_DYNAMIC_PARTITIONS_SIZE := 4290772992
BOARD_BUILD_SUPER_IMAGE_BY_DEFAULT := true

# A/B updates with two full system copies (no Virtual A/B snapshots). The kernel and ramdisk are
# updated with them, as the bootfs partition: scripts/lineage-ota.sh adds it to the update, because
# its image is made after the build (scripts/lineage-bootfs.sh).
AB_OTA_UPDATER := true
AB_OTA_PARTITIONS := $(BOARD_SURFACE_DYNAMIC_PARTITIONS_PARTITION_LIST)
TARGET_NO_RECOVERY := true

# Never sign a build with Android's test keys: they are public. scripts/lineage-build.sh sets your keys.
ifeq ($(filter-out build/make/target/product/security/%,$(PRODUCT_DEFAULT_DEV_CERTIFICATE)),)
$(error SurfaceLineage needs your own signing keys: run scripts/make-keys.sh, then scripts/lineage-build.sh)
endif

# Bring-up: no AVB (systemd-boot cannot verify it); added with signed images later.
BOARD_AVB_ENABLE := false

# ------------------------------------------------------------------ graphics
TARGET_USES_HWC2 := true
USE_OPENGL_RENDERER := true
TARGET_VULKAN_SUPPORT := true

# ------------------------------------------------------------------ cameras (libcamera)
# Built-in cameras behind an Intel IPU3 (Surface Pro 4 and similar): libcamera, staged by
# scripts/libcamera-stage.sh and built by aospext. USB cameras don't use it.
SURFACE_LIBCAMERA_DIR := vendor/surfacelineage/libcamera
BOARD_BUILD_AOSPEXT_LIBCAMERA := true
BOARD_LIBCAMERA_SRC_DIR := $(SURFACE_LIBCAMERA_DIR)/src
BOARD_LIBCAMERA_PATCHES_DIRS := $(SURFACE_LIBCAMERA_DIR)/patches
BOARD_LIBCAMERA_PIPELINES := ipu3
BOARD_LIBCAMERA_IPAS := ipu3
BOARD_LIBCAMERA_SHARED_LIBRARIES := libc libc++ libdl liblog libcutils libutils libhardware libui \
    libcamera_metadata libexif libjpeg libyuv libevent libcrypto
BOARD_LIBCAMERA_STATIC_LIBRARIES := libyaml
BOARD_LIBCAMERA_PKGCONFIGS := dl libexif libjpeg libyuv libevent_pthreads libcrypto yaml-0.1 libhardware \
    libui libcamera_metadata
BOARD_LIBCAMERA_EXTRA_MESON_ARGS := \
    -Dandroid=enabled \
    -Dandroid_platform=aosp \
    -Dudev=disabled \
    -Dtracing=disabled \
    -Dv4l2=disabled \
    -Dgstreamer=disabled \
    -Dqcam=disabled \
    -Dpycamera=disabled \
    -Ddocumentation=disabled \
    -Dsoftisp-gpu=disabled \
    -Dlibdw=disabled \
    -Dlibunwind=disabled \
    -Dcam-output-kms=disabled \
    -Dcam-output-sdl2=disabled \
    -Dapps-output-dng=disabled \
    -Drpi-awb-nn=disabled
# The .so.0.8 links are the names the libraries look each other up by. The IPU3 image tuning module goes in
# unstripped (libetc): stripping would break its signature, and libcamera would run it in a separate process.
BOARD_LIBCAMERA_TARGETS := \
    lib:libcamera.so::libcamera:.so.0.8 \
    lib:libcamera-base.so::libcamera-base:.so.0.8 \
    bin:cam::libcamera-cam:
BOARD_LIBCAMERA_EXTRA_TARGETS := \
    lib:libcamera-hal.so:hw:camera.libcamera: \
    libetc:libcamera/ipa/ipa_ipu3.so:libcamera/ipa:ipa_ipu3.so: \
    libetc:libcamera/ipa/ipa_ipu3.so.sign:libcamera/ipa:ipa_ipu3.so.sign: \
    bin:libcamera/ipu3_ipa_proxy:libcamera:ipu3_ipa_proxy:

# ------------------------------------------------------------------ Wi-Fi (mac80211/cfg80211, nl80211)
BOARD_WPA_SUPPLICANT_DRIVER := NL80211
BOARD_HOSTAPD_DRIVER := NL80211
WPA_SUPPLICANT_VERSION := VER_0_8_X

# ------------------------------------------------------------------ misc
BOARD_USES_GENERIC_AUDIO := false
BOARD_MALLOC_ALIGNMENT := 16
BOARD_VENDOR_SEPOLICY_DIRS += device/microsoft/surface-common/sepolicy/vendor
# Rules for SurfaceLineage's own scripts in /product, and the types they share with the vendor's rules
PRODUCT_PUBLIC_SEPOLICY_DIRS += device/microsoft/surface-common/sepolicy/product_public
PRODUCT_PRIVATE_SEPOLICY_DIRS += device/microsoft/surface-common/sepolicy/product_private
