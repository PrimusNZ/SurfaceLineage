# Surface Pro 3

This is the state of the last build tested on this device: ✅ working, ❌ not working, ❔ not tested in
Android yet. A feature stays ❌ until its fix has been tested on the tablet.

## Hardware

| Hardware | Working | Notes |
|---|:---:|---|
| Graphics (Intel Haswell, 2160x1440) | ✅ | Hardware accelerated |
| Touchscreen (N-trig, 1b96:1b05) | ✅ | Multi-touch |
| Pen | ❔ | Detected by the kernel |
| Type Cover (045e:07e8) | ❔ | Keyboard and touchpad work in the kernel test; not fully tested in Android |
| Power button | ✅ | Short press for the screen, long press for the power menu |
| Windows button | ✅ | Acts as Home |
| Volume buttons | ✅ | |
| Auto-rotate | ✅ | |
| Auto-brightness | ✅ | |
| Speakers | ✅ | |
| Microphone | ❌ | |
| Headphone jack | ❔ | |
| HDMI/DisplayPort audio | ❔ | |
| Video playback | ❔ | The picture plays; sound is not confirmed |
| Screen recording | ❌ | The picture records, but playback has no system or microphone sound |
| Bluetooth pairing (Marvell 88W8897) | ✅ | |
| Bluetooth audio, keyboards and mice | ❔ | Turned on |
| Bluetooth internet sharing | ❌ | |
| Wi-Fi (Marvell 88W8897) | ❌ | Scanning works in the kernel test |
| Cameras (front and rear, USB) | ❌ | Detected by the kernel |
| Battery | ✅ | |
| Suspend | ❌ | Turned off, see [Suspend](#suspend) |
| Dock (USB Ethernet, DisplayPort) | ❔ | |

## Touchscreen

The kernel reports the screen as a direct-touch device. The device tree also installs
`Vendor_1b96_Product_1b05.idc`, which sets the type to touchscreen whatever the driver reports.

## Sound

The sound chip starts with its speakers and microphone muted. The module loader (`dlkm_loader`) turns them
on at boot, once the sound drivers are loaded. The microphone only records in stereo at 44.1 or 48 kHz, so
the audio service only offers those formats and Android converts for apps that need something else.

## Wi-Fi

The Marvell driver (`mwifiex_pcie`) names its interface `mlan0`. It has no vendor Wi-Fi service, so Android
uses `wpa_supplicant` and `wificond` directly. Wi-Fi Direct is off because the driver cannot create a
separate interface for it.

## Suspend

The Marvell Wi-Fi driver fails every time the tablet tries to suspend, which cancels the suspend. To avoid
this, `init.surface.rc` holds a wake lock (`surfacelineage_no_suspend`) from boot. The screen still turns
off and on, but the tablet uses more battery while it is off.

The linux-surface suspend workarounds for this driver cover the Surface Pro 4 and later, not this device.

## Other details

- The Type Cover does not work in the boot menu; use touch, or `scripts/usb-set-entry.sh` to choose the
  default entry.
- `surface_gpe` does not load, which is expected: it only supports the Surface Pro 4 and later. The lid
  works through ACPI.
