# SurfaceDroid boot assessment (run by init after sys.boot_completed=1).
# systemd-boot counts tries on the Intel-graphics entry (loader/entries/surfacedroid+LEFT[-DONE].conf)
# and falls back to "safe graphics" once they run out. A completed boot resets the entry to 3 tries.
ESP=/mnt/surfacedroid-esp
mkdir -p $ESP
mount -t vfat -o noatime /dev/block/by-name/EFI $ESP || exit 0
for f in $ESP/loader/entries/surfacedroid+*.conf; do
  [ -e "$f" ] || continue
  [ "$f" = "$ESP/loader/entries/surfacedroid+3.conf" ] || mv "$f" $ESP/loader/entries/surfacedroid+3.conf
done
sync
umount $ESP
