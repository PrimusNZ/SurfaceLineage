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
| Suspend | ✅ | Working |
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

The tablet is offline while it sleeps, because the Wi-Fi driver disconnects first (`disconnect_on_suspend`
in `modules.options`). It fails after a longer sleep if it stays connected. Android reconnects each time the
tablet wakes, also with the screen off, so notifications can be a few minutes late.

A sleeping tablet lasts about a day on a full battery. The processor reaches its deepest sleep state, but the
rest of the chipset doesn't, for reasons not known yet.

The tablet stays awake when it runs from the USB stick.
