#!/system/bin/sh
# DEVELOPMENT DEFAULTS - remove before release (see surfacelineage-dev.rc).
# The setup wizard and Wi-Fi setup can turn adb off again, so wait until setup is finished
# (up to 30 minutes), then switch Developer options and adb debugging on.
for i in $(seq 1 360); do
  [ "$(settings get secure user_setup_complete)" = 1 ] && break
  sleep 5
done
sleep 10
settings put global development_settings_enabled 1
settings put global adb_enabled 1
log -t surfacelineage_dev "Developer options and adb debugging turned on"
