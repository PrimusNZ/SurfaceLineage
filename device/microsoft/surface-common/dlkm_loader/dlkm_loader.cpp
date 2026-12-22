// SurfaceLineage: load vendor_dlkm kernel modules (modules.load) and their GKI dependencies.
#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <modprobe/modprobe.h>

#include <dirent.h>
#include <unistd.h>

#include <chrono>
#include <memory>
#include <string>
#include <thread>
#include <vector>

namespace {

constexpr const char* kHdaDriver = "/sys/bus/pci/drivers/snd_hda_intel";

// PCI addresses bound to snd_hda_intel that have no ALSA card (sound/cardN).
std::vector<std::string> HdaControllersWithoutCard() {
  std::vector<std::string> out;
  std::unique_ptr<DIR, decltype(&closedir)> d(opendir(kHdaDriver), closedir);
  if (!d) return out;
  while (dirent* e = readdir(d.get())) {
    std::string name = e->d_name;
    if (name.rfind("0000:", 0) != 0) continue;
    std::string sound = std::string(kHdaDriver) + "/" + name + "/sound";
    bool has_card = false;
    if (std::unique_ptr<DIR, decltype(&closedir)> s(opendir(sound.c_str()), closedir); s) {
      while (dirent* c = readdir(s.get())) {
        if (std::string(c->d_name).rfind("card", 0) == 0) has_card = true;
      }
    }
    if (!has_card) out.push_back(name);
  }
  return out;
}

// ueventd loads snd-hda-intel by PCI modalias before the codec drivers are loaded from
// modules.load; the kernel cannot request_module() them (no modprobe on Android), so codec setup
// fails ("Cannot probe codecs") and is not retried. Rebind those controllers now that every codec
// driver is loaded, and wait briefly for their cards so the audio HAL sees them.
void RebindHdaControllers() {
  auto missing = HdaControllersWithoutCard();
  for (const auto& addr : missing) {
    LOG(INFO) << "rebinding HDA controller " << addr << " (no sound card)";
    android::base::WriteStringToFile(addr, std::string(kHdaDriver) + "/unbind");
    android::base::WriteStringToFile(addr, std::string(kHdaDriver) + "/bind");
  }
  for (int i = 0; i < 50 && !missing.empty(); i++) {
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
    missing = HdaControllersWithoutCard();
  }
  for (const auto& addr : missing) LOG(WARNING) << "HDA controller " << addr << " still has no card";
}

}  // namespace

int main(int, char** argv) {
  android::base::InitLogging(argv, android::base::KernelLogger);
  Modprobe m({"/vendor_dlkm/lib/modules"}, "modules.load");
  // Keep going when a module fails (missing hardware is normal on other Surface models and VMs).
  if (!m.LoadListedModules(false)) LOG(WARNING) << "some vendor modules failed to load";
  LOG(INFO) << "loaded " << m.GetModuleCount() << " vendor modules";
  RebindHdaControllers();
  android::base::SetProperty("vendor.dlkm.modules.ready", "true");
  return 0;
}
