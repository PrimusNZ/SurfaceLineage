// SurfaceLineage: load vendor_dlkm kernel modules (modules.load) and their GKI dependencies.
#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <modprobe/modprobe.h>
#include <tinyalsa/asoundlib.h>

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

// HDA codecs come up with the master output muted at volume 0 (on desktop Linux, alsactl/PipeWire
// unmute it). Unmute the playback outputs of every card at 100% (0 dB: these controls only
// attenuate) and leave the volume to Android. 80% on both Master and Speaker was ~-26 dB.
void UnmuteSoundCards() {
  for (int card = 0; card < 8; card++) {
    struct mixer* mixer = mixer_open(card);
    if (mixer == nullptr) continue;
    int changed = 0;
    for (const char* name : {"Master Playback Switch", "Speaker Playback Switch",
                             "Line Out Playback Switch", "Bass Speaker Playback Switch",
                             "Headphone Playback Switch", "PCM Playback Switch"}) {
      if (struct mixer_ctl* ctl = mixer_get_ctl_by_name(mixer, name)) {
        for (unsigned i = 0; i < mixer_ctl_get_num_values(ctl); i++) mixer_ctl_set_value(ctl, i, 1);
        changed++;
      }
    }
    for (const char* name : {"Master Playback Volume", "Speaker Playback Volume",
                             "Line Out Playback Volume", "Bass Speaker Playback Volume",
                             "Headphone Playback Volume", "PCM Playback Volume"}) {
      if (struct mixer_ctl* ctl = mixer_get_ctl_by_name(mixer, name)) {
        for (unsigned i = 0; i < mixer_ctl_get_num_values(ctl); i++) mixer_ctl_set_percent(ctl, i, 100);
        changed++;
      }
    }
    // Internal microphone capture: also off at volume 0 by default (silent recordings).
    if (struct mixer_ctl* ctl = mixer_get_ctl_by_name(mixer, "Capture Switch")) {
      for (unsigned i = 0; i < mixer_ctl_get_num_values(ctl); i++) mixer_ctl_set_value(ctl, i, 1);
      changed++;
    }
    if (struct mixer_ctl* ctl = mixer_get_ctl_by_name(mixer, "Capture Volume")) {
      for (unsigned i = 0; i < mixer_ctl_get_num_values(ctl); i++) mixer_ctl_set_percent(ctl, i, 70);
      changed++;
    }
    if (struct mixer_ctl* ctl = mixer_get_ctl_by_name(mixer, "Internal Mic Boost Volume")) {
      for (unsigned i = 0; i < mixer_ctl_get_num_values(ctl); i++) mixer_ctl_set_value(ctl, i, 1);
      changed++;
    }
    mixer_close(mixer);
    if (changed) LOG(INFO) << "sound card " << card << ": " << changed << " playback/capture controls set";
  }
}

}  // namespace

// The codec's controls only exist once the card is fully set up (after a rebind that can take a
// moment), so wait for them before setting them.
void WaitForCodecControls() {
  for (int i = 0; i < 50; i++) {
    struct mixer* mixer = mixer_open(0);
    bool ready = mixer && mixer_get_ctl_by_name(mixer, "Capture Switch");
    if (mixer) mixer_close(mixer);
    if (ready) return;
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
  }
  LOG(WARNING) << "sound card 0 controls not ready after 5 s";
}

int main(int argc, char** argv) {
  android::base::InitLogging(argv, android::base::KernelLogger);
  // "--mixer": only set the sound cards' playback/recording controls (run again once Android has
  // started, so nothing set during early boot is lost).
  if (argc > 1 && std::string(argv[1]) == "--mixer") {
    UnmuteSoundCards();
    return 0;
  }
  Modprobe m({"/vendor_dlkm/lib/modules"}, "modules.load");
  // Keep going when a module fails (missing hardware is normal on other Surface models and VMs).
  if (!m.LoadListedModules(false)) LOG(WARNING) << "some vendor modules failed to load";
  LOG(INFO) << "loaded " << m.GetModuleCount() << " vendor modules";
  RebindHdaControllers();
  WaitForCodecControls();
  UnmuteSoundCards();
  android::base::SetProperty("vendor.dlkm.modules.ready", "true");
  return 0;
}
