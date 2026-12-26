#include "LoaderVars.h"

#include <fcntl.h>
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/vfs.h>
#include <unistd.h>

#include <cerrno>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/unique_fd.h>
#include <linux/magic.h>

namespace loader {
namespace {

constexpr char kDir[] = "/sys/firmware/efi/efivars";
constexpr char kOneShot[] =
        "/sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f";
constexpr char kAttributes[] = {7, 0, 0, 0};  // non-volatile, boot and runtime access

// Android doesn't mount the firmware's variables
bool MountVariables() {
    struct statfs fs;
    if (statfs(kDir, &fs) == 0 && fs.f_type == EFIVARFS_MAGIC) return true;
    if (mount("efivarfs", kDir, "efivarfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, nullptr) == 0 ||
        errno == EBUSY) {
        return true;
    }
    PLOG(ERROR) << "can't mount efivarfs";
    return false;
}

// The kernel may protect efivarfs files with the immutable flag
void ClearImmutable() {
    android::base::unique_fd fd(open(kOneShot, O_RDONLY | O_CLOEXEC));
    int flags = 0;
    if (fd >= 0 && ioctl(fd.get(), FS_IOC_GETFLAGS, &flags) == 0 && (flags & FS_IMMUTABLE_FL)) {
        flags &= ~FS_IMMUTABLE_FL;
        if (ioctl(fd.get(), FS_IOC_SETFLAGS, &flags) != 0) PLOG(WARNING) << "FS_IOC_SETFLAGS";
    }
}

}  // namespace

bool SetOneShot(const std::string& entry) {
    if (!MountVariables()) return false;
    std::string content(kAttributes, sizeof(kAttributes));
    for (char c : entry) content.append({c, '\0'});  // UTF-16
    content.append(2, '\0');

    ClearImmutable();
    android::base::unique_fd fd(open(kOneShot, O_WRONLY | O_CREAT | O_CLOEXEC, 0644));
    // A variable has to be written with a single write()
    if (fd < 0 ||
        write(fd.get(), content.data(), content.size()) != static_cast<ssize_t>(content.size())) {
        PLOG(ERROR) << "can't write LoaderEntryOneShot";
        return false;
    }
    fd.reset();
    std::string check;
    if (!android::base::ReadFileToString(kOneShot, &check) || check != content) {
        LOG(ERROR) << "LoaderEntryOneShot doesn't read back as written";
        return false;
    }
    return true;
}

bool OneShotPending() {
    return MountVariables() && access(kOneShot, F_OK) == 0;
}

bool ClearOneShot() {
    if (!OneShotPending()) return true;
    ClearImmutable();
    if (unlink(kOneShot) != 0) {
        PLOG(ERROR) << "can't delete LoaderEntryOneShot";
        return false;
    }
    return true;
}

}  // namespace loader
