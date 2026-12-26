# camera/libcamera

[libcamera](https://libcamera.org) runs the front and rear cameras of the Surface Pro 4 and other models with
an Intel IPU3 image processor. `scripts/libcamera-stage.sh` downloads it into the LineageOS tree with these
patches, and the Android build compiles it (settings in `BoardConfigCommon.mk`). USB cameras, such as the
Surface Pro 3's, use Android's own USB camera service instead.

The patches are from [LineageOS for PCs](https://github.com/mateusseiboth/android_device_pc_x86_64)
(`camera/libcamera/patches`, commit `c2e9307`), unchanged but renumbered. They make libcamera's Android camera
module work with current Android, make the extra picture sizes that apps ask for, and fix focus and black
level on the IPU3.

The camera service logs to logcat. To test the cameras without Android's camera service, from a root shell:

```sh
stop vendor.camera.provider
libcamera-cam --list
libcamera-cam --camera 1 --capture=10
start vendor.camera.provider
```
