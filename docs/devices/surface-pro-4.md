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
| Cameras (front, rear and infrared) | ❌ | Android finds no cameras - See [Cameras](#cameras) |
| Battery | ✅ | Working |
| Device name and maker | ✅ | Working |
| Automatic time zone | ✅ | Working |
| Suspend | ❌ | Suspend is turned off - See [Suspend](#suspend) |
| Dock (USB Ethernet, DisplayPort) | ❔ | Untested |
| Install to the internal drive | ✅ | Working |

## Known Issues

### Cameras

The cameras are connected to Intel's IPU3 image processor instead of USB. The kernel is missing the drivers
that power them and process their pictures (`PINCTRL_SUNRISEPOINT` and `VIDEO_IPU3_IMGU`), and Android needs
camera software for them (libcamera).

### Suspend

`init.surface.rc` holds a wake lock (`surfacelineage_no_suspend`) from boot on every model, because the
Surface Pro 3's Wi-Fi driver can't suspend. The screen still turns off and on, but the tablet uses more
battery while it is off.
