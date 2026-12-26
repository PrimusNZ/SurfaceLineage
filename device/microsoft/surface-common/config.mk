# SurfaceLineage settings to change before a build.

# Default update address: the web address of the folder that scripts/lineage-ota.sh fills, for example
#   SURFACELINEAGE_UPDATE_ADDRESS := https://example.com/updates
# The Updater app uses it until an address is set on the tablet. After that the tablet always keeps its
# own address, even if it is cleared or an update brings a different default.
# At most 91 characters. With no address set, the build leaves the Updater app out entirely.
SURFACELINEAGE_UPDATE_ADDRESS :=

# Your own settings, kept out of the repository: put them in config.local.mk next to this file (it is
# listed in .gitignore), e.g. SURFACELINEAGE_UPDATE_ADDRESS := http://192.168.1.10:8080
-include device/microsoft/surface-common/config.local.mk
