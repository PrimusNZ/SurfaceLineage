# Surface Pro 3

This is the state of the last build tested on this device: ✅ working, ❌ not working, ❔ not tested in
Android yet. A feature stays ❌ until its fix has been tested on the tablet.

## Hardware

| Hardware | Working | Notes |
|---|:---:|---|
| Graphics (Intel Haswell, 2160x1440) | ✅ | Working |
| Touchscreen (N-trig, 1b96:1b05) | ✅ | Working |
| Swipe to unlock after the screen sleeps | ❌ | Sometimes fails: Android rejects the swipe as an accidental touch - See [Swipe to unlock](#swipe-to-unlock) |
| Pen | ❔ | Untested |
| Type Cover (045e:07e8) | ✅ | Working |
| Type Cover in the boot menu | ✅ | Working |
| Power button | ✅ | Working |
| Windows button | ✅ | Working |
| Volume buttons | ✅ | Working |
| Auto-rotate | ✅ | Working |
| Auto-brightness | ✅ | Working |
| Speakers | ✅ | Working |
| Microphone | ✅ | Working |
| Headphone jack | ❔ | Untested |
| HDMI/DisplayPort audio | ❔ | Untested |
| Media playback | ✅ | Working |
| Screen recording | ❌ | Choppy video and garbled sound; postponed - See [Screen recording](#screen-recording) |
| Bluetooth pairing (Marvell 88W8897) | ✅ | Working |
| Bluetooth audio, keyboards and mice | ❔ | Untested |
| Bluetooth internet sharing | ✅ | Working |
| Wi-Fi (Marvell 88W8897) | ✅ | Working |
| Cameras (front and rear, USB) | ✅ | Working (rear camera opens by default) |
| Camera video recording | ✅ | Working, at 15 frames per second |
| Battery | ✅ | Working |
| Device name and maker | ✅ | Working |
| Automatic time zone | ✅ | Working |
| Suspend | ❌ | The Wi-Fi driver fails to suspend, so suspend is turned off - See [Suspend](#suspend) |
| Dock (USB Ethernet, DisplayPort) | ❔ | Untested |
| Touch in the boot menu | ✅ | Working |
| Install to the internal drive | ✅ | Working |

## Known Issues

### Swipe to unlock

Swiping up to unlock sometimes does nothing after the screen has been off. The touchscreen wakes
properly and the swipes reach the lock screen, but Android's accidental-touch filter rejects them. Why
the filter rejects them on this screen is not known. The Windows button does not dismiss the lock screen
either. Swiping again can get through, and so can opening Settings from the notification shade.

### Screen recording

The video is choppy because Android has no hardware video encoder to use on this device. Encoding the full
2160x1440 screen in software only manages about 7 frames per second. The garbled sound is probably mostly
the lost microphone sound that is now fixed, but this is not confirmed. A fix that records
at 1080x720 is in the code, but has not been tested on the tablet. Screen recording is postponed (see
[deferred tasks](../deferred-tasks.md)).

### Suspend

The Marvell Wi-Fi driver fails every time the tablet tries to suspend, which cancels the suspend. Why it
fails is not known. To avoid this, `init.surface.rc` holds a wake lock (`surfacelineage_no_suspend`) from
boot. The screen still turns off and on, but the tablet uses more battery while it is off.

The linux-surface suspend workarounds for this driver cover the Surface Pro 4 and later, not this device.
