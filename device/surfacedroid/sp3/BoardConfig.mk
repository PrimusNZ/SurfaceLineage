# SurfaceDroid board configuration for the Surface Pro 3.
SURFACEDROID_KERNEL_DIR := vendor/surfacedroid/kernel
# First stage: SATA for the internal SSD (libata + AHCI are vendor modules on the GKI)
SURFACEDROID_RAMDISK_MODULES := libata.ko libahci.ko ahci.ko
include device/surfacedroid/common/BoardConfigCommon.mk
