# SurfaceLineage for the Microsoft Surface.
#   lunch lineage_surface-cp2a-userdebug   (or: breakfast surface)
SURFACE_KERNEL_DIR := vendor/surfacelineage/kernel
$(call inherit-product, device/microsoft/surface-common/surface_common.mk)
# LineageOS: tablet, Wi-Fi only (no telephony)
$(call inherit-product, vendor/lineage/config/common_full_tablet_wifionly.mk)

# GKI kernel (bzImage) from the staged Kleaf dist
PRODUCT_COPY_FILES += $(SURFACE_KERNEL_DIR)/kernel:kernel

# Marvell 88W8897: PCIe Wi-Fi + USB Bluetooth (firmware staged with the kernel)
PRODUCT_COPY_FILES += \
    $(SURFACE_KERNEL_DIR)/firmware/mrvl/pcie8897_uapsta.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/mrvl/pcie8897_uapsta.bin \
    $(SURFACE_KERNEL_DIR)/firmware/regulatory.db:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db \
    $(SURFACE_KERNEL_DIR)/firmware/regulatory.db.p7s:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db.p7s

# Skylake GPU: display power-saving (DMC) firmware, loaded by i915
PRODUCT_COPY_FILES += \
    $(SURFACE_KERNEL_DIR)/firmware/i915/skl_dmc_ver1_27.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/i915/skl_dmc_ver1_27.bin

# Image processor firmware for the built-in cameras (Intel IPU3: Surface Pro 4 and similar)
IPU3_FIRMWARE := intel/ipu/irci_irci_ecr-master_20161208_0213_20170112_1500.bin
PRODUCT_COPY_FILES += \
    $(SURFACE_KERNEL_DIR)/firmware/$(IPU3_FIRMWARE):$(TARGET_COPY_OUT_VENDOR)/firmware/$(IPU3_FIRMWARE)

# 2160x1440 on 12": 216 ppi. 240 dpi (xhdpi) gives a 1440x960 dp layout.
PRODUCT_VENDOR_PROPERTIES += ro.sf.lcd_density=240

PRODUCT_NAME := lineage_surface
PRODUCT_DEVICE := surface
PRODUCT_BRAND := SurfaceLineage
PRODUCT_MANUFACTURER := Microsoft
PRODUCT_MODEL := Surface
PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=Haswell
