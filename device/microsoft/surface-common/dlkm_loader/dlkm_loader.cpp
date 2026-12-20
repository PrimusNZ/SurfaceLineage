// SurfaceLineage: load vendor_dlkm kernel modules (modules.load) and their GKI dependencies.
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <modprobe/modprobe.h>

int main(int, char** argv) {
  android::base::InitLogging(argv, android::base::KernelLogger);
  Modprobe m({"/vendor_dlkm/lib/modules"}, "modules.load");
  // Keep going when a module fails (missing hardware is normal on other Surface models and VMs).
  if (!m.LoadListedModules(false)) LOG(WARNING) << "some vendor modules failed to load";
  LOG(INFO) << "loaded " << m.GetModuleCount() << " vendor modules";
  android::base::SetProperty("vendor.dlkm.modules.ready", "true");
  return 0;
}
