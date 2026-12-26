// SPDX-License-Identifier: GPL-2.0-or-later
// iptsd's install paths on Android (on Linux its meson build generates this file).
// There is no guard: iptsd includes it once and undefines everything again.

// Settings for each touch panel, from iptsd
#define IPTSD_PRESET_DIR "/vendor/etc/iptsd/presets"
// Not shipped; iptsd skips it
#define IPTSD_CONFIG_FILE "/vendor/etc/iptsd/iptsd.conf"
// .conf files put here change the settings without a new build
#define IPTSD_CONFIG_DIR "/data/vendor/iptsd"
#define IPTSD_FORCE_ACCESS_CHECKS 0
