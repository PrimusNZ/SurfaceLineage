/*
 * SurfaceLineage: sensors backed by Linux IIO devices (the Surface HID sensor hub:
 * hid-sensor-accel-3d, hid-sensor-gyro-3d, hid-sensor-als), streamed from each device's IIO buffer.
 * SPDX-License-Identifier: Apache-2.0
 */
#pragma once

#include <memory>
#include <string>

#include "Sensor.h"

namespace aidl {
namespace android {
namespace hardware {
namespace sensors {

enum class IioSensorKind { kAccelerometer, kGyroscope, kLight };

// Returns nullptr when the device has no IIO device for this sensor.
std::shared_ptr<Sensor> CreateIioSensor(IioSensorKind kind, int32_t handle,
                                        ISensorsEventCallback* callback);

}  // namespace sensors
}  // namespace hardware
}  // namespace android
}  // namespace aidl
