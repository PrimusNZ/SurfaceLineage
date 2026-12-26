// SPDX-License-Identifier: GPL-2.0-or-later
// Sends iptsd's messages to logcat: init discards what a service prints.

#include <spdlog/sinks/android_sink.h>
#include <spdlog/spdlog.h>

namespace {

[[maybe_unused]] const bool g_logcat = [] {
	spdlog::set_default_logger(spdlog::android_logger_mt("iptsd", "iptsd"));
	return true;
}();

} // namespace
