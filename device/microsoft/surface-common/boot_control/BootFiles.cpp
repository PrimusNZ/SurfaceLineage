#include "BootFiles.h"

#include <fcntl.h>
#include <linux/fs.h>
#include <linux/hdreg.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include <filesystem>
#include <iterator>
#include <system_error>
#include <utility>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <android-base/unique_fd.h>

#include "LoaderVars.h"

using android::base::GetProperty;
using android::base::ReadFileToString;

namespace bootfiles {
namespace {

constexpr char kTrialEntry[] = "surfacelineage-trial.conf";
constexpr char kTrialFolder[] = "/EFI/surfacelineage";  // shim here until it has started once
constexpr char kTrialShim[] = "\\EFI\\surfacelineage\\shimx64.efi";
constexpr int kMaxTries = 2;  // for each build

std::string SignedEntry(int slot, int variant, const std::string& title) {
    // An entry chooses the boot options inside the signed boot file by their number, see
    // scripts/lineage-bootfs.sh: three for each copy
    return "title   " + title + "\nefi     /surfacelineage/" + Letter(slot) + "/" + kSignedFile +
           "\noptions @" + std::to_string(slot * 3 + variant) + "\n";
}

bool Exists(const std::string& path) { return access(path.c_str(), F_OK) == 0; }

bool Copy(const std::string& from, const std::string& to) {
    std::string content;
    if (!ReadFileToString(from, &content) || content.empty()) {
        PLOG(ERROR) << "can't read " << from;
        return false;
    }
    std::string check;
    if (!WriteFileSafely(to, content)) return false;
    if (!ReadFileToString(to, &check) || check != content) {
        LOG(ERROR) << to << " doesn't read back as written";
        return false;
    }
    return true;
}

bool EspPartition(loader::Partition* partition) {
    android::base::unique_fd fd(open((std::string(kByName) + "EFI").c_str(), O_RDONLY | O_CLOEXEC));
    hd_geometry geometry = {};
    uint64_t bytes = 0;
    if (fd < 0 || ioctl(fd.get(), HDIO_GETGEO, &geometry) != 0 ||
        ioctl(fd.get(), BLKGETSIZE64, &bytes) != 0) {
        PLOG(ERROR) << "can't find where the EFI partition is";
        return false;
    }
    // The installer always makes it the first partition
    *partition = {1, geometry.start, bytes / 512, GetProperty("ro.boot.boot_part_uuid", "")};
    return true;
}

// Counts the tries of this build, so that a tablet where it doesn't work isn't restarted into it forever
bool CountTry(const std::string& file) {
    const std::string build = GetProperty("ro.build.version.incremental", "");
    std::string old;
    int tries = 0;
    if (ReadFileToString(file, &old) && old.compare(0, build.size() + 1, build + " ") == 0) {
        tries = atoi(old.c_str() + build.size() + 1);
    }
    if (tries >= kMaxTries) return false;
    return WriteFileSafely(file, build + " " + std::to_string(tries + 1) + "\n");
}

}  // namespace

Mount::Mount(const std::string& partition, const char* path, unsigned long flags) : path_(path) {
    mkdir(path, 0700);
    const std::string device = kByName + partition;
    mounted_ = mount(device.c_str(), path, "vfat", flags | MS_NOSUID | MS_NODEV | MS_NOEXEC,
                     nullptr) == 0;
    if (!mounted_) PLOG(ERROR) << "can't mount " << device;
}

Mount::~Mount() {
    if (mounted_ && umount(path_) != 0) PLOG(ERROR) << "can't unmount " << path_;
}

bool WriteFileSafely(const std::string& path, const std::string& content) {
    const std::string temp = path + ".new";
    android::base::unique_fd fd(open(temp.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600));
    if (fd < 0 || !android::base::WriteStringToFd(content, fd) || fsync(fd.get()) != 0) {
        PLOG(ERROR) << "can't write " << temp;
        return false;
    }
    fd.reset();
    if (rename(temp.c_str(), path.c_str()) != 0) {
        PLOG(ERROR) << "can't replace " << path;
        return false;
    }
    return true;
}

bool WriteSignedEntries(int slot) {
    const std::string base = std::string(kEsp) + "/loader/entries/surfacelineage-" + Letter(slot);
    return WriteFileSafely(base + ".conf", SignedEntry(slot, 0, "SurfaceLineage")) &&
           WriteFileSafely(base + "-safe.conf",
                           SignedEntry(slot, 1, "SurfaceLineage (safe graphics)")) &&
           WriteFileSafely(base + "-debug.conf", SignedEntry(slot, 2, "SurfaceLineage (debug)"));
}

bool TryingSignedBoot() { return loader::SelectedEntry() == kTrialEntry; }

void MoveToSignedBoot(int slot) {
    Mount mounted("EFI", kEsp, 0);
    if (!mounted) return;
    const std::string esp = kEsp;
    const std::string files = esp + "/surfacelineage/" + Letter(slot) + "/";
    const std::string boot = esp + "/EFI/BOOT/";
    const std::string trial = esp + kTrialFolder;
    const std::string trial_entry = esp + "/loader/entries/" + kTrialEntry;

    // The trial folder is only there until the move is finished
    if (Exists(boot + "grubx64.efi") && !Exists(trial)) return;
    for (const char* name : {kSignedFile, "shimx64.efi", "mmx64.efi", "grubx64.efi", "secureboot.cer"}) {
        if (!Exists(files + name)) return;
    }

    if (loader::StartedThroughShim() && loader::StartedFromSignedFile()) {
        // It works on this tablet: use it from now on. shim is last, because it needs the others.
        if (!WriteSignedEntries(slot) || !Copy(files + "secureboot.cer", esp + "/surfacelineage.cer") ||
            !Copy(files + "mmx64.efi", boot + "mmx64.efi") ||
            !Copy(files + "grubx64.efi", boot + "grubx64.efi") ||
            (!Exists(boot + "BOOTX64.OLD") && !Copy(boot + "BOOTX64.EFI", boot + "BOOTX64.OLD"))) {
            return;
        }
        sync();
        if (!Copy(files + "shimx64.efi", boot + "BOOTX64.EFI")) return;
        sync();
        std::error_code error;
        std::filesystem::remove(trial_entry, error);
        std::filesystem::remove_all(trial, error);
        sync();
        loader::RemoveBootNext();
        LOG(INFO) << "this tablet now starts from the signed boot file, and is ready for Secure Boot";
        return;
    }

    mkdir(trial.c_str(), 0700);
    if (!CountTry(trial + "/tries")) {
        LOG(ERROR) << "starting from the signed boot file didn't work; keeping the old boot loader";
        loader::RemoveBootNext();
        return;
    }
    loader::Partition partition;
    if (!Copy(files + "shimx64.efi", trial + "/shimx64.efi") ||
        !Copy(files + "mmx64.efi", trial + "/mmx64.efi") ||
        !Copy(files + "grubx64.efi", trial + "/grubx64.efi") ||
        !WriteFileSafely(trial_entry, SignedEntry(slot, 0, "SurfaceLineage")) || !EspPartition(&partition)) {
        return;
    }
    sync();
    if (!loader::SetBootNext(partition, kTrialShim)) return;
    if (!loader::SetOneShot(kTrialEntry)) {
        loader::RemoveBootNext();
        return;
    }
    LOG(INFO) << "the next restart tries the signed boot file";
}

}  // namespace bootfiles
