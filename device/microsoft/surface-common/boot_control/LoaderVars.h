// The UEFI variables that choose what starts, through efivarfs: systemd-boot's one-time choice of boot
// entry (LoaderEntryOneShot), the firmware's one-time choice of boot loader (BootNext), and its boot list.
#pragma once

#include <cstdint>
#include <string>

namespace loader {

// Start this entry (a file name in loader/entries) once, on the next restart. systemd-boot deletes
// the variable before it starts the entry.
bool SetOneShot(const std::string& entry);
// True while a one-time choice is waiting for a restart
bool OneShotPending();
bool ClearOneShot();

// The entry that systemd-boot started this time
std::string SelectedEntry();
// Whether this start went through shim, and through a signed boot file (scripts/lineage-bootfs.sh)
bool StartedThroughShim();
bool StartedFromSignedFile();

// Whether the firmware has Secure Boot on
bool SecureBootOn();
// Whether shim accepts files signed with this certificate (DER), because its key has been enrolled. Shim
// passes on its list of keys, with Secure Boot off too; without shim, this is always false.
bool KeyEnrolled(const std::string& certificate);

// A partition as the firmware describes it, in 512-byte sectors
struct Partition {
    uint32_t number;
    uint64_t start;
    uint64_t size;
    std::string uuid;
};
// Start another boot loader once, on the next restart: adds it to the firmware's boot entries, but not
// to the boot order. The firmware deletes BootNext before it starts the boot loader. <file> is a path on
// the partition, with backslashes.
bool SetBootNext(const Partition& partition, const std::string& file);
// Removes the boot entry that SetBootNext added
void RemoveBootNext();

// Puts another boot loader in the firmware's boot order, right after the one that started this system. The
// firmware starts it if that one can't be loaded.
bool SetPrevious(const Partition& partition, const std::string& file);
// Whether the firmware started that one this time
bool StartedFromPrevious();

}  // namespace loader
