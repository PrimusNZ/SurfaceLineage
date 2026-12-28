#include "BootControl.h"

#include <fcntl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <unistd.h>

#include <chrono>
#include <cstddef>
#include <filesystem>
#include <system_error>
#include <thread>
#include <vector>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <android-base/strings.h>
#include <android-base/unique_fd.h>

#include "BootFiles.h"
#include "LoaderVars.h"

using android::base::GetProperty;
using android::base::ReadFileToString;
using bootfiles::kByName;
using bootfiles::kEsp;
using bootfiles::kSignedFile;
using bootfiles::kSuffixes;
using bootfiles::Letter;
using bootfiles::Mount;
using bootfiles::WriteFileSafely;
using ndk::ScopedAStatus;
using namespace std::chrono_literals;

namespace aidl::android::hardware::boot {
namespace {

constexpr int kSlots = 2;
constexpr off64_t kStateOffset = 2048;  // misc: 2 KiB to 16 KiB belongs to the boot loader
constexpr uint32_t kMagic = 0x42414c53;  // "SLAB"
constexpr uint8_t kVersion = 1;
constexpr char kBootfs[] = "/dev/surface_bootfs";  // where an update's boot files are mounted
// An update's first start normally takes about a minute
constexpr auto kTrialTimeout = 5min;

// Where an update stands, for the messages while restarting and starting (android/patches):
// "ready" for the restart, "starting" for the first time, "failed" to start, or empty
constexpr char kUpdateProperty[] = "vendor.surface.update";

// For Settings > About tablet > Model (android/patches): "on" or "off", and whether the Secure Boot key is
// "enrolled" or "missing". The key's is empty if shim didn't start this system, because only shim knows.
constexpr char kSecureBootProperty[] = "vendor.surface.secure_boot";
constexpr char kSecureBootKeyProperty[] = "vendor.surface.secure_boot_key";

bool ValidSlot(int32_t slot) { return slot >= 0 && slot < kSlots; }

bool BootCompleted() { return GetProperty("sys.boot_completed", "") == "1"; }

ScopedAStatus InvalidSlot(int32_t slot) {
    return ScopedAStatus::fromServiceSpecificErrorWithMessage(
            IBootControl::INVALID_SLOT, ("Invalid slot " + std::to_string(slot)).c_str());
}

ScopedAStatus Result(bool ok, const char* what) {
    return ok ? ScopedAStatus::ok()
              : ScopedAStatus::fromServiceSpecificErrorWithMessage(IBootControl::COMMAND_FAILED, what);
}

std::string EntryFile(int slot) { return std::string("surfacelineage-") + Letter(slot) + ".conf"; }

// Whether a copy's bootfs partition has been written: it then starts with a FAT boot sector
bool HasBootfs(int slot) {
    uint8_t sector[512] = {};
    const std::string device = std::string(kByName) + "bootfs" + kSuffixes[slot];
    ::android::base::unique_fd fd(open(device.c_str(), O_RDONLY | O_CLOEXEC));
    return fd >= 0 && ::android::base::ReadFully(fd, sector, sizeof(sector)) &&
           sector[510] == 0x55 && sector[511] == 0xaa;
}

// Copies an update's boot files from its bootfs partition to the (mounted) EFI partition
bool CopyBootFiles(int slot) {
    Mount bootfs(std::string("bootfs") + kSuffixes[slot], kBootfs, MS_RDONLY);
    if (!bootfs) return false;
    const std::string target = std::string(kEsp) + "/surfacelineage/" + Letter(slot);
    std::error_code error;
    std::filesystem::remove_all(target, error);  // the old files first: the space may be needed
    if (mkdir(target.c_str(), 0700) != 0) {
        PLOG(ERROR) << "can't create " << target;
        return false;
    }
    std::vector<std::string> names;
    for (std::filesystem::directory_iterator it(kBootfs, error), end; !error && it != end;
         it.increment(error)) {
        if (it->is_regular_file(error)) names.push_back(it->path().filename());
    }
    if (error || names.empty()) {
        LOG(ERROR) << "can't list the update's boot files: " << error.message();
        return false;
    }
    for (const std::string& name : names) {
        std::string content;
        if (!ReadFileToString(std::string(kBootfs) + "/" + name, &content)) {
            PLOG(ERROR) << "can't read " << name;
            return false;
        }
        if (!WriteFileSafely(target + "/" + name, content)) return false;
    }
    return true;
}

// Writes the boot entries of a copy
bool WriteEntries(int from, int to) {
    const std::string dir = std::string(kEsp) + "/loader/entries/";
    const std::string files = std::string(kEsp) + "/surfacelineage/" + Letter(to) + "/";
    if (access((files + kSignedFile).c_str(), R_OK) == 0) return bootfiles::WriteSignedEntries(to);

    // An update without a signed boot file: the running copy's entries, with the other copy's files and
    // partitions. They hold what depends on this disk, so an update can't bring them.
    for (const char* variant : {"", "-safe", "-debug"}) {
        std::string entry;
        const std::string source = dir + "surfacelineage-" + Letter(from) + variant + ".conf";
        if (!ReadFileToString(source, &entry)) {
            PLOG(ERROR) << "can't read " << source;
            return false;
        }
        if (entry.find("androidboot.slot_suffix=_") == std::string::npos) {
            LOG(ERROR) << "the update has no signed boot file, and this system starts from one";
            return false;
        }
        for (const std::string prefix : {"/surfacelineage/", "androidboot.slot_suffix=_"}) {
            entry = ::android::base::StringReplace(entry, prefix + Letter(from), prefix + Letter(to),
                                                   true);
        }
        if (!WriteFileSafely(dir + "surfacelineage-" + Letter(to) + variant + ".conf", entry)) {
            return false;
        }
    }
    return true;
}

// Have systemd-boot start a copy once, on the next restart
bool StartOnce(int current, int slot) {
    {
        Mount esp("EFI", kEsp, 0);
        if (!esp) return false;
        if (slot != current && HasBootfs(slot)) {
            if (!CopyBootFiles(slot) || !WriteEntries(current, slot)) return false;
        }
        // (A copy put there by the installer has no bootfs, but its files are on the EFI partition)
        const std::string root = kEsp;
        const std::string files = root + "/surfacelineage/" + Letter(slot) + "/";
        const std::string entry = root + "/loader/entries/" + EntryFile(slot);
        if ((access((files + kSignedFile).c_str(), R_OK) != 0 &&
             access((files + "kernel").c_str(), R_OK) != 0) ||
            access(entry.c_str(), R_OK) != 0) {
            PLOG(ERROR) << "boot files or entry missing for " << kSuffixes[slot];
            return false;
        }
        if (slot != current && !bootfiles::InstallBootLoader(slot)) return false;
        sync();
    }
    if (!loader::SetOneShot(EntryFile(slot))) {
        bootfiles::UndoBootLoader();
        return false;
    }
    return true;
}

// Restarts at once. In the constructor, init is still waiting for this service, so asking init doesn't work.
void RestartNow() {
    sync();
    reboot(RB_AUTOBOOT);
}

// Make a copy the one that starts from now on
bool WriteDefault(int slot) {
    Mount esp("EFI", kEsp, 0);
    if (!esp) return false;
    const std::string path = std::string(kEsp) + "/loader/loader.conf";
    std::string old;
    if (!ReadFileToString(path, &old)) {
        PLOG(ERROR) << "can't read " << path;
        return false;
    }
    std::string config = "default " + EntryFile(slot) + "\n";
    for (const std::string& line : ::android::base::Split(old, "\n")) {
        if (!line.empty() && !::android::base::StartsWith(line, "default ")) config += line + "\n";
    }
    if (!WriteFileSafely(path, config)) return false;
    sync();
    return true;
}

}  // namespace

uint32_t BootControl::Checksum(const State& state) {
    uint32_t hash = 2166136261u;  // FNV-1a
    const auto* bytes = reinterpret_cast<const uint8_t*>(&state);
    for (size_t i = 0; i < offsetof(State, checksum); ++i) hash = (hash ^ bytes[i]) * 16777619u;
    return hash;
}

BootControl::BootControl() {
    current_ = GetProperty("ro.boot.slot_suffix", "") == kSuffixes[1] ? 1 : 0;
    live_ = GetProperty("ro.boot.fstab_suffix", "") == "surface_live";
    load();
    if (live_) return;

    // A system only runs with its own boot loader. These checks come before the service is there, and Android
    // doesn't open the user's data without it. The saved state stays as it is, so the old copy still sees that
    // the update failed.
    if (current_ != state_.default_slot && loader::StartedFromPrevious()) {
        LOG(ERROR) << "the update's boot loader didn't start; restarting to what worked before";
        bootfiles::UndoBootLoader();
        RestartNow();
    }
    // An update that crashed, or was cut off while it was being applied, leaves its boot loader behind
    if (current_ == state_.default_slot && !loader::OneShotPending() &&
        bootfiles::RemoveOtherBootLoader(current_) && !loader::StartedFromPrevious() && !BootCompleted()) {
        RestartNow();
    }

    if (current_ == state_.default_slot && state_.active != current_ &&
        !loader::OneShotPending()) {
        // The other copy was to be started, but this one is running: it failed
        LOG(ERROR) << "slot " << kSuffixes[state_.active] << " didn't start; staying on "
                   << kSuffixes[current_];
        state_.bootable[state_.active] = 0;
        state_.successful[state_.active] = 0;
        state_.active = current_;
        save();
        ::android::base::SetProperty(kUpdateProperty, "failed");
    } else {
        publishUpdateState();
    }
    LOG(INFO) << "running " << kSuffixes[current_] << ", default " << kSuffixes[state_.default_slot]
              << ", next " << kSuffixes[state_.active];
}

void BootControl::publishUpdateState() {
    const char* value = "";
    if (current_ != state_.default_slot) {
        value = "starting";
    } else if (state_.active != current_) {
        value = "ready";
    }
    ::android::base::SetProperty(kUpdateProperty, value);
}

void BootControl::load() {
    const std::string misc = std::string(kByName) + "misc";
    ::android::base::unique_fd fd(open(misc.c_str(), O_RDONLY | O_CLOEXEC));
    if (fd >= 0 && ::android::base::ReadFullyAtOffset(fd, &state_, sizeof(state_), kStateOffset) &&
        state_.magic == kMagic && state_.version == kVersion && state_.checksum == Checksum(state_) &&
        ValidSlot(state_.active) && ValidSlot(state_.default_slot)) {
        return;
    }
    // Newly installed: the running copy is the good one, and the other is empty
    LOG(INFO) << "no saved boot state, starting with " << kSuffixes[current_];
    state_ = {};
    state_.magic = kMagic;
    state_.version = kVersion;
    state_.active = state_.default_slot = current_;
    state_.bootable[current_] = state_.successful[current_] = 1;
    if (!live_) save();
}

bool BootControl::save() {
    state_.checksum = Checksum(state_);
    const std::string misc = std::string(kByName) + "misc";
    ::android::base::unique_fd fd(open(misc.c_str(), O_WRONLY | O_CLOEXEC));
    if (fd < 0 ||
        !::android::base::WriteFullyAtOffset(fd, &state_, sizeof(state_), kStateOffset) ||
        fsync(fd.get()) != 0) {
        PLOG(ERROR) << "can't save the boot state to " << misc;
        return false;
    }
    return true;
}

bool BootControl::makeCurrentDefault() {
    if (live_ || current_ == state_.default_slot) return true;
    if (!WriteDefault(current_)) return false;
    LOG(INFO) << kSuffixes[current_] << " started fully and is now the default";
    state_.default_slot = current_;
    publishUpdateState();
    return save();
}

void BootControl::startTrialWatcher() {
    std::thread([this] {
        std::lock_guard<std::mutex> lock(mutex_);
        publishSecureBoot();
    }).detach();
    if (live_) return;
    const bool update = current_ != state_.default_slot;
    if (!update && !bootfiles::TryingSignedBoot()) {
        std::thread([this] {
            ::android::base::WaitForProperty("sys.boot_completed", "1");
            std::lock_guard<std::mutex> lock(mutex_);
            checkBootLoader();
        }).detach();
        return;
    }
    std::thread([this, update] {
        LOG(INFO) << "first start of " << kSuffixes[current_]
                  << (update ? " after an update" : " from its signed boot file");
        if (!::android::base::WaitForProperty("sys.boot_completed", "1", kTrialTimeout)) {
            LOG(ERROR) << "it didn't start in time; restarting to what worked before";
            if (update) {
                ::android::base::SetProperty(kUpdateProperty, "failed");
                std::this_thread::sleep_for(6s);  // time for the boot animation to show it
                std::lock_guard<std::mutex> lock(mutex_);
                bootfiles::UndoBootLoader();
            }
            ::android::base::SetProperty("sys.powerctl", "reboot,update_timeout");
            std::this_thread::sleep_for(60s);
            RestartNow();
        }
        // If Android hasn't marked this start successful yet, markBootSuccessful() finishes the job
        std::lock_guard<std::mutex> lock(mutex_);
        if (state_.successful[current_] && makeCurrentDefault()) checkBootLoader();
    }).detach();
}

void BootControl::publishSecureBoot() {
    ::android::base::SetProperty(kSecureBootProperty, loader::SecureBootOn() ? "on" : "off");
    if (!loader::StartedThroughShim()) return;
    Mount esp("EFI", kEsp, MS_RDONLY);
    if (!esp) return;
    const std::string file =
            std::string(kEsp) + "/surfacelineage/" + Letter(current_) + "/secureboot.cer";
    std::string certificate;
    if (!ReadFileToString(file, &certificate) || certificate.empty()) {
        PLOG(ERROR) << "can't read " << file;
        return;
    }
    ::android::base::SetProperty(kSecureBootKeyProperty,
                                 loader::KeyEnrolled(certificate) ? "enrolled" : "missing");
}

void BootControl::checkBootLoader() {
    // Not while an update waits for a restart, or before this copy is the default
    if (live_ || loader_checked_ || current_ != state_.default_slot || current_ != state_.active) return;
    loader_checked_ = true;
    bootfiles::CheckBootLoader(current_);
}

ScopedAStatus BootControl::getActiveBootSlot(int32_t* _aidl_return) {
    std::lock_guard<std::mutex> lock(mutex_);
    *_aidl_return = state_.active;
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::getCurrentSlot(int32_t* _aidl_return) {
    *_aidl_return = current_;
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::getNumberSlots(int32_t* _aidl_return) {
    *_aidl_return = kSlots;
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::getSuffix(int32_t in_slot, std::string* _aidl_return) {
    *_aidl_return = ValidSlot(in_slot) ? kSuffixes[in_slot] : "";
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::isSlotBootable(int32_t in_slot, bool* _aidl_return) {
    if (!ValidSlot(in_slot)) return InvalidSlot(in_slot);
    std::lock_guard<std::mutex> lock(mutex_);
    *_aidl_return = state_.bootable[in_slot];
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::isSlotMarkedSuccessful(int32_t in_slot, bool* _aidl_return) {
    if (!ValidSlot(in_slot)) return InvalidSlot(in_slot);
    std::lock_guard<std::mutex> lock(mutex_);
    *_aidl_return = state_.successful[in_slot];
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::markBootSuccessful() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (live_) return ScopedAStatus::ok();
    state_.bootable[current_] = state_.successful[current_] = 1;
    if (!save()) return Result(false, "can't save the boot state");
    // The default only changes once Android has started fully (see startTrialWatcher)
    if (BootCompleted() && !makeCurrentDefault()) {
        return Result(false, "can't make the current system the default");
    }
    if (BootCompleted()) checkBootLoader();
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::setActiveBootSlot(int32_t in_slot) {
    if (!ValidSlot(in_slot)) return InvalidSlot(in_slot);
    std::lock_guard<std::mutex> lock(mutex_);
    if (live_) return Result(in_slot == current_, "running from the USB stick");
    if (in_slot == state_.default_slot) {
        if (!loader::ClearOneShot()) return Result(false, "can't cancel the start of the other system");
        // An update's boot loader is only untried while that update waits for a restart
        if (state_.active != in_slot) bootfiles::UndoBootLoader();
    } else if (!StartOnce(current_, in_slot)) {
        return Result(false, "can't set up a start of that system");
    }
    state_.active = in_slot;
    state_.bootable[in_slot] = 1;
    publishUpdateState();
    return Result(save(), "can't save the boot state");
}

ScopedAStatus BootControl::setSlotAsUnbootable(int32_t in_slot) {
    if (!ValidSlot(in_slot)) return InvalidSlot(in_slot);
    std::lock_guard<std::mutex> lock(mutex_);
    if (live_) return Result(false, "running from the USB stick");
    if (in_slot == state_.active && in_slot != state_.default_slot) {
        // It was to be started next: stay with the default
        if (!loader::ClearOneShot()) return Result(false, "can't cancel the start of that system");
        bootfiles::UndoBootLoader();
        state_.active = state_.default_slot;
        publishUpdateState();
    }
    state_.bootable[in_slot] = state_.successful[in_slot] = 0;
    return Result(save(), "can't save the boot state");
}

// Only Virtual A/B merges snapshots; both copies here are complete
ScopedAStatus BootControl::getSnapshotMergeStatus(MergeStatus* _aidl_return) {
    *_aidl_return = MergeStatus::NONE;
    return ScopedAStatus::ok();
}

ScopedAStatus BootControl::setSnapshotMergeStatus(MergeStatus) {
    return ScopedAStatus::ok();
}

}  // namespace aidl::android::hardware::boot
