/*
 * SurfaceLineage: sensors backed by Linux IIO devices (the Surface HID sensor hub).
 *
 * Each sensor streams from its IIO device: the HAL turns on the device's buffer (its own
 * "<name>-devN" trigger, the scan elements it needs) and reads records from /dev/iio:deviceN as
 * the sensor hub sends them. Reading the sysfs *_raw files instead asks the hub for a value each
 * time, and the hub sometimes does not answer: the kernel then waits about 5 s and returns 0.
 * If the stream stops and a restart doesn't bring it back, the sensor reads *_raw (dropping
 * failed or slow reads) until streaming works again.
 *
 * Values are (raw + offset) * scale, with the scale and offset from sysfs. HID sensors report in
 * the Windows convention (gravity reads -1 g on z with the screen facing up); Android expects +g,
 * so by default every axis is negated. The mapping can be changed per device with
 * ro.vendor.sensors.<accel|gyro>.axes, e.g. "-x,-y,-z" (default) or "y,-x,-z".
 *
 * SPDX-License-Identifier: Apache-2.0
 */
#include "sensors-impl/IioSensors.h"

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <android-base/strings.h>
#include <android-base/unique_fd.h>
#include <utils/SystemClock.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/eventfd.h>
#include <unistd.h>

namespace aidl {
namespace android {
namespace hardware {
namespace sensors {

namespace {

using ::android::base::ReadFileToString;
using ::android::base::Trim;
using ::android::base::WriteStringToFile;

constexpr const char* kIioRoot = "/sys/bus/iio/devices";
// Restart the buffer when no record arrives for this long (and at least 10 sample periods):
// right after it is turned on the hub sometimes sends nothing until it is turned on again.
constexpr int64_t kMinStallNs = 1500LL * 1000 * 1000;
constexpr int kBufferLength = 32;

// Finds the IIO device whose "name" attribute matches; returns its sysfs directory or "".
// Devices are found by name: their numbers differ between models.
std::string FindIioDevice(const std::string& name) {
    std::unique_ptr<DIR, decltype(&closedir)> dir(opendir(kIioRoot), closedir);
    if (!dir) return "";
    while (dirent* e = readdir(dir.get())) {
        if (!::android::base::StartsWith(e->d_name, "iio:device")) continue;
        std::string path = std::string(kIioRoot) + "/" + e->d_name;
        std::string n;
        if (ReadFileToString(path + "/name", &n) && Trim(n) == name) return path;
    }
    return "";
}

bool ReadString(const std::string& file, std::string* out) {
    if (!ReadFileToString(file, out)) return false;
    *out = Trim(*out);
    return true;
}

bool ReadDouble(const std::string& file, double* out) {
    std::string s;
    if (!ReadString(file, &s)) return false;
    char* end = nullptr;
    *out = strtod(s.c_str(), &end);
    return end != s.c_str();
}

bool WriteSysfs(const std::string& file, const std::string& value) {
    if (WriteStringToFile(value, file)) return true;
    PLOG(WARNING) << "write " << value << " > " << file;
    return false;
}

// One element of a buffer record, from scan_elements/<name>_{index,type}.
struct ScanElement {
    std::string name;  // e.g. "in_accel_x", "in_illuminance", "in_timestamp"
    int index = -1;
    bool isBigEndian = false;
    bool isSigned = false;
    int realBits = 0;
    int storageBytes = 0;
    int shift = 0;
    int offset = 0;  // byte offset inside the record, filled by the layout
    double scale = 1.0;
    double valueOffset = 0.0;
};

// Parses an IIO type such as "le:s16/32>>0".
bool ParseType(const std::string& type, ScanElement* el) {
    char endian = 0, sign = 0;
    int real = 0, storage = 0, shift = 0;
    if (sscanf(type.c_str(), "%ce:%c%d/%d>>%d", &endian, &sign, &real, &storage, &shift) != 5) {
        return false;
    }
    if (storage % 8 != 0 || storage < 8 || storage > 64 || real < 1 || real > storage) return false;
    el->isBigEndian = endian == 'b';
    el->isSigned = sign == 's';
    el->realBits = real;
    el->storageBytes = storage / 8;
    el->shift = shift;
    return true;
}

// The value of one element in a record, before scale and offset.
int64_t ExtractRaw(const ScanElement& el, const uint8_t* record) {
    uint64_t v = 0;
    for (int i = 0; i < el.storageBytes; i++) {
        int byte = el.isBigEndian ? i : el.storageBytes - 1 - i;
        v = (v << 8) | record[el.offset + byte];
    }
    v >>= el.shift;
    if (el.realBits < 64) {
        uint64_t mask = (1ULL << el.realBits) - 1;
        v &= mask;
        if (el.isSigned && (v & (1ULL << (el.realBits - 1)))) v |= ~mask;
    }
    return static_cast<int64_t>(v);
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
        std::string p = Trim(parts[i]);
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

// A sensor that streams records from an IIO device's buffer on its own thread.
class IioStreamSensor : public Sensor {
  public:
    // channels: the scan elements whose values the sensor reports, in order, e.g.
    // {"in_accel_x", "in_accel_y", "in_accel_z"}; alternatives are separated by '|'
    // ("in_illuminance|in_intensity_both" takes the first one the device has).
    IioStreamSensor(ISensorsEventCallback* callback, std::string dev, std::string freqType,
                    std::vector<std::string> channels)
        : Sensor(callback, /*pollThread=*/false),
          mDev(std::move(dev)),
          mFreqType(std::move(freqType)),
          mWanted(std::move(channels)) {
        mWakeFd.reset(eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK));
    }

    ~IioStreamSensor() override { activate(false); }

    void batch(int64_t samplingPeriodNs) override {
        Sensor::batch(samplingPeriodNs);
        std::lock_guard<std::mutex> lock(mStreamMutex);
        if (mStreaming) SetSamplingFrequency();
    }

    void activate(bool enable) override {
        Sensor::activate(enable);
        std::lock_guard<std::mutex> lock(mStreamMutex);
        if (enable && !mStreaming) {
            mStreaming = StartBuffer();
            if (mStreaming) {
                mStopReader = false;
                mReader = std::thread([this] { ReadLoop(); });
            }
        } else if (!enable && mStreaming) {
            mStopReader = true;
            uint64_t one = 1;
            (void)write(mWakeFd.get(), &one, sizeof(one));
            if (mReader.joinable()) mReader.join();
            uint64_t drain;
            (void)read(mWakeFd.get(), &drain, sizeof(drain));
            StopBuffer();
            mStreaming = false;
        }
    }

  protected:
    // Unused: values arrive through OnRecord.
    void readEventPayload(EventPayload&) override {}

    // Turns one record's values (in the order of the wanted channels, scaled) into an event.
    // Returns false to send nothing.
    virtual bool MakePayload(const std::vector<double>& values, EventPayload& payload) = 0;

  private:
    bool SetupLayout() {
        mElements.clear();
        mUsed.clear();
        std::string scan = mDev + "/scan_elements";
        std::vector<std::string> enable;
        for (const std::string& want : mWanted) {
            bool found = false;
            for (const std::string& name : ::android::base::Split(want, "|")) {
                std::string type;
                if (!ReadString(scan + "/" + name + "_type", &type)) continue;
                enable.push_back(name);
                found = true;
                break;
            }
            if (!found) {
                LOG(ERROR) << mDev << ": no scan element " << want;
                return false;
            }
        }
        // The timestamp keeps the record layout the same on every model when it is there.
        std::string ts;
        if (ReadString(scan + "/in_timestamp_type", &ts)) enable.push_back("in_timestamp");

        // Turn every scan element off, then on only the ones we read.
        std::unique_ptr<DIR, decltype(&closedir)> dir(opendir(scan.c_str()), closedir);
        if (!dir) return false;
        while (dirent* e = readdir(dir.get())) {
            std::string f = e->d_name;
            if (::android::base::EndsWith(f, "_en")) WriteSysfs(scan + "/" + f, "0");
        }
        for (const std::string& name : enable) {
            ScanElement el;
            el.name = name;
            std::string type, index;
            if (!ReadString(scan + "/" + name + "_type", &type) || !ParseType(type, &el) ||
                !ReadString(scan + "/" + name + "_index", &index)) {
                LOG(ERROR) << mDev << ": cannot read scan element " << name;
                return false;
            }
            el.index = atoi(index.c_str());
            if (!WriteSysfs(scan + "/" + name + "_en", "1")) return false;
            ReadScaleOffset(&el);
            mElements.push_back(el);
        }
        // Record layout: elements in index order, each aligned to its own size, the record
        // padded to its largest element.
        std::vector<ScanElement*> order;
        for (auto& el : mElements) order.push_back(&el);
        std::sort(order.begin(), order.end(),
                  [](const ScanElement* a, const ScanElement* b) { return a->index < b->index; });
        int pos = 0, largest = 1;
        for (ScanElement* el : order) {
            pos = (pos + el->storageBytes - 1) / el->storageBytes * el->storageBytes;
            el->offset = pos;
            pos += el->storageBytes;
            largest = std::max(largest, el->storageBytes);
        }
        mRecordSize = (pos + largest - 1) / largest * largest;
        for (size_t i = 0; i < mWanted.size(); i++) mUsed.push_back(&mElements[i]);
        return mRecordSize > 0;
    }

    // Scale and offset: per channel (in_accel_x_scale), else per type (in_accel_scale).
    void ReadScaleOffset(ScanElement* el) {
        std::string base = mDev + "/" + el->name;
        std::string type = el->name;
        size_t last = type.rfind('_');
        if (last != std::string::npos && last > 3) type = type.substr(0, last);
        if (!ReadDouble(base + "_scale", &el->scale)) ReadDouble(mDev + "/" + type + "_scale", &el->scale);
        if (!ReadDouble(base + "_offset", &el->valueOffset)) {
            ReadDouble(mDev + "/" + type + "_offset", &el->valueOffset);
        }
    }

    void SetSamplingFrequency() {
        if (mSamplingPeriodNs <= 0) return;
        double hz = 1e9 / static_cast<double>(mSamplingPeriodNs);
        char buf[32];
        snprintf(buf, sizeof(buf), "%.3f", hz);
        std::string file = mDev + "/in_" + mFreqType + "_sampling_frequency";
        if (access(file.c_str(), F_OK) == 0) WriteSysfs(file, buf);
    }

    bool StartBuffer() {
        std::string trigger = mDev + "/trigger/current_trigger";
        std::string name, devNode = "/dev/" + ::android::base::Basename(mDev);
        ReadString(mDev + "/name", &name);
        WriteSysfs(mDev + "/buffer/enable", "0");
        if (!SetupLayout()) return false;
        // Each HID sensor has its own trigger, "<name>-devN"; usually already selected.
        std::string current;
        if (ReadString(trigger, &current) && current.empty()) {
            WriteSysfs(trigger, name + "-dev" + ::android::base::Basename(mDev).substr(10));
        }
        SetSamplingFrequency();
        WriteSysfs(mDev + "/buffer/length", std::to_string(kBufferLength));
        mFd.reset(open(devNode.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC));
        if (mFd.get() < 0) {
            PLOG(ERROR) << "open " << devNode;
            return false;
        }
        if (!WriteSysfs(mDev + "/buffer/enable", "1")) {
            mFd.reset();
            return false;
        }
        LOG(INFO) << mDev << ": streaming, record " << mRecordSize << " bytes";
        return true;
    }

    void StopBuffer() {
        WriteSysfs(mDev + "/buffer/enable", "0");
        mFd.reset();
    }

    void RestartBuffer() {
        WriteSysfs(mDev + "/buffer/enable", "0");
        WriteSysfs(mDev + "/buffer/enable", "1");
    }

    // Reads every used channel from sysfs (*_raw) while the buffer is off. A read that fails or
    // is slow (the hub not answering: the kernel waits about 5 s and then returns 0) gives false.
    bool ReadRawValues(std::vector<double>* values) {
        values->clear();
        auto start = std::chrono::steady_clock::now();
        for (const ScanElement* el : mUsed) {
            double raw;
            if (!ReadDouble(mDev + "/" + el->name + "_raw", &raw)) return false;
            values->push_back((raw + el->valueOffset) * el->scale);
        }
        return std::chrono::steady_clock::now() - start < std::chrono::seconds(1);
    }

    // Streams from the buffer. If no record arrives for a while, the buffer is restarted once;
    // if that brings nothing either (seen on the Surface Pro 4 after a sleep), the sensor falls
    // back to asking the hub for each reading, and tries streaming again every 10 s.
    void ReadLoop() {
        std::vector<uint8_t> buf(mRecordSize * kBufferLength);
        int64_t lastRecord = ::android::elapsedRealtimeNano();
        bool restarted = false;
        bool polling = false;
        int64_t nextStreamTry = 0;
        int fallbacks = 0;
        while (!mStopReader) {
            int64_t period = std::max<int64_t>(mSamplingPeriodNs, 100LL * 1000 * 1000);
            int timeoutMs = polling ? static_cast<int>(period / 1000000) : 500;
            // While polling, only the wake-up fd is watched (poll skips a negative fd), and the
            // timeout paces the readings.
            pollfd fds[2] = {{polling ? -1 : mFd.get(), POLLIN, 0}, {mWakeFd.get(), POLLIN, 0}};
            int r = poll(fds, 2, timeoutMs);
            if (mStopReader) break;
            int64_t now = ::android::elapsedRealtimeNano();

            if (polling) {
                if (now >= nextStreamTry) {
                    // Try streaming again: back to streaming as soon as a record arrives.
                    WriteSysfs(mDev + "/buffer/enable", "1");
                    pollfd f = {mFd.get(), POLLIN, 0};
                    if (poll(&f, 1, 1500) > 0 && (f.revents & POLLIN)) {
                        LOG(INFO) << mDev << ": streaming again";
                        polling = false;
                        restarted = false;
                        lastRecord = ::android::elapsedRealtimeNano();
                        continue;
                    }
                    WriteSysfs(mDev + "/buffer/enable", "0");
                    nextStreamTry = ::android::elapsedRealtimeNano() + 10LL * 1000 * 1000 * 1000;
                }
                std::vector<double> values;
                if (ReadRawValues(&values)) Post(values, ::android::elapsedRealtimeNano());
                continue;
            }

            if (r > 0 && (fds[0].revents & POLLIN)) {
                ssize_t n = read(mFd.get(), buf.data(), buf.size());
                if (n > 0) {
                    lastRecord = now;
                    restarted = false;
                    for (ssize_t off = 0; off + mRecordSize <= n; off += mRecordSize) {
                        OnRecord(buf.data() + off, now);
                    }
                }
                continue;
            }
            int64_t stall = std::max(kMinStallNs, 10 * mSamplingPeriodNs);
            if (now - lastRecord <= stall) continue;
            if (!restarted) {
                LOG(WARNING) << mDev << ": no readings for " << (now - lastRecord) / 1000000
                             << " ms, restarting the buffer";
                RestartBuffer();
                restarted = true;
                lastRecord = now;
                continue;
            }
            if (fallbacks++ < 5 || fallbacks % 100 == 0) {
                LOG(WARNING) << mDev << ": still no readings, reading the sensor directly";
            }
            WriteSysfs(mDev + "/buffer/enable", "0");
            // Drop anything left in the buffer.
            while (read(mFd.get(), buf.data(), buf.size()) > 0) {}
            polling = true;
            nextStreamTry = now + 10LL * 1000 * 1000 * 1000;
        }
    }

    void OnRecord(const uint8_t* record, int64_t timestamp) {
        std::vector<double> values;
        for (const ScanElement* el : mUsed) {
            values.push_back((static_cast<double>(ExtractRaw(*el, record)) + el->valueOffset) *
                             el->scale);
        }
        Post(values, timestamp);
    }

    void Post(const std::vector<double>& values, int64_t timestamp) {
        if (mMode != OperationMode::NORMAL) return;
        Event ev;
        ev.sensorHandle = mSensorInfo.sensorHandle;
        ev.sensorType = mSensorInfo.type;
        ev.timestamp = timestamp;
        if (!MakePayload(values, ev.payload)) return;
        mCallback->postEvents(std::vector<Event>{ev}, isWakeUpSensor());
    }

    const std::string mDev;
    const std::string mFreqType;  // "accel" for in_accel_sampling_frequency
    const std::vector<std::string> mWanted;

    std::mutex mStreamMutex;
    bool mStreaming = false;
    std::atomic_bool mStopReader{false};
    std::thread mReader;
    ::android::base::unique_fd mFd;
    ::android::base::unique_fd mWakeFd;

    std::vector<ScanElement> mElements;  // wanted channels first, then the timestamp
    std::vector<const ScanElement*> mUsed;
    int mRecordSize = 0;
};

class IioVec3Sensor : public IioStreamSensor {
  public:
    IioVec3Sensor(ISensorsEventCallback* callback, std::string dev, const std::string& channel,
                  const std::string& axisProp)
        : IioStreamSensor(callback, std::move(dev), channel,
                          {"in_" + channel + "_x", "in_" + channel + "_y", "in_" + channel + "_z"}),
          mMap(ParseAxisMap(axisProp)) {}

  protected:
    bool MakePayload(const std::vector<double>& raw, EventPayload& payload) override {
        EventPayload::Vec3 v = {
                .x = mMap.sign[0] * static_cast<float>(raw[mMap.index[0]]),
                .y = mMap.sign[1] * static_cast<float>(raw[mMap.index[1]]),
                .z = mMap.sign[2] * static_cast<float>(raw[mMap.index[2]]),
                .status = SensorStatus::ACCURACY_HIGH,
        };
        payload.set<EventPayload::Tag::vec3>(v);
        return true;
    }

  private:
    AxisMap mMap;
};

// On-change: sends a reading only when the light level changes.
class IioLightSensor : public IioStreamSensor {
  public:
    IioLightSensor(ISensorsEventCallback* callback, std::string dev)
        : IioStreamSensor(callback, std::move(dev), "illuminance",
                          {"in_illuminance|in_intensity_both"}) {}

    void activate(bool enable) override {
        mHaveLast = false;
        IioStreamSensor::activate(enable);
    }

  protected:
    bool MakePayload(const std::vector<double>& values, EventPayload& payload) override {
        float lux = static_cast<float>(values[0]);
        if (mHaveLast && lux == mLast) return false;
        mLast = lux;
        mHaveLast = true;
        payload.set<EventPayload::Tag::scalar>(lux);
        return true;
    }

  private:
    std::atomic_bool mHaveLast{false};
    float mLast = 0;
};

void FillCommon(Sensor::SensorInfo& info, int32_t handle, const char* name) {
    info.sensorHandle = handle;
    info.name = name;
    info.vendor = "SurfaceLineage (HID sensor hub)";
    info.version = 2;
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
            auto s = std::make_shared<IioVec3Sensor>(callback, dev, "accel",
                                                     "ro.vendor.sensors.accel.axes");
            SensorInfo& i = const_cast<SensorInfo&>(s->getSensorInfo());
            FillCommon(i, handle, "Accelerometer");
            i.type = SensorType::ACCELEROMETER;
            i.maxRange = 78.4f;  // +/- 8 g
            i.resolution = 0.0098f;
            i.minDelayUs = 15 * 1000;  // the hub streams at up to about 66 Hz
            i.flags = 0;
            LOG(INFO) << "accelerometer: " << dev;
            return s;
        }
        case IioSensorKind::kGyroscope: {
            std::string dev = FindIioDevice("gyro_3d");
            if (dev.empty()) return nullptr;
            auto s = std::make_shared<IioVec3Sensor>(callback, dev, "anglvel",
                                                     "ro.vendor.sensors.gyro.axes");
            SensorInfo& i = const_cast<SensorInfo&>(s->getSensorInfo());
            FillCommon(i, handle, "Gyroscope");
            i.type = SensorType::GYROSCOPE;
            i.maxRange = 34.9f;  // rad/s (2000 deg/s)
            i.resolution = 0.0017f;
            i.minDelayUs = 15 * 1000;
            i.flags = 0;
            LOG(INFO) << "gyroscope: " << dev;
            return s;
        }
        case IioSensorKind::kLight: {
            std::string dev = FindIioDevice("als");
            if (dev.empty()) return nullptr;
            auto s = std::make_shared<IioLightSensor>(callback, dev);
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
