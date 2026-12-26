// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Runs iptsd on every Intel touch device (IPTS or ITHC), as udev and systemd do on Linux.
 *
 * The kernel drivers only pass on raw touch data, on a hidraw node that can appear late in the boot
 * and come back under a new name. This service watches /dev, starts one iptsd for each touch node, stops
 * it when the node goes away and starts it again if it exits. On a tablet with another kind of touch
 * screen (Surface Pro 3) it finds nothing and sleeps.
 *
 * It also restarts a sensor that has gone quiet: some stop after they have been idle for a long time.
 * When the display turns on, this service sets the mode that the sensor is already in, and the kernel
 * driver restarts the sensor if it sent nothing for five minutes.
 */

#include <apps/check-device/check.hpp>
#include <core/linux/device/hidraw.hpp>
#include <ipts/device.hpp>

#include <spdlog/spdlog.h>

#include <poll.h>
#include <sys/inotify.h>
#include <sys/prctl.h>
#include <sys/signalfd.h>
#include <sys/wait.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <filesystem>
#include <fstream>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <system_error>

namespace {

using Clock = std::chrono::steady_clock;
using std::chrono::seconds;

constexpr const char *IPTSD = "/vendor/bin/iptsd";
constexpr const char *BACKLIGHTS = "/sys/class/backlight";
constexpr seconds MIN_DELAY {1};
constexpr seconds MAX_DELAY {30};
constexpr int BACKLIGHT_RETRY = 10000; // milliseconds

struct Touch {
	pid_t pid = 0; // 0: not running
	bool gone = false; // the node was removed; forget it once iptsd has exited
	Clock::time_point started {};
	Clock::time_point retry {};
	seconds delay = MIN_DELAY;
};

// The touch nodes, by name ("hidraw0").
std::map<std::string, Touch> g_touch {};

// The display's bl_power file, and its inotify watch. The display HAL writes it to turn the backlight on
// (0) and off (4).
std::string g_backlight {};
int g_backlight_watch = -1;

void start(const std::string &name, Touch &touch)
{
	const std::string path = "/dev/" + name;
	const pid_t parent = getpid();
	const pid_t pid = fork();

	if (pid == 0) {
		sigset_t none;
		sigemptyset(&none);
		sigprocmask(SIG_SETMASK, &none, nullptr);

		// Never leave an iptsd behind that this service doesn't know about.
		prctl(PR_SET_PDEATHSIG, SIGTERM);
		if (getppid() != parent)
			_exit(EXIT_FAILURE);

		execl(IPTSD, IPTSD, path.c_str(), nullptr);
		_exit(127);
	}

	touch.started = Clock::now();

	if (pid < 0) {
		spdlog::error("Could not start iptsd: {}", std::strerror(errno));
		touch.retry = touch.started + touch.delay;
		return;
	}

	touch.pid = pid;
	spdlog::info("Started iptsd on {}", path);
}

bool is_touch(const std::string &path)
{
	// ueventd creates the node first and then hands it to the system user; that is another event.
	if (access(path.c_str(), R_OK | W_OK) != 0)
		return false;

	try {
		iptsd::apps::check::check(path, std::nullopt);
		return true;
	} catch (const std::exception & /* unused */) {
		return false; // some other HID device
	}
}

void scan()
{
	std::error_code err {};

	for (const auto &entry : std::filesystem::directory_iterator("/dev", err)) {
		const std::string name = entry.path().filename();

		if (name.rfind("hidraw", 0) != 0 || g_touch.count(name) != 0)
			continue;

		if (is_touch(entry.path()))
			start(name, g_touch[name]);
	}
}

// The graphics driver can load after this service has started, so this is tried until it works.
void watch_backlight(const int fd)
{
	std::error_code err {};

	for (const auto &entry : std::filesystem::directory_iterator(BACKLIGHTS, err)) {
		const std::string path = entry.path() / "bl_power";

		g_backlight_watch = inotify_add_watch(fd, path.c_str(), IN_CLOSE_WRITE);
		if (g_backlight_watch < 0)
			continue;

		g_backlight = path;
		return;
	}
}

bool is_display_on()
{
	int power = -1;
	std::ifstream {g_backlight} >> power;
	return power == 0;
}

// Restarts the sensors that have been quiet. The driver decides that; for the others this does nothing.
void wake_sensors()
{
	for (const auto &[name, touch] : g_touch) {
		if (touch.pid == 0 || touch.gone)
			continue;

		try {
			const auto device = std::make_shared<iptsd::core::linux::device::Hidraw>("/dev/" + name);
			const iptsd::ipts::Device ipts {device};
			ipts.set_mode(iptsd::ipts::Device::Mode::Multitouch);
		} catch (const std::exception &e) {
			spdlog::warn("Could not check /dev/{} after the display turned on: {}", name, e.what());
		}
	}
}

void remove(const std::string &name)
{
	const auto it = g_touch.find(name);
	if (it == g_touch.end())
		return;

	spdlog::info("/dev/{} was removed", name);

	if (it->second.pid == 0) {
		g_touch.erase(it);
		return;
	}

	it->second.gone = true;
	kill(it->second.pid, SIGTERM);
}

void reap()
{
	int status = 0;

	for (pid_t pid = waitpid(-1, &status, WNOHANG); pid > 0; pid = waitpid(-1, &status, WNOHANG)) {
		const auto it = std::find_if(g_touch.begin(), g_touch.end(), [&](const auto &t) {
			return t.second.pid == pid;
		});

		if (it == g_touch.end())
			continue;

		if (it->second.gone) {
			g_touch.erase(it);
			continue;
		}

		Touch &touch = it->second;
		const auto now = Clock::now();

		// Wait longer each time it fails quickly, so a broken touch screen doesn't cost battery.
		if (now - touch.started > MAX_DELAY)
			touch.delay = MIN_DELAY;

		spdlog::warn("iptsd on /dev/{} exited (status {:#x}), starting it again in {} s",
		             it->first,
		             status,
		             touch.delay.count());

		touch.pid = 0;
		touch.retry = now + touch.delay;
		touch.delay = std::min(touch.delay * 2, MAX_DELAY);
	}
}

// Starts what is due. Returns how long poll() may wait, in milliseconds (-1: until something happens).
int start_due()
{
	std::optional<Clock::time_point> next {};

	for (auto &[name, touch] : g_touch) {
		if (touch.pid == 0 && touch.retry <= Clock::now())
			start(name, touch);

		if (touch.pid == 0)
			next = next.has_value() ? std::min(*next, touch.retry) : touch.retry;
	}

	if (!next.has_value())
		return -1;

	const auto wait = std::chrono::ceil<std::chrono::milliseconds>(*next - Clock::now());
	return std::max(0, static_cast<int>(wait.count()));
}

// Returns true if the display was turned on or off.
bool read_changes(const int fd)
{
	bool display_changed = false;
	alignas(inotify_event) char buffer[4096];

	for (ssize_t size = read(fd, buffer, sizeof(buffer)); size > 0;
	     size = read(fd, buffer, sizeof(buffer))) {
		for (const char *p = buffer; p < buffer + size;) {
			const auto *event = reinterpret_cast<const inotify_event *>(p);

			if (event->wd == g_backlight_watch) {
				if ((event->mask & IN_IGNORED) != 0)
					g_backlight_watch = -1; // the graphics driver was unloaded
				else
					display_changed = true;
			} else if (event->len > 0 && (event->mask & IN_DELETE) != 0) {
				remove(event->name);
			}

			p += sizeof(inotify_event) + event->len;
		}
	}

	return display_changed;
}

} // namespace

int main()
{
	sigset_t signals;
	sigemptyset(&signals);
	sigaddset(&signals, SIGCHLD);
	sigaddset(&signals, SIGTERM);
	sigprocmask(SIG_BLOCK, &signals, nullptr);

	const int signal_fd = signalfd(-1, &signals, SFD_CLOEXEC | SFD_NONBLOCK);
	const int dev_fd = inotify_init1(IN_CLOEXEC | IN_NONBLOCK);

	if (signal_fd < 0 || dev_fd < 0 ||
	    inotify_add_watch(dev_fd, "/dev", IN_CREATE | IN_ATTRIB | IN_DELETE) < 0) {
		spdlog::error("Could not watch /dev: {}", std::strerror(errno));
		return EXIT_FAILURE;
	}

	while (true) {
		scan();

		if (g_backlight_watch < 0 && !g_touch.empty())
			watch_backlight(dev_fd);

		int wait = start_due();
		if (g_backlight_watch < 0 && !g_touch.empty())
			wait = wait < 0 ? BACKLIGHT_RETRY : std::min(wait, BACKLIGHT_RETRY);

		pollfd fds[] = {{signal_fd, POLLIN, 0}, {dev_fd, POLLIN, 0}};
		if (poll(fds, 2, wait) < 0 && errno != EINTR) {
			spdlog::error("Could not wait for changes: {}", std::strerror(errno));
			return EXIT_FAILURE;
		}

		signalfd_siginfo info {};
		while (read(signal_fd, &info, sizeof(info)) == sizeof(info)) {
			// The iptsd processes get SIGTERM when this one exits (PR_SET_PDEATHSIG).
			if (info.ssi_signo == SIGTERM)
				return EXIT_SUCCESS;
		}

		// Removals first: a node can come back under the same name.
		const bool display_changed = read_changes(dev_fd);
		reap();

		if (display_changed && is_display_on())
			wake_sensors();
	}
}
