# Surface Pro 3

This is the state of the last build tested on this device: ✅ working, ❌ not working, ❔ not tested in
Android yet. A feature stays ❌ until its fix has been tested on the tablet.

## Hardware

| Hardware | Working | Notes |
|---|:---:|---|
| Graphics (Intel Haswell, 2160x1440) | ✅ | Working |
| Vulkan apps | ✅ | Working |
| Touchscreen (N-trig, 1b96:1b05) | ✅ | Working |
| Pen | ❔ | Untested |
| Type Cover (045e:07e8) | ✅ | Working |
| Power button | ✅ | Working |
| Windows button | ✅ | Working |
| Volume buttons | ✅ | Working |
| Auto-rotate | ✅ | Working |
| Auto-brightness | ✅ | Working |
| Speakers | ✅ | Working |
| Microphone | ✅ | Working |
| Headphone jack | ✅ | Working |
| HDMI/DisplayPort audio | ❔ | Untested |
| Media playback | ✅ | Working |
| Screen recording | ❌ | Choppy video and garbled sound; postponed - See [Screen recording](#screen-recording) |
| Bluetooth pairing (Marvell 88W8897) | ✅ | Working |
| Bluetooth audio | ✅ | Working |
| Bluetooth keyboards and mice | ❔ | Untested |
| Bluetooth internet sharing | ✅ | Working |
| Wi-Fi (Marvell 88W8897) | ✅ | Working |
| Cameras (front and rear, USB) | ✅ | Working (rear camera opens by default) |
| Camera video recording | ✅ | Working, at 15 frames per second |
| Battery | ✅ | Working |
| Device name and maker | ✅ | Working |
| Automatic time zone | ✅ | Working |
| Suspend | ✅ | Working |
| Dock (USB Ethernet, DisplayPort) | ❔ | Untested |
| Secure Boot | ✅ | Working |
| Install to the internal drive | ✅ | Working |
| Updates over the network | ✅ | Working |

## Known Issues

### Screen recording

The video is choppy because Android has no hardware video encoder to use on this device. Encoding the full
2160x1440 screen in software only manages about 7 frames per second. The garbled sound is probably mostly
the lost microphone sound that is now fixed, but this is not confirmed. A fix that records
at 1080x720 is in the code, but has not been tested on the tablet. Screen recording is postponed (see
[deferred tasks](../deferred-tasks.md)).

### Suspend

The tablet is offline while it sleeps, because the Wi-Fi driver disconnects first (`disconnect_on_suspend`
in `modules.options`). Android reconnects when the tablet wakes, so notifications can be late.

The Wi-Fi card's own deep sleep is turned off (`disable_auto_ds` in `modules.options`), because the card can
stop the tablet from suspending when it is on.

A sleeping tablet uses about 3% of a full battery per hour.

The tablet stays awake when it runs from the USB stick.
