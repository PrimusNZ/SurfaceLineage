# SurfaceLineage for the Microsoft Surface Pro 3 (Haswell i3/i5/i7, 2160x1440 12" panel).
#   lunch lineage_sp3-cp2a-userdebug   (or: breakfast sp3)
SURFACE_KERNEL_DIR := vendor/surfacelineage/kernel
$(call inherit-product, device/microsoft/surface-common/surface_common.mk)
# No OTA updater: android/patches/vendor/lineage drops Updater when this is set
SURFACELINEAGE_NO_UPDATER := true
# LineageOS: tablet, Wi-Fi only (no telephony)
$(call inherit-product, vendor/lineage/config/common_full_tablet_wifionly.mk)

# GKI kernel (bzImage) from the staged Kleaf dist
PRODUCT_COPY_FILES += $(SURFACE_KERNEL_DIR)/kernel:kernel

# Marvell 88W8897: PCIe Wi-Fi + USB Bluetooth (firmware staged with the kernel)
PRODUCT_COPY_FILES += \
    $(SURFACE_KERNEL_DIR)/firmware/mrvl/pcie8897_uapsta.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/mrvl/pcie8897_uapsta.bin \
    $(SURFACE_KERNEL_DIR)/firmware/regulatory.db:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db \
    $(SURFACE_KERNEL_DIR)/firmware/regulatory.db.p7s:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db.p7s

# 2160x1440 on 12": 216 ppi. 240 dpi (xhdpi) gives a 1440x960 dp layout.
PRODUCT_VENDOR_PROPERTIES += ro.sf.lcd_density=240

PRODUCT_NAME := lineage_sp3
PRODUCT_DEVICE := sp3
PRODUCT_BRAND := SurfaceLineage
PRODUCT_MANUFACTURER := Microsoft
PRODUCT_MODEL := Surface Pro 3
PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=Haswell
