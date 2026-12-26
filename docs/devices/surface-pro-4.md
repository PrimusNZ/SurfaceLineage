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
| Cameras (front and rear) | ✅ | Working |
| Camera video recording | ❔ | Untested |
| Infrared camera | ❌ | Not supported - See [Infrared camera](#infrared-camera) |
| Battery | ✅ | Working |
| Battery capacity in Settings | ✅ | Working |
| Device name and maker | ✅ | Working |
| Automatic time zone | ✅ | Working |
| Suspend | ❌ | Suspend is turned off - See [Suspend](#suspend) |
| Dock (USB Ethernet, DisplayPort) | ❔ | Untested |
| Install to the internal drive | ✅ | Working |

## Known Issues

### Infrared camera

libcamera, which runs the front and rear cameras, doesn't support the infrared camera next to the front one.

### Wi-Fi MAC address

Settings shows no device MAC address, because Android asks a vendor Wi-Fi service for it that these Wi-Fi cards
don't have. A fix is in the code, but has not been tested on the tablet.

### Suspend

`init.surface.rc` holds a wake lock (`surfacelineage_no_suspend`) from boot on every model, because the
Surface Pro 3's Wi-Fi driver can't suspend. The screen still turns off and on, but the tablet uses more
battery while it is off.
