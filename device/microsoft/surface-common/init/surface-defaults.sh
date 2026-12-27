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

# Aurora Store gets the permissions it asks for on its first start: installing apps, background
# downloads, notifications and opening Play Store links. This also happens once on a tablet that gets it in
# an update; a permission turned off after that stays off.
if [ -d /product/app/SurfaceLineageAuroraStore ] && [ "$(settings get global surfacelineage_aurora_permissions)" != 1 ]; then
    aurora=com.aurora.store
    if cmd appops set $aurora REQUEST_INSTALL_PACKAGES allow \
        && cmd deviceidle whitelist +$aurora \
        && cmd package grant $aurora android.permission.POST_NOTIFICATIONS \
        && cmd package set-app-links-user-selection --user 0 --package $aurora true play.google.com market.android.com; then
        settings put global surfacelineage_aurora_permissions 1
    fi > /dev/null
fi

[ "$(settings get global surfacelineage_defaults)" = 1 ] && exit 0
# Battery saver turns on automatically at 20% (automatic_power_save_mode 0 = based on percentage)
settings put global automatic_power_save_mode 0
settings put global low_power_mode_trigger_level 20
# Ring and notification volume at 80% (6 of 7 steps); media, call, alarm and system volumes are
# set by ro.config.*_vol_default in surface_common.mk
cmd media_session volume --stream 2 --set 6 > /dev/null 2>&1
cmd media_session volume --stream 5 --set 6 > /dev/null 2>&1
# Dynamic clock off. The default is also in the framework overlay, but the wallpaper app's clock settings
# show it as on unless the setting itself has a value.
settings put secure lockscreen_use_double_line_clock 0
settings put global surfacelineage_defaults 1
