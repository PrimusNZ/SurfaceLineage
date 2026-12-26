# Surface Pro 4

This is the state of the last build tested on this device: ✅ working, ❌ not working, ❔ not tested in
Android yet. A feature stays ❌ until its fix has been tested on the tablet.

## Hardware

| Hardware | Working | Notes |
|---|:---:|---|
| Graphics (Intel Skylake, 2736x1824) | ✅ | Working |
| Touchscreen (Intel IPTS, 1b96:006a) | ✅ | Working |
| Pen | ❔ | Untested |
| Type Cover | ❔ | Untested |
| Power button | ✅ | Working |
| Volume buttons | ✅ | Working |
| Auto-rotate | ✅ | Working |
| Auto-brightness | ✅ | Working |
| Speakers | ✅ | Working |
| Microphone | ✅ | Working |
| Headphone jack | ✅ | Working |
| HDMI/DisplayPort audio | ❔ | Untested |
| Media playback | ✅ | Working |
| Screen recording | ❔ | Untested |
| Bluetooth pairing | ✅ | Working |
| Bluetooth audio, keyboards and mice | ❔ | Untested |
| Bluetooth internet sharing | ❔ | Untested |
| Wi-Fi | ✅ | Working |
| Wi-Fi MAC address in Settings | ❌ | Not shown - See [Wi-Fi MAC address](#wi-fi-mac-address) |
| Cameras (front, rear and infrared) | ❌ | Android finds no cameras - See [Cameras](#cameras) |
| Battery | ✅ | Working |
| Battery capacity in Settings | ❌ | Not shown - See [Battery information](#battery-information) |
| Device name and maker | ✅ | Working |
| Automatic time zone | ✅ | Working |
| Suspend | ❌ | Suspend is turned off - See [Suspend](#suspend) |
| Dock (USB Ethernet, DisplayPort) | ❔ | Untested |
| Install to the internal drive | ✅ | Working |

## Known Issues

### Cameras

The cameras are connected to Intel's IPU3 image processor instead of USB, so they need their own kernel
drivers, firmware and camera software (libcamera). These are in the code, but have not been tested on the
tablet. The infrared camera isn't supported by libcamera.

### Battery information

The battery reports its capacity in watt-hours, while Android only reads milliamp-hours, so Settings shows no
design or maximum capacity. A fix that converts the values is in the code, but has not been tested on the
tablet. The battery doesn't report its temperature.

### Wi-Fi MAC address

Settings shows no device MAC address, because Android asks a vendor Wi-Fi service for it that these Wi-Fi cards
don't have. A fix is in the code, but has not been tested on the tablet.

### Suspend

`init.surface.rc` holds a wake lock (`surfacelineage_no_suspend`) from boot on every model, because the
Surface Pro 3's Wi-Fi driver can't suspend. The screen still turns off and on, but the tablet uses more
battery while it is off.
