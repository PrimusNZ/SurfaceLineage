// systemd-boot's one-time choice of boot entry: the UEFI variable LoaderEntryOneShot, through efivarfs.
#pragma once

#include <string>

namespace loader {

// Start this entry (a file name in loader/entries) once, on the next restart. systemd-boot deletes
// the variable before it starts the entry.
bool SetOneShot(const std::string& entry);
// True while a one-time choice is waiting for a restart
bool OneShotPending();
bool ClearOneShot();

}  // namespace loader
