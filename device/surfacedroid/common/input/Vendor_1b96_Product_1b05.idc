# Surface Pro 3 built-in N-trig digitiser (NTRG0001, HID over I2C, hid-multitouch).
# The kernel already reports INPUT_PROP_DIRECT; this file makes Android treat it as the
# built-in touchscreen whatever the driver reports, so it is never classified as a mouse.
device.internal = 1
touch.deviceType = touchScreen
touch.orientationAware = 1
