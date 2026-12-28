#include "LoaderVars.h"

#include <fcntl.h>
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/vfs.h>
#include <unistd.h>

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <system_error>
#include <vector>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/unique_fd.h>
#include <linux/magic.h>

namespace loader {
namespace {

constexpr char kDir[] = "/sys/firmware/efi/efivars";
constexpr char kLoaderGuid[] = "4a67b082-0a4c-41cf-b6c7-440b29bb8c4f";
constexpr char kGlobalGuid[] = "8be4df61-93ca-11d2-aa0d-00e098032b8c";
constexpr char kShimGuid[] = "605dab50-e046-4300-abb6-3dd810dd8b23";
constexpr char kTrialName[] = "SurfaceLineage trial";  // the boot entry that SetBootNext adds
constexpr char kPreviousName[] = "SurfaceLineage (previous)";  // the one that SetPrevious adds
constexpr char kAttributes[4] = {7, 0, 0, 0};  // non-volatile, boot and runtime access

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

std::string Path(const std::string& name, const char* guid) {
    return std::string(kDir) + "/" + name + "-" + guid;
}

// The kernel may protect efivarfs files with the immutable flag
void ClearImmutable(const std::string& path) {
    android::base::unique_fd fd(open(path.c_str(), O_RDONLY | O_CLOEXEC));
    int flags = 0;
    if (fd >= 0 && ioctl(fd.get(), FS_IOC_GETFLAGS, &flags) == 0 && (flags & FS_IMMUTABLE_FL)) {
        flags &= ~FS_IMMUTABLE_FL;
        if (ioctl(fd.get(), FS_IOC_SETFLAGS, &flags) != 0) PLOG(WARNING) << "FS_IOC_SETFLAGS";
    }
}

bool Exists(const std::string& name, const char* guid) {
    return MountVariables() && access(Path(name, guid).c_str(), F_OK) == 0;
}

// Without the attributes. Empty if there is no such variable.
std::string Read(const std::string& name, const char* guid) {
    std::string content;
    if (!Exists(name, guid) || !android::base::ReadFileToString(Path(name, guid), &content) ||
        content.size() < sizeof(kAttributes)) {
        return "";
    }
    return content.substr(sizeof(kAttributes));
}

bool Write(const std::string& name, const char* guid, const std::string& value) {
    if (!MountVariables()) return false;
    const std::string path = Path(name, guid);
    const std::string content = std::string(kAttributes, sizeof(kAttributes)) + value;
    ClearImmutable(path);
    android::base::unique_fd fd(open(path.c_str(), O_WRONLY | O_CREAT | O_CLOEXEC, 0644));
    // A variable has to be written with a single write()
    if (fd < 0 ||
        write(fd.get(), content.data(), content.size()) != static_cast<ssize_t>(content.size())) {
        PLOG(ERROR) << "can't write " << name;
        return false;
    }
    fd.reset();
    if (Read(name, guid) != value) {
        LOG(ERROR) << name << " doesn't read back as written";
        return false;
    }
    return true;
}

bool Delete(const std::string& name, const char* guid) {
    if (!Exists(name, guid)) return true;
    const std::string path = Path(name, guid);
    ClearImmutable(path);
    if (unlink(path.c_str()) != 0) {
        PLOG(ERROR) << "can't delete " << name;
        return false;
    }
    return true;
}

// ASCII to UTF-16, with a terminating null
std::string Utf16(const std::string& text) {
    std::string out;
    for (char c : text) out.append({c, '\0'});
    return out.append(2, '\0');
}

std::string LittleEndian(uint64_t value, int bytes) {
    std::string out;
    for (int i = 0; i < bytes; i++) out += static_cast<char>(value >> (8 * i));
    return out;
}

// The 16 bytes of a UUID as UEFI stores them: the first three groups are little endian
std::string UuidBytes(const std::string& uuid) {
    std::string hex;
    for (char c : uuid) {
        if (c != '-') hex += c;
    }
    if (hex.size() != 32 || hex.find_first_not_of("0123456789abcdefABCDEF") != std::string::npos) return "";
    std::string out;
    for (int i : {3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15}) {
        out += static_cast<char>(std::stoi(hex.substr(2 * i, 2), nullptr, 16));
    }
    return out;
}

std::string BootName(int number) {
    char name[9];
    snprintf(name, sizeof(name), "Boot%04X", number);
    return name;
}

// An EFI_LOAD_OPTION: the partition and the file as device path nodes. Empty if the partition is unknown.
std::string BootOption(const char* title, const Partition& partition, const std::string& file) {
    const std::string uuid = UuidBytes(partition.uuid);
    if (uuid.empty() || partition.start == 0 || partition.size == 0) return "";
    const std::string name = Utf16(file);
    const std::string path = std::string("\x04\x01\x2a\x00", 4) + LittleEndian(partition.number, 4) +
                             LittleEndian(partition.start, 8) + LittleEndian(partition.size, 8) + uuid +
                             "\x02\x02" +                                             // GPT, UUID
                             "\x04\x04" + LittleEndian(name.size() + 4, 2) + name +  // file
                             std::string("\x7f\xff\x04\x00", 4);                     // end
    return LittleEndian(1, 4) + LittleEndian(path.size(), 2) + Utf16(title) + path;
}

int FreeBootNumber() {
    int number = 0;
    while (number < 0xffff && Exists(BootName(number), kGlobalGuid)) number++;
    return number;
}

// The numbers of the firmware's boot entries with this title
std::vector<int> BootNumbers(const char* title) {
    std::vector<int> numbers;
    if (!MountVariables()) return numbers;
    const std::string name = Utf16(title);
    std::error_code error;
    for (std::filesystem::directory_iterator it(kDir, error), end; !error && it != end;
         it.increment(error)) {
        const std::string file = it->path().filename();
        int number = 0;
        if (file.size() == 8 + 1 + strlen(kGlobalGuid) && sscanf(file.c_str(), "Boot%4X-", &number) == 1 &&
            file == BootName(number) + "-" + kGlobalGuid) {
            const std::string option = Read(BootName(number), kGlobalGuid);
            if (option.size() > 6 && option.compare(6, name.size(), name) == 0) numbers.push_back(number);
        }
    }
    return numbers;
}

// Where a boot entry is in BootOrder, a list of 2-byte numbers
size_t FindInOrder(const std::string& order, const std::string& number) {
    for (size_t i = 0; number.size() == 2 && i + 1 < order.size(); i += 2) {
        if (order.compare(i, 2, number) == 0) return i;
    }
    return std::string::npos;
}

}  // namespace

bool SetOneShot(const std::string& entry) {
    return Write("LoaderEntryOneShot", kLoaderGuid, Utf16(entry));
}

bool OneShotPending() {
    return Exists("LoaderEntryOneShot", kLoaderGuid);
}

bool ClearOneShot() {
    return Delete("LoaderEntryOneShot", kLoaderGuid);
}

std::string SelectedEntry() {
    const std::string value = Read("LoaderEntrySelected", kLoaderGuid);
    std::string entry;
    for (size_t i = 0; i + 1 < value.size() && value[i] != '\0'; i += 2) entry += value[i];
    return entry;
}

bool StartedThroughShim() {
    return Exists("MokListRT", kShimGuid);
}

bool StartedFromSignedFile() {
    return Exists("StubInfo", kLoaderGuid);
}

bool SecureBootOn() {
    return Read("SecureBoot", kGlobalGuid) == "\x01";
}

bool KeyEnrolled(const std::string& certificate) {
    // A list of certificates and hashes, each with a header
    return !certificate.empty() &&
           Read("MokListRT", kShimGuid).find(certificate) != std::string::npos;
}

bool SetBootNext(const Partition& partition, const std::string& file) {
    const std::string option = BootOption(kTrialName, partition, file);
    if (option.empty()) return false;
    RemoveBootNext();
    const int number = FreeBootNumber();
    return Write(BootName(number), kGlobalGuid, option) &&
           Write("BootNext", kGlobalGuid, LittleEndian(number, 2));
}

void RemoveBootNext() {
    for (int number : BootNumbers(kTrialName)) {
        if (Read("BootNext", kGlobalGuid) == LittleEndian(number, 2)) Delete("BootNext", kGlobalGuid);
        Delete(BootName(number), kGlobalGuid);
    }
}

bool SetPrevious(const Partition& partition, const std::string& file) {
    const std::string option = BootOption(kPreviousName, partition, file);
    if (option.empty()) return false;
    std::string order = Read("BootOrder", kGlobalGuid);
    const size_t current = FindInOrder(order, Read("BootCurrent", kGlobalGuid));
    if (current == std::string::npos) {
        // Anywhere else in the list, it could be started instead of the current boot loader
        LOG(WARNING) << "the firmware didn't start this system from its boot list";
        return false;
    }
    const std::vector<int> old = BootNumbers(kPreviousName);
    const int number = old.empty() ? FreeBootNumber() : old[0];
    if (Read(BootName(number), kGlobalGuid) != option && !Write(BootName(number), kGlobalGuid, option)) {
        return false;
    }
    const std::string bytes = LittleEndian(number, 2);
    if (FindInOrder(order, bytes) != std::string::npos) return true;
    order.insert(current + 2, bytes);
    return Write("BootOrder", kGlobalGuid, order);
}

bool StartedFromPrevious() {
    const std::string current = Read("BootCurrent", kGlobalGuid);
    for (int number : BootNumbers(kPreviousName)) {
        if (current == LittleEndian(number, 2)) return true;
    }
    return false;
}

}  // namespace loader
