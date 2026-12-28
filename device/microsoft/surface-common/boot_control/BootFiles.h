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

// Moves an installed tablet to the boot loader for Secure Boot and to the signed boot file, once an
// update has brought them. The next restart tries both once: BootNext starts shim from its own folder,
// and a one-time boot entry starts the signed boot file. If Android starts fully that way, they replace
// the old boot loader and entries. If not, the next restart uses the old ones, which haven't changed.
// Call it when the running copy is the default, has started fully, and no update waits for a restart.
void MoveToSignedBoot(int slot);
// Whether this start is that one-time try
bool TryingSignedBoot();

}  // namespace bootfiles
