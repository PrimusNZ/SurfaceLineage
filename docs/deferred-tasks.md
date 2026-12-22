# Deferred tasks

Work that is planned but postponed. Remove an item when it is done.

## Wi-Fi Direct (peer-to-peer Wi-Fi)
Wi-Fi Direct is off in Android (no Wi-Fi Direct feature or interface) and in wpa_supplicant
(`p2p_disabled=1` in its overlay config). The Marvell Wi-Fi driver cannot create a
separate Wi-Fi Direct interface, so wpa_supplicant would use the main Wi-Fi interface (mlan0) for it
and stop offering mlan0 as normal Wi-Fi. To bring it back, wpa_supplicant's Android interface code
needs to register mlan0 as both a normal Wi-Fi and a Wi-Fi Direct interface.

## Cameras reported as front and rear
The USB camera provider reports every camera as "external". Once the cameras work, make it report
the "Microsoft LifeCam Front" as the front camera and the "Rear" one as the back camera.

## Wi-Fi during suspend
The Marvell Wi-Fi driver fails to suspend, so a wake lock keeps the tablet awake (the screen still
turns off). Fix suspend and resume in the kernel driver, then remove the wake lock.

## SELinux enforcing
SELinux is permissive. Once the hardware works, fix the remaining denials and switch to enforcing.

## HDMI/DisplayPort audio and dock
Test sound over HDMI/DisplayPort, and the dock's Ethernet and display outputs.

## Installer
A graphical installer that wipes the chosen drive, uses all of it (userdata grows to fill the
drive; the live USB keeps a fixed size), and installs SurfaceLineage. Reduce the size of the super
and userdata partitions in the image as part of this.
