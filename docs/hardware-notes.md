# Hardware notes and requirements

## Touchscreen must be a touchscreen in Android (not a mouse)

Requirement: on every Surface model, the built-in digitiser must be classified by Android's
InputReader as a **touchscreen** (direct touch, rotates with the display), never as a pointer/mouse
or touchpad. Other x86 Android builds (e.g. BlissOS) classify the Surface Pro 3 N-trig screen as a
mouse and need a manual fix.

Android classifies a multi-touch device as a touchscreen only when the kernel reports
`INPUT_PROP_DIRECT`, unless an input device configuration (`.idc`) file overrides it.

Plan:
1. **Android (always):** the SurfaceDroid device tree ships `.idc` files for each Surface digitiser,
   installed to `/vendor/usr/idc/Vendor_<vid>_Product_<pid>.idc`:
   ```
   touch.deviceType = touchScreen
   touch.orientationAware = 1
   device.internal = 1
   ```
   - Surface Pro 3: N-trig, vendor `1b96` (HID over I2C, ACPI `NTRG0001`); exact product id from the
     SP3 test report (`input device properties` section).
   - Surface Pro 4 and later: IPTS/ITHC digitisers, added with those models.
2. **Kernel (if needed):** if the digitiser's input device lacks `INPUT_PROP_DIRECT`, add a quirk in
   `kernel/patches/surfacedroid/` so the kernel reports it correctly at the source.

The USB kernel test (`scripts/kernel-test-usb.sh`) records each input device's driver, ids,
`properties` bitmask and event capabilities to decide which of these is needed.

## Surface Pro 3 status (USB kernel test, 2026-12-19, report 1)

| Hardware | Status |
|---|---|
| Graphics (i915, eDP 2160x1440@59.95) | Works, test pattern shown |
| Wi-Fi (Marvell 88W8897, mwifiex_pcie) | Works, firmware loads, scan OK |
| Bluetooth (btusb/btmrvl) | Controller up and powered; discovery not yet tested |
| Audio (HDA, ALC288 + HDMI/DP) | Codecs detected; speaker tone not yet tested |
| Battery / AC, lid, buttons | Work |
| Cameras (front/rear, uvcvideo) | Enumerated |
| Touchscreen, sensors | Missing: needed DesignWare I2C + i2c-hid ACPI + Lynxpoint GPIO (added) |
| Type Cover | Not attached in report 1 |
| Pen | No pen available for testing |

`surface_gpe` does not load on the SP3: it only supports the Pro 4 and later (the SP3 lid works via ACPI).
