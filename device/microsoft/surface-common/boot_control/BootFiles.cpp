#include "BootFiles.h"

#include <fcntl.h>
#include <linux/fs.h>
#include <linux/hdreg.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cerrno>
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
constexpr char kPreviousFolder[] = "/EFI/surfacelineage-previous";  // the replaced boot loader
constexpr char kPreviousShim[] = "\\EFI\\surfacelineage-previous\\shimx64.efi";
// This file is there while an update's boot loader is installed but the update hasn't started fully yet. It
// holds the letter of the update's copy.
constexpr char kUnproven[] = "/surfacelineage/loader-unproven";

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

// Copies shim, its key manager and systemd-boot. shim is last, because it needs the others.
bool CopyBootLoader(const std::string& from, const char* from_shim, const std::string& to,
                    const char* to_shim) {
    if (!Copy(from + "mmx64.efi", to + "mmx64.efi") || !Copy(from + "grubx64.efi", to + "grubx64.efi")) {
        return false;
    }
    sync();
    if (!Copy(from + from_shim, to + to_shim)) return false;
    sync();
    return true;
}

// Whether a copy came with a boot loader and a signed boot file
bool HasBootLoader(const std::string& files) {
    for (const char* name : {kSignedFile, "shimx64.efi", "mmx64.efi", "grubx64.efi", "secureboot.cer"}) {
        if (!Exists(files + name)) return false;
    }
    return true;
}

bool SameContent(const std::string& a, const std::string& b) {
    std::string content_a, content_b;
    return ReadFileToString(a, &content_a) && ReadFileToString(b, &content_b) && content_a == content_b;
}

// Whether the tablet starts from the signed boot files. The trial folder is only there until the move to
// them is finished.
bool HasSignedBoot() {
    const std::string esp = kEsp;
    return Exists(esp + "/EFI/BOOT/grubx64.efi") && !Exists(esp + kTrialFolder);
}

bool RestorePrevious() {
    const std::string esp = kEsp;
    if (!CopyBootLoader(esp + kPreviousFolder + "/", "shimx64.efi", esp + "/EFI/BOOT/", "BOOTX64.EFI")) {
        return false;
    }
    if (unlink((esp + kUnproven).c_str()) != 0 && errno != ENOENT) {
        PLOG(ERROR) << "can't delete " << kUnproven;
        return false;
    }
    sync();
    return true;
}

// After a full start
void ConfirmBootLoader() {
    const std::string esp = kEsp;
    if (loader::StartedFromPrevious()) {
        LOG(ERROR) << "the boot loader didn't start; repairing it from the fallback";
        RestorePrevious();
    } else if (Exists(esp + kUnproven)) {
        LOG(INFO) << "the update's boot loader works";
        unlink((esp + kUnproven).c_str());
        sync();
        // From now on the fallback is this version's too: the old one only belongs to the old system
        CopyBootLoader(esp + "/EFI/BOOT/", "BOOTX64.EFI", esp + kPreviousFolder + "/", "shimx64.efi");
    }
}

// Tries the signed boot files on a tablet from before Secure Boot support, or installs them if that worked
void MoveToSignedBoot(int slot, const std::string& files) {
    const std::string esp = kEsp;
    const std::string boot = esp + "/EFI/BOOT/";
    const std::string trial = esp + kTrialFolder;
    const std::string trial_entry = esp + "/loader/entries/" + kTrialEntry;

    if (loader::StartedThroughShim() && loader::StartedFromSignedFile()) {
        // It works on this tablet: use it from now on
        if (!WriteSignedEntries(slot) ||
            (!Exists(boot + "BOOTX64.OLD") && !Copy(boot + "BOOTX64.EFI", boot + "BOOTX64.OLD")) ||
            !Copy(files + "secureboot.cer", esp + "/surfacelineage.cer") ||
            !CopyBootLoader(files, "shimx64.efi", boot, "BOOTX64.EFI")) {
            return;
        }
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

bool InstallBootLoader(int slot) {
    const std::string esp = kEsp;
    const std::string files = esp + "/surfacelineage/" + Letter(slot) + "/";
    const std::string boot = esp + "/EFI/BOOT/";
    const std::string previous = esp + kPreviousFolder + "/";
    if (!HasSignedBoot() || !HasBootLoader(files)) return true;

    std::string certificate;
    if (!ReadFileToString(files + "secureboot.cer", &certificate)) return false;
    if (loader::SecureBootOn() && !loader::KeyEnrolled(certificate)) {
        LOG(ERROR) << "Secure Boot is on, and this tablet hasn't accepted the update's key: it couldn't start";
        return false;
    }
    if (!SameContent(files + "secureboot.cer", esp + "/surfacelineage.cer") &&
        !Copy(files + "secureboot.cer", esp + "/surfacelineage.cer")) {
        return false;
    }
    if (SameContent(files + "shimx64.efi", boot + "BOOTX64.EFI") &&
        SameContent(files + "mmx64.efi", boot + "mmx64.efi") &&
        SameContent(files + "grubx64.efi", boot + "grubx64.efi")) {
        return true;
    }
    // Only keep the running system's
    if (!Exists(esp + kUnproven)) {
        mkdir(previous.c_str(), 0700);
        if (!CopyBootLoader(boot, "BOOTX64.EFI", previous, "shimx64.efi")) return false;
        loader::Partition partition;
        if (!EspPartition(&partition) || !loader::SetPrevious(partition, kPreviousShim)) {
            LOG(WARNING) << "the previous boot loader isn't in the firmware's boot list";
        }
    }
    if (!WriteFileSafely(esp + kUnproven, Letter(slot))) return false;
    sync();
    if (!CopyBootLoader(files, "shimx64.efi", boot, "BOOTX64.EFI")) {
        RestorePrevious();
        return false;
    }
    LOG(INFO) << "installed the boot loader of " << kSuffixes[slot];
    return true;
}

void UndoBootLoader() {
    Mount mounted("EFI", kEsp, 0);
    if (mounted && Exists(std::string(kEsp) + kUnproven) && RestorePrevious()) {
        LOG(INFO) << "put the previous boot loader back";
    }
}

bool RemoveOtherBootLoader(int slot) {
    Mount mounted("EFI", kEsp, 0);
    std::string owner;
    if (!mounted || !ReadFileToString(std::string(kEsp) + kUnproven, &owner) || owner == Letter(slot)) {
        return false;
    }
    LOG(ERROR) << "the installed boot loader belongs to an update that didn't start; putting the old one back";
    return RestorePrevious();
}

void CheckBootLoader(int slot) {
    Mount mounted("EFI", kEsp, 0);
    if (!mounted) return;
    const std::string files = std::string(kEsp) + "/surfacelineage/" + Letter(slot) + "/";
    if (HasSignedBoot()) {
        ConfirmBootLoader();
    } else if (HasBootLoader(files)) {
        MoveToSignedBoot(slot, files);
    }
}

}  // namespace bootfiles
