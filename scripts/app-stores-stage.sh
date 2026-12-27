#!/usr/bin/env bash
# Stage the F-Droid and Aurora Store apps into <tree>/vendor/surfacelineage/app-stores, downloaded from
# f-droid.org (which can be slow) and checked against the hashes below. They are included unmodified, so
# their signatures stay valid and both can update themselves.
# To move to a new version: check the new APK's PGP signature (<url>.asc) against F-Droid's key,
# 37D2 C987 89D8 3119 4839 4E3E 41E7 044E 1DBA 2E89, then change the version code and hash here. Its
# x86_64 libraries must be stored uncompressed in the APK (unzip -lv), or Android can't load them.
# Usage: scripts/app-stores-stage.sh [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$REPO_ROOT/../lineage}}"
D="$TREE/vendor/surfacelineage/app-stores"
mkdir -p "$D"

# stage <file name> <package> <version code> <sha256>
stage() {
  local file="$D/$1.apk" apk="$2_$3.apk" sha256="$4"
  if ! echo "$sha256  $file" | sha256sum -c --status 2>/dev/null; then
    # F-Droid moves older versions from repo to archive
    curl -fsSL --retry 5 -o "$file.tmp" "https://f-droid.org/repo/$apk" \
      || curl -fsSL --retry 5 -o "$file.tmp" "https://f-droid.org/archive/$apk"
    echo "$sha256  $file.tmp" | sha256sum -c --status || { echo "$apk checksum mismatch"; exit 1; }
    mv "$file.tmp" "$file"
  fi
  echo "staged $apk into $D"
}
# F-Droid 2.0.3
stage FDroid org.fdroid.fdroid 2000053 dac55a0d17b1edf7e7286b48cfbd70c7c52fbb32a00af062c68830a437c47959
# Aurora Store 4.8.6
stage AuroraStore com.aurora.store 78 83ead2873f1615e4ac87eafcba80dfb3f8c3969849f05faf1bcebeb9c1be2267

cat > "$D/Android.bp" <<'BP'
// Staged by SurfaceLineage scripts/app-stores-stage.sh (F-Droid and Aurora Store, unmodified).
soong_namespace {}

android_app_import {
    name: "SurfaceLineageFDroid",
    apk: "FDroid.apk",
    presigned: true,
    preprocessed: true,
    product_specific: true,
    enforce_uses_libs: false,
    dex_preopt: {
        enabled: false,
    },
}

android_app_import {
    name: "SurfaceLineageAuroraStore",
    apk: "AuroraStore.apk",
    presigned: true,
    preprocessed: true,
    product_specific: true,
    enforce_uses_libs: false,
    dex_preopt: {
        enabled: false,
    },
}
BP
