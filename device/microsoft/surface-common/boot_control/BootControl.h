// Boot control HAL for UEFI Surfaces that start through systemd-boot.
//
// The disk holds two system copies ("slots"), _a and _b. The EFI partition holds each copy's signed
// boot file (kernel, ramdisk and boot options) in surfacelineage/a and surfacelineage/b, with boot
// entries loader/entries/surfacelineage-a*.conf and -b*.conf. loader.conf names the default entry.
//
// An update is written to the unused copy; its boot files arrive in the bootfs partition of that
// copy, because updates can only write whole partitions. Making the copy active puts those files on
// the EFI partition and has systemd-boot start the copy once (LoaderEntryOneShot). systemd-boot
// forgets this before it starts the copy, so if the update crashes or hangs, the next restart uses
// the default: the old copy. When the update has started fully, it becomes the default.
//
// The update's boot loader is installed when its copy is made active (BootFiles.h). The two belong together:
// if either doesn't start, both have failed, and the old copy starts again with its own boot loader.
//
// The state is kept in the misc partition, in the space Android reserves for the boot loader.
#pragma once

#include <mutex>
#include <string>

#include <aidl/android/hardware/boot/BnBootControl.h>

namespace aidl::android::hardware::boot {

class BootControl final : public BnBootControl {
  public:
    BootControl();
    // Runs beside the service: publishes the Secure Boot status, and makes a started update the default or
    // restarts if it hangs
    void startTrialWatcher();

    ::ndk::ScopedAStatus getActiveBootSlot(int32_t* _aidl_return) override;
    ::ndk::ScopedAStatus getCurrentSlot(int32_t* _aidl_return) override;
    ::ndk::ScopedAStatus getNumberSlots(int32_t* _aidl_return) override;
    ::ndk::ScopedAStatus getSnapshotMergeStatus(MergeStatus* _aidl_return) override;
    ::ndk::ScopedAStatus getSuffix(int32_t in_slot, std::string* _aidl_return) override;
    ::ndk::ScopedAStatus isSlotBootable(int32_t in_slot, bool* _aidl_return) override;
    ::ndk::ScopedAStatus isSlotMarkedSuccessful(int32_t in_slot, bool* _aidl_return) override;
    ::ndk::ScopedAStatus markBootSuccessful() override;
    ::ndk::ScopedAStatus setActiveBootSlot(int32_t in_slot) override;
    ::ndk::ScopedAStatus setSlotAsUnbootable(int32_t in_slot) override;
    ::ndk::ScopedAStatus setSnapshotMergeStatus(MergeStatus in_status) override;

  private:
    struct State {
        uint32_t magic;
        uint8_t version;
        uint8_t active;         // copy to start next
        uint8_t default_slot;   // copy that loader.conf starts
        uint8_t reserved;
        uint8_t bootable[2];
        uint8_t successful[2];
        uint32_t checksum;      // of the bytes before it
    };
    static uint32_t Checksum(const State& state);

    void load();
    bool save();
    bool makeCurrentDefault();  // needs mutex_
    void publishUpdateState();  // needs mutex_
    void checkBootLoader();     // needs mutex_
    void publishSecureBoot();   // needs mutex_

    std::mutex mutex_;
    State state_ = {};
    int current_ = 0;
    bool live_ = false;  // running from the USB stick
    bool loader_checked_ = false;  // checkBootLoader has done its work for this start
};

}  // namespace aidl::android::hardware::boot
