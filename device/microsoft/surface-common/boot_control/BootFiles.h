// The files on the EFI partition: each system copy's boot files and entries, and the boot loader.
#pragma once

#include <string>

namespace bootfiles {

constexpr const char* kSuffixes[] = {"_a", "_b"};
constexpr char kByName[] = "/dev/block/by-name/";
constexpr char kEsp[] = "/dev/surface_esp";  // where the EFI partition is mounted for a change
constexpr char kSignedFile[] = "system.efi";  // a copy's signed boot file

inline const char* Letter(int slot) { return kSuffixes[slot] + 1; }

// A FAT partition of the running system's disk, mounted while this object exists
class Mount {
  public:
    Mount(const std::string& partition, const char* path, unsigned long flags);
    ~Mount();
    Mount(const Mount&) = delete;
    Mount& operator=(const Mount&) = delete;
    explicit operator bool() const { return mounted_; }

  private:
    const char* path_;
    bool mounted_;
};

// Writes to a temporary file first, so a power cut never leaves half a file under the real name
bool WriteFileSafely(const std::string& path, const std::string& content);

// Writes the boot entries of a copy that has a signed boot file. The EFI partition must be mounted.
bool WriteSignedEntries(int slot);

// Installs the boot loader (shim and systemd-boot) that came with a copy, if it's another one, so that the
// restart into an update uses it. The EFI partition must be mounted.
//
// A system only runs with the boot loader that it came with. The replaced one stays as the next choice in the
// firmware's boot list until the update has started fully. If the update fails, whether in the boot loader
// or in Android, both go back.
bool InstallBootLoader(int slot);
// Puts the replaced boot loader back, when the update is cancelled or has failed
void UndoBootLoader();
// The same, but only if the installed boot loader belongs to another copy than this one. Returns whether it
// was put back.
bool RemoveOtherBootLoader(int slot);

// Checks the boot loader that started the running copy. Call it when that copy is the default, has started
// fully, and no update waits for a restart.
//
// A tablet from before Secure Boot support first moves to the signed boot files. The next restart tries
// them once: BootNext starts shim from its own folder, and a one-time boot entry starts the signed boot
// file. If Android starts fully that way, they replace the old boot loader and entries. If not, the next
// restart uses the old ones, which haven't changed.
void CheckBootLoader(int slot);
// Whether this start is that one-time try of the signed boot files
bool TryingSignedBoot();

}  // namespace bootfiles
