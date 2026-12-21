/*
 * SurfaceLineage: sensors backed by Linux IIO devices (the Surface HID sensor hub).
 *
 * Each sensor polls its IIO device's sysfs channels (in_<chan>_raw * in_<chan>_scale + offset) at the
 * requested rate. HID sensors report in the Windows convention (gravity reads -1 g on z with the
 * screen facing up); Android expects +g, so by default every axis is negated. The mapping can be
 * changed per device with ro.vendor.sensors.<accel|gyro>.axes, e.g. "-x,-y,-z" (default) or "y,-x,-z".
 *
 * SPDX-License-Identifier: Apache-2.0
 */
#include "sensors-impl/IioSensors.h"

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <android-base/strings.h>

#include <array>
#include <cmath>
#include <dirent.h>

namespace aidl {
namespace android {
namespace hardware {
namespace sensors {

namespace {

constexpr const char* kIioRoot = "/sys/bus/iio/devices";

// Finds the IIO device whose "name" attribute matches; returns its sysfs directory or "".
std::string FindIioDevice(const std::string& name) {
    std::unique_ptr<DIR, decltype(&closedir)> dir(opendir(kIioRoot), closedir);
    if (!dir) return "";
    while (dirent* e = readdir(dir.get())) {
        if (!::android::base::StartsWith(e->d_name, "iio:device")) continue;
        std::string path = std::string(kIioRoot) + "/" + e->d_name;
        std::string n;
        if (::android::base::ReadFileToString(path + "/name", &n) &&
            ::android::base::Trim(n) == name) {
            return path;
        }
    }
    return "";
}

bool ReadDouble(const std::string& file, double* out) {
    std::string s;
    if (!::android::base::ReadFileToString(file, &s)) return false;
    char* end = nullptr;
    s = ::android::base::Trim(s);
    *out = strtod(s.c_str(), &end);
    return end != s.c_str();
}

// Reads one channel in physical units: (raw + offset) * scale. Scale/offset fall back to the
// channel-type-wide attributes (in_accel_scale) when there are no per-axis ones.
bool ReadChannel(const std::string& dev, const std::string& type, const std::string& axis,
                 double* out) {
    std::string base = dev + "/in_" + type + (axis.empty() ? "" : "_" + axis);
    double raw;
    if (!ReadDouble(base + "_raw", &raw)) return false;
    double scale = 1.0, offset = 0.0;
    if (!ReadDouble(base + "_scale", &scale)) ReadDouble(dev + "/in_" + type + "_scale", &scale);
    if (!ReadDouble(base + "_offset", &offset)) ReadDouble(dev + "/in_" + type + "_offset", &offset);
    *out = (raw + offset) * scale;
    return true;
}

struct AxisMap {
    std::array<int, 3> index{0, 1, 2};
    std::array<float, 3> sign{-1.f, -1.f, -1.f};
};

AxisMap ParseAxisMap(const std::string& prop) {
    AxisMap m;
    std::string v = ::android::base::GetProperty(prop, "-x,-y,-z");
    auto parts = ::android::base::Split(v, ",");
    if (parts.size() != 3) return m;
    for (int i = 0; i < 3; i++) {
        std::string p = ::android::base::Trim(parts[i]);
        float sign = 1.f;
        if (!p.empty() && p[0] == '-') { sign = -1.f; p = p.substr(1); }
        if (p == "x") m.index[i] = 0;
        else if (p == "y") m.index[i] = 1;
        else if (p == "z") m.index[i] = 2;
        else return AxisMap{};
        m.sign[i] = sign;
    }
    return m;
}

class IioVec3Sensor : public Sensor {
  public:
    IioVec3Sensor(int32_t handle, ISensorsEventCallback* callback, std::string dev,
                  std::string channel, const std::string& axisProp)
        : Sensor(callback), mDev(std::move(dev)), mChannel(std::move(channel)),
          mMap(ParseAxisMap(axisProp)) {}

  protected:
    void readEventPayload(EventPayload& payload) override {
        static const char* kAxes[3] = {"x", "y", "z"};
        double raw[3] = {0, 0, 0};
        bool ok = true;
        for (int i = 0; i < 3; i++) ok &= ReadChannel(mDev, mChannel, kAxes[i], &raw[i]);
        EventPayload::Vec3 v = {
                .x = mMap.sign[0] * static_cast<float>(raw[mMap.index[0]]),
                .y = mMap.sign[1] * static_cast<float>(raw[mMap.index[1]]),
                .z = mMap.sign[2] * static_cast<float>(raw[mMap.index[2]]),
                .status = ok ? SensorStatus::ACCURACY_HIGH : SensorStatus::UNRELIABLE,
        };
        payload.set<EventPayload::Tag::vec3>(v);
    }

    std::string mDev;
    std::string mChannel;
    AxisMap mMap;
};

class IioLightSensor : public OnChangeSensor {
  public:
    IioLightSensor(int32_t handle, ISensorsEventCallback* callback, std::string dev)
        : OnChangeSensor(callback), mDev(std::move(dev)) {}

  protected:
    void readEventPayload(EventPayload& payload) override {
        double lux = 0;
        if (!ReadChannel(mDev, "illuminance", "", &lux)) ReadChannel(mDev, "intensity", "both", &lux);
        payload.set<EventPayload::Tag::scalar>(static_cast<float>(lux));
    }

    std::string mDev;
};

void FillCommon(Sensor::SensorInfo& info, int32_t handle, const char* name) {
    info.sensorHandle = handle;
    info.name = name;
    info.vendor = "SurfaceLineage (HID sensor hub)";
    info.version = 1;
    info.typeAsString = "";
    info.power = 0.5f;  // mA, nominal
    info.maxDelayUs = 1000 * 1000;
    info.fifoReservedEventCount = 0;
    info.fifoMaxEventCount = 0;
    info.requiredPermission = "";
}

}  // namespace

std::shared_ptr<Sensor> CreateIioSensor(IioSensorKind kind, int32_t handle,
                                        ISensorsEventCallback* callback) {
    using SensorType = Sensor::SensorType;
    using SensorInfo = Sensor::SensorInfo;
    switch (kind) {
        case IioSensorKind::kAccelerometer: {
            std::string dev = FindIioDevice("accel_3d");
            if (dev.empty()) return nullptr;
            auto s = std::make_shared<IioVec3Sensor>(handle, callback, dev, "accel",
                                                     "ro.vendor.sensors.accel.axes");
            SensorInfo& i = const_cast<SensorInfo&>(s->getSensorInfo());
            FillCommon(i, handle, "Accelerometer");
            i.type = SensorType::ACCELEROMETER;
            i.maxRange = 78.4f;  // +/- 8 g
            i.resolution = 0.0098f;
            i.minDelayUs = 20 * 1000;
            i.flags = 0;
            LOG(INFO) << "accelerometer: " << dev;
            return s;
        }
        case IioSensorKind::kGyroscope: {
            std::string dev = FindIioDevice("gyro_3d");
            if (dev.empty()) return nullptr;
            auto s = std::make_shared<IioVec3Sensor>(handle, callback, dev, "anglvel",
                                                     "ro.vendor.sensors.gyro.axes");
            SensorInfo& i = const_cast<SensorInfo&>(s->getSensorInfo());
            FillCommon(i, handle, "Gyroscope");
            i.type = SensorType::GYROSCOPE;
            i.maxRange = 34.9f;  // rad/s (2000 deg/s)
            i.resolution = 0.0017f;
            i.minDelayUs = 20 * 1000;
            i.flags = 0;
            LOG(INFO) << "gyroscope: " << dev;
            return s;
        }
        case IioSensorKind::kLight: {
            std::string dev = FindIioDevice("als");
            if (dev.empty()) return nullptr;
            auto s = std::make_shared<IioLightSensor>(handle, callback, dev);
            SensorInfo& i = const_cast<SensorInfo&>(s->getSensorInfo());
            FillCommon(i, handle, "Ambient light");
            i.type = SensorType::LIGHT;
            i.maxRange = 43000.0f;
            i.resolution = 1.0f;
            i.minDelayUs = 200 * 1000;
            i.flags = static_cast<uint32_t>(SensorInfo::SENSOR_FLAG_BITS_ON_CHANGE_MODE);
            LOG(INFO) << "light: " << dev;
            return s;
        }
    }
    return nullptr;
}

}  // namespace sensors
}  // namespace hardware
}  // namespace android
}  // namespace aidl
