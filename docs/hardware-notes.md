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

## Surface Pro 3 status (USB kernel test, 2026-12-19, report 2)

| Hardware | Status |
|---|---|
| Graphics (i915, eDP 2160x1440@59.95) | Works: modeset and test pattern confirmed on screen |
| Touchscreen (N-trig `NTRG0001`, 1b96:1b05, HID over I2C) | Works: `hid-multitouch`, `INPUT_PROP_DIRECT` set, multi-touch (3 slots seen), ABS_MT 0-9600 |
| Pen (same digitiser, "Stylus" input device) | Detected with `INPUT_PROP_DIRECT`; not tested (no pen) |
| Sensors (`MSHW0030` HID sensor hub over I2C) | Accelerometer, ambient light, magnetometer give readings; gyro and rotation read 0 at rest via sysfs (check through IIO buffers in the Android sensor HAL) |
| Wi-Fi (Marvell 88W8897, mwifiex_pcie) | Works: firmware, regulatory.db, scan |
| Bluetooth (btusb/btmrvl) | Works: powered, LE + BR/EDR discovery found devices |
| Audio (HDA, ALC288 + HDMI/DP) | Codecs detected; speaker test tone played without errors |
| Type Cover (045e:07e8, USB) | Works: keyboard, touchpad (`INPUT_PROP_POINTER`/`BUTTONPAD`), extra keys, `hid-multitouch` |
| Battery / AC, lid, buttons | Work |
| Cameras (front/rear, uvcvideo) | Enumerated |
| Dock (USB Ethernet, DisplayPort) | Not tested yet |

The kernel already reports the touchscreen as a direct-touch device (`properties=2`), so Android will
classify it as a touchscreen. The `.idc` file stays in the plan as a safeguard.

`surface_gpe` does not load on the SP3: it only supports the Pro 4 and later (the SP3 lid works via ACPI).

## Open: Wi-Fi blocks suspend on the Surface Pro 3 (kernel task)

On the SP3 the Marvell 88W8897 driver (`mwifiex_pcie`) fails every suspend attempt:
`mwifiex_pcie: cmd: failed to suspend`, `hs_activate_wait_q terminated`,
`pci_pm_suspend returns -14`, so s2idle is aborted (7 of 9 attempts in the first SP3 Android boot).
linux-surface carries mwifiex suspend quirks (`QUIRK_FW_RST_D3COLD`, `QUIRK_DO_FLR_ON_BRIDGE`) for the
Surface Pro 4 and later, but none for the Pro 3 ("no quirks enabled" in dmesg).

Workaround (2026-12-20): `init.surfacedroid.rc`
takes a kernel wake lock (`surfacedroid_no_suspend`) at boot, so the tablet never suspends; the display
still turns off and on. Costs battery with the screen off.

Proper fix, to do: make mwifiex suspend correctly on the SP3 (a driver quirk, or unloading/reloading the
module around suspend), then drop the wake lock.
