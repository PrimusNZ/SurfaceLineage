#!/usr/bin/env bash
# Development only: try a changed file on a running tablet without a build (needs the development
# defaults: adb over Wi-Fi on port 5555 and adb shell root).
#   scripts/dev-push.sh <tablet-ip> <local-file> <path-on-tablet>   lay the file over the system file
#                                                                   until the next restart
#   scripts/dev-push.sh <tablet-ip> --apk <app.apk>                 install an app update (stays
#                                                                   until the next write of the stick)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ADB="${ADB:-$REPO_ROOT/../lineage/out/host/linux-x86/bin/adb}"
[ $# -ge 3 ] || { sed -n '2,8p' "$0"; exit 1; }
T="$1"; case "$T" in *:*) ;; *) T="$T:5555" ;; esac
"$ADB" connect "$T" >/dev/null
A=("$ADB" -s "$T")
if [ "$2" = --apk ]; then
  "${A[@]}" install -r "$3"
  exit 0
fi
src="$2"; dst="$3"; tmp="/data/local/tmp/devpush/$(basename "$dst")"
"${A[@]}" shell "mkdir -p /data/local/tmp/devpush"
"${A[@]}" push "$src" "$tmp" >/dev/null
"${A[@]}" shell "su --mount-master -c '
  [ -e \"$dst\" ] || { echo \"$dst does not exist on the tablet\"; exit 1; }
  umount \"$dst\" 2>/dev/null
  chmod \$(stat -c %a \"$dst\") \"$tmp\"; chcon \$(ls -Z \"$dst\" | cut -d\" \" -f1) \"$tmp\"
  mount --bind \"$tmp\" \"$dst\" && echo \"$dst replaced until the next restart\"'"
