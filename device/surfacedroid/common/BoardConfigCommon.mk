# SurfaceDroid: board configuration shared by all Surface devices (x86_64, UEFI, GKI).
# Devices set SURFACEDROID_KERNEL_DIR (staged by scripts/aosp-stage-kernel.sh) before including this.

include build/make/target/board/BoardConfigMainlineCommon.mk

TARGET_ARCH := x86_64
TARGET_ARCH_VARIANT := silvermont
TARGET_CPU_ABI := x86_64
TARGET_BOARD_PLATFORM := surfacedroid
TARGET_BOOTLOADER_BOARD_NAME := surfacedroid
TARGET_NO_BOOTLOADER := true

# ------------------------------------------------------------------ kernel and modules
ifeq ($(wildcard $(SURFACEDROID_KERNEL_DIR)/kernel),)
$(error SurfaceDroid kernel not staged in '$(SURFACEDROID_KERNEL_DIR)': run scripts/aosp-stage-kernel.sh)
endif
BOARD_USES_GENERIC_KERNEL_IMAGE := true
BOARD_KERNEL_VERSION := $(strip $(shell cat $(SURFACEDROID_KERNEL_DIR)/kernel_release))

# GKI modules (signed, from the same Kleaf dist as the kernel) -> system_dlkm
BOARD_USES_SYSTEM_DLKMIMAGE := true
BOARD_SYSTEM_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_SYSTEM_DLKM := system_dlkm
BOARD_SYSTEM_KERNEL_MODULES := $(wildcard $(SURFACEDROID_KERNEL_DIR)/system_dlkm/*.ko)

# First stage: only what is needed to reach the disk (SATA for the internal SSD; USB storage,
# NVMe and the filesystems are built into the GKI). Devices list them in SURFACEDROID_RAMDISK_MODULES.
BOARD_VENDOR_RAMDISK_KERNEL_MODULES := \
    $(addprefix $(SURFACEDROID_KERNEL_DIR)/vendor_dlkm/,$(SURFACEDROID_RAMDISK_MODULES))
BOARD_DO_NOT_STRIP_VENDOR_RAMDISK_MODULES := true

# Everything else -> vendor_dlkm, loaded by init (init.surfacedroid.rc)
BOARD_USES_VENDOR_DLKMIMAGE := true
BOARD_VENDOR_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm
BOARD_VENDOR_KERNEL_MODULES := \
    $(filter-out $(BOARD_VENDOR_RAMDISK_KERNEL_MODULES),$(wildcard $(SURFACEDROID_KERNEL_DIR)/vendor_dlkm/*.ko))

# ------------------------------------------------------------------ boot images
# systemd-boot loads the kernel and the ramdisks directly (no boot.img parsing); the images are
# still built so the ramdisks and the command line come out of the standard build.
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
BOARD_BOOTCONFIG += androidboot.hardware=surfacedroid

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
BOARD_SUPER_PARTITION_GROUPS := surfacedroid_dynamic_partitions
BOARD_SURFACEDROID_DYNAMIC_PARTITIONS_PARTITION_LIST := system system_ext product vendor vendor_dlkm system_dlkm
BOARD_SURFACEDROID_DYNAMIC_PARTITIONS_SIZE := 8585740288
BOARD_BUILD_SUPER_IMAGE_BY_DEFAULT := true

# A/B with Virtual A/B compression (Android's default): super holds slot A only; the other slot's
# data lives as copy-on-write snapshots in /data during an update. systemd-boot boots slot _a
# (androidboot.slot_suffix) until a boot-control-aware loader is added.
AB_OTA_UPDATER := true
AB_OTA_PARTITIONS += boot init_boot vendor_boot system system_ext product vendor vendor_dlkm system_dlkm

# Bring-up: no AVB (systemd-boot cannot verify it); added with signed images later.
BOARD_AVB_ENABLE := false

# ------------------------------------------------------------------ graphics
TARGET_USES_HWC2 := true
USE_OPENGL_RENDERER := true
TARGET_VULKAN_SUPPORT := true

# ------------------------------------------------------------------ Wi-Fi (mac80211/cfg80211, nl80211)
BOARD_WPA_SUPPLICANT_DRIVER := NL80211
BOARD_HOSTAPD_DRIVER := NL80211
WPA_SUPPLICANT_VERSION := VER_0_8_X
WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true

# ------------------------------------------------------------------ misc
BOARD_USES_GENERIC_AUDIO := false
BOARD_MALLOC_ALIGNMENT := 16
BOARD_VENDOR_SEPOLICY_DIRS += device/surfacedroid/common/sepolicy/vendor
