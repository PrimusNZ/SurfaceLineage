# Surface Pro 4 touch screen (Intel IPTS, one of the three panels it was made with). The kernel driver's own
# single-touch device and iptsd's multi-touch and pen devices share these ids. Android always treats
# them as the built-in touchscreen, never as a mouse, even when iptsd isn't running.
device.internal = 1
touch.deviceType = touchScreen
touch.orientationAware = 1
