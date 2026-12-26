#!/system/bin/sh
# SurfaceLineage first-start defaults that Android has no build-time setting for. Each part is
# applied once per installation (the markers are settings, so a kept session doesn't get them again).

# Gboard, in builds that include it, becomes the default keyboard. It has its own marker, so this also
# happens once on a tablet that gets Gboard in an update; a keyboard chosen after that is kept.
if [ -d /product/app/SurfaceLineageGboard ] && [ "$(settings get global surfacelineage_gboard_default)" != 1 ]; then
    ime=$(ime list -a -s | grep -m 1 '^com\.google\.android\.inputmethod\.latin/')
    if [ -n "$ime" ] && ime enable "$ime" > /dev/null && ime set "$ime" > /dev/null; then
        settings put global surfacelineage_gboard_default 1
    fi
fi

[ "$(settings get global surfacelineage_defaults)" = 1 ] && exit 0
# Battery saver turns on automatically at 20% (automatic_power_save_mode 0 = based on percentage)
settings put global automatic_power_save_mode 0
settings put global low_power_mode_trigger_level 20
# Ring and notification volume at 80% (6 of 7 steps); media, call, alarm and system volumes are
# set by ro.config.*_vol_default in surface_common.mk
cmd media_session volume --stream 2 --set 6 > /dev/null 2>&1
cmd media_session volume --stream 5 --set 6 > /dev/null 2>&1
settings put global surfacelineage_defaults 1
