#!/usr/bin/env bash
# Stage Gboard (Google's keyboard) into <tree>/vendor/surfacelineage/gboard. Optional: builds without
# it use the standard keyboard. Gboard is Google's own app, so it isn't in this repository and can't be
# downloaded by a script: download the version below in a browser (APKMirror: "release", x86_64, nodpi,
# APK) and pass the file.
# Usage: scripts/gboard-stage.sh <gboard.apk> [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
gboard_version=18.8.4.1022711984
gboard_sha256=f47e6b6a1ef29732e1bded08c1495675eedae1674c15cf9b4b0d98dc7f50da0a

APK="${1:-}"
TREE="${2:-${LINEAGE_DIR:-$REPO_ROOT/../lineage}}"
[ -f "$APK" ] || { echo "usage: scripts/gboard-stage.sh <gboard.apk> [tree-dir]"; exit 1; }
echo "$gboard_sha256  $APK" | sha256sum -c --status || { echo "$APK is not Gboard $gboard_version (release, x86_64, nodpi APK)"; exit 1; }

D="$TREE/vendor/surfacelineage/gboard"
mkdir -p "$D"
cp "$APK" "$D/Gboard.apk"
# Included as it is, so Google's signature stays valid
cat > "$D/Android.bp" <<'BP'
// Staged by SurfaceLineage scripts/gboard-stage.sh (Google's Gboard, unmodified).
soong_namespace {}

android_app_import {
    name: "SurfaceLineageGboard",
    apk: "Gboard.apk",
    presigned: true,
    preprocessed: true,
    product_specific: true,
    enforce_uses_libs: false,
    dex_preopt: {
        enabled: false,
    },
}
BP
echo "staged Gboard $gboard_version into $D"
