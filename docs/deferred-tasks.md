# Deferred tasks

Work that is planned but postponed. Remove an item when it is done.

## Wi-Fi Direct (peer-to-peer Wi-Fi)
Wi-Fi Direct is off in Android (no Wi-Fi Direct feature or interface) and in wpa_supplicant
(`p2p_disabled=1` in its overlay config). The Marvell Wi-Fi driver cannot create a
separate Wi-Fi Direct interface, so wpa_supplicant would use the main Wi-Fi interface (mlan0) for it
and stop offering mlan0 as normal Wi-Fi. To bring it back, wpa_supplicant's Android interface code
needs to register mlan0 as both a normal Wi-Fi and a Wi-Fi Direct interface.

## Suspend
- On the Surface Pro 3 the Marvell Wi-Fi driver fails to suspend, so a wake lock keeps the tablet awake (the
  screen still turns off). Fix it in the kernel driver, then add the model to `init.surface.rc`.
- On the Surface Pro 4 Wi-Fi disconnects during sleep. Fix the driver so it can stay connected.
- When the tablet falls asleep during a Wi-Fi search with the screen off, Android doesn't search again until
  the screen comes on. `WifiNative.PnoScanEventCallback.onScanFailed()` only logs the failure; pass it on so
  the search is retried.
- On the Surface Pro 4 the chipset doesn't reach its deepest sleep state (`slp_s0_residency_usec` in the
  `pmc_core` debug folder stays at 0). Find out what keeps it awake.

## SELinux rules
SELinux is enforcing. The rules cover normal use, start-up, installing and updates on the Surface Pro 3
and Surface Pro 4. The Type Cover, the pen and the dock still have to be tested with it.

## HDMI/DisplayPort audio and dock
Test sound over HDMI/DisplayPort, and the dock's Ethernet and display outputs.

## Screen recording
Screen recordings have choppy video and garbled sound. Recording at 1080x720 and a fix for the lost
microphone sound are in the code but untested. Test them, and fix what remains.

## Virtual machine boot test
`scripts/lineage-test-qemu.sh` can't show a full Android start: the virtual machine has no
graphics memory service the build can use, so the display service and Android keep restarting.
Give it a working graphics setup, and keep kernel messages off its console, so the test can
report `sys.boot_completed` before an image is written to a stick.
