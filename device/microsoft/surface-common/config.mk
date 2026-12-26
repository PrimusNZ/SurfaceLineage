# SurfaceLineage settings to change before a build.

# Default update address: the web address of the folder that scripts/lineage-ota.sh fills, for example
#   SURFACELINEAGE_UPDATE_ADDRESS := https://example.com/updates
# The Updater app uses it until an address is set on the tablet. After that the tablet always keeps its
# own address, even if it is cleared or an update brings a different default.
# At most 91 characters. Leave blank for no default.
SURFACELINEAGE_UPDATE_ADDRESS :=
