# SurfaceDroid for the Microsoft Surface Pro 3 (Haswell i3/i5/i7, 2160x1440 12" panel).
#   lunch surfacedroid_sp3-cp4a-userdebug
SURFACEDROID_KERNEL_DIR := vendor/surfacedroid/kernel
$(call inherit-product, device/surfacedroid/common/surfacedroid_common.mk)

# GKI kernel (bzImage) from the staged Kleaf dist
PRODUCT_COPY_FILES += $(SURFACEDROID_KERNEL_DIR)/kernel:kernel

# Marvell 88W8897: PCIe Wi-Fi + USB Bluetooth (firmware staged with the kernel)
PRODUCT_COPY_FILES += \
    $(SURFACEDROID_KERNEL_DIR)/firmware/mrvl/pcie8897_uapsta.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/mrvl/pcie8897_uapsta.bin \
    $(SURFACEDROID_KERNEL_DIR)/firmware/regulatory.db:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db \
    $(SURFACEDROID_KERNEL_DIR)/firmware/regulatory.db.p7s:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db.p7s

# 2160x1440 on 12": 216 ppi. 240 dpi (xhdpi) gives a 1440x960 dp layout.
PRODUCT_VENDOR_PROPERTIES += ro.sf.lcd_density=240

PRODUCT_NAME := surfacedroid_sp3
PRODUCT_DEVICE := sp3
PRODUCT_BRAND := SurfaceDroid
PRODUCT_MANUFACTURER := Microsoft
PRODUCT_MODEL := Surface Pro 3
PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=Haswell
