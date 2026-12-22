# SurfaceLineage board configuration for Microsoft Surface devices.
SURFACE_KERNEL_DIR := vendor/surfacelineage/kernel
# First stage: SATA for the internal SSD (libata + AHCI are vendor modules on the GKI)
SURFACE_RAMDISK_MODULES := libata.ko libahci.ko ahci.ko
include device/microsoft/surface-common/BoardConfigCommon.mk
# Prebuilt GKI kernel and modules (scripts/lineage-stage-kernel.sh), not LineageOS's in-tree kernel build
TARGET_NO_KERNEL_OVERRIDE := true
