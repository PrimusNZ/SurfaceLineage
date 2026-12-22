# SurfaceLineage: first-boot install of the KernelSU manager app.
APK=/product/etc/surfacelineage/KernelSU.apk
[ -f $APK ] || exit 0
pm path me.weishu.kernelsu >/dev/null 2>&1 && exit 0
# pm cannot read /product directly from the installer's context: stream the APK
size=$(stat -c %s $APK)
cat $APK | pm install -r -S $size 2>&1 | log -t surfacelineage_ksu
