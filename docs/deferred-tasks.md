# Deferred tasks

Work that is planned but postponed. Remove an item when it is done.

## Wi-Fi Direct (peer-to-peer Wi-Fi)
Wi-Fi Direct is off in Android (no Wi-Fi Direct feature or interface) and in wpa_supplicant
(`p2p_disabled=1` in its overlay config). The Marvell Wi-Fi driver cannot create a
separate Wi-Fi Direct interface, so wpa_supplicant would use the main Wi-Fi interface (mlan0) for it
and stop offering mlan0 as normal Wi-Fi. To bring it back, wpa_supplicant's Android interface code
needs to register mlan0 as both a normal Wi-Fi and a Wi-Fi Direct interface.

## Wi-Fi during suspend
The Marvell Wi-Fi driver fails to suspend, so a wake lock keeps the tablet awake (the screen still
turns off). Fix suspend and resume in the kernel driver, then remove the wake lock.

## Unlocking after the screen sleeps
Swiping up to unlock sometimes fails after the screen has been off, because Android's accidental-touch
filter rejects the swipes. Adjust the filter for this screen size, or let the Windows button dismiss a
lock screen that has no PIN or password.

## SELinux enforcing
SELinux is permissive. Once the hardware works, fix the remaining denials and switch to enforcing.
The installer's root script (installer/installer.sh, started by init) then needs its own SELinux
domain and file labels, which means moving it to the system_ext partition with its own policy.

## HDMI/DisplayPort audio and dock
Test sound over HDMI/DisplayPort, and the dock's Ethernet and display outputs.

## Smaller stick image
Reduce the size of the super and userdata partitions in the stick image (the installer gives an
installed system's userdata the whole drive).

## Surface Pro 4 support
Multi-touch needs `iptsd`, the linux-surface touch service. Add it with Android build files and a
service that starts it only on models that need it. The kernel touch drivers, Skylake graphics drivers
and display firmware are already included, but have not been tested on a Surface Pro 4.

## Screen recording
Screen recordings have choppy video and garbled sound. Recording at 1080x720 and a fix for the lost
microphone sound are in the code but untested. Test them, and fix what remains.

## Over-the-air updates
Updates currently come from writing a newer stick and installing again. Add A/B over-the-air
updates, built on Prometheus and served from it, so an installed tablet can update itself.

## Device Wi-Fi MAC address
Settings shows "Device Wi-Fi MAC address: Unavailable", because Android only gets the factory
address from a vendor Wi-Fi service, which the Surface's Marvell chip doesn't have. Patch the Wi-Fi
service to fall back to the interface's permanent address when there is no vendor service.

## Virtual machine boot test
`scripts/lineage-test-qemu.sh` can't show a full Android start: the virtual machine has no
graphics memory service the build can use, so the display service and Android keep restarting.
Give it a working graphics setup, and keep kernel messages off its console, so the test can
report `sys.boot_completed` before an image is written to a stick.
