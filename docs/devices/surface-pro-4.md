# Surface Pro 4

This is the state of the last build tested on this device: ✅ working, ❌ not working, ❔ not tested in
Android yet. A feature stays ❌ until its fix has been tested on the tablet.

## Hardware

| Hardware | Working | Notes |
|---|:---:|---|
| Graphics (Intel Skylake, 2736x1824) | ✅ | Working |
| Vulkan apps | ✅ | Working |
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
| Bluetooth audio | ✅ | Working |
| Bluetooth keyboards and mice | ❔ | Untested |
| Bluetooth internet sharing | ❔ | Untested |
| Wi-Fi | ✅ | Working |
| Wi-Fi MAC address in Settings | ✅ | Working |
| Cameras (front and rear) | ✅ | Working |
| Camera video recording | ✅ | Working |
| Infrared camera | ❌ | Not supported - See [Infrared camera](#infrared-camera) |
| Battery | ✅ | Working |
| Battery capacity in Settings | ✅ | Working |
| Device name and maker | ✅ | Working |
| Automatic time zone | ✅ | Working |
| Suspend | ❌ | Suspend is turned off - See [Suspend](#suspend) |
| Dock (USB Ethernet, DisplayPort) | ❔ | Untested |
| Secure Boot | ✅ | Working |
| Install to the internal drive | ✅ | Working |
| Updates over the network | ✅ | Working |

## Known Issues

### Touchscreen

The touch sensor sometimes resets itself, usually while the tablet is idle. The driver starts it again, so
touch pauses for about a second.

### Infrared camera

libcamera, which runs the front and rear cameras, doesn't support the infrared camera next to the front one.

### Suspend

`init.surface.rc` holds a wake lock (`surfacelineage_no_suspend`) from boot on every model, because the
Surface Pro 3's Wi-Fi driver can't suspend. The screen still turns off and on, but the tablet uses more
battery while it is off.
