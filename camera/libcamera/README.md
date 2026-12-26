# camera/libcamera

[libcamera](https://libcamera.org) runs the front and rear cameras of the Surface Pro 4 and other models with
an Intel IPU3 image processor. `scripts/libcamera-stage.sh` downloads it into the LineageOS tree with these
patches, and the Android build compiles it (settings in `BoardConfigCommon.mk`). USB cameras, such as the
Surface Pro 3's, use Android's own USB camera service instead.

Patches 0001 to 0010 are from [LineageOS for PCs](https://github.com/mateusseiboth/android_device_pc_x86_64)
(`camera/libcamera/patches`, commit `c2e9307`), unchanged but renumbered. They make libcamera's Android camera
module work with current Android, make the extra picture sizes that apps ask for, and fix focus and black
level on the IPU3.

Patch 0011 is our own. It offers 3200x2400 pictures on 8 MP cameras, such as the Surface Pro 4's rear one, whose
largest picture (3200x2432) isn't 4:3, so camera apps would take 2 MP photos instead.

The camera service logs to logcat. To test the cameras without Android's camera service, from a root shell:

```sh
stop vendor.camera.provider
libcamera-cam --list
libcamera-cam --camera 1 --capture=10
start vendor.camera.provider
```
