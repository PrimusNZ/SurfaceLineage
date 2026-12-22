/*
 * SurfaceLineage: minimal gralloc0 module for Mesa's fallback u_gralloc.
 *
 * Mesa (built with the NDK, so without the IMapper backend) gets the plane layout of YUV
 * (video) buffers only from a gralloc0 module's lock_ycbcr(), called with no CPU usage so the
 * returned pointers are plane offsets. AOSP's gralloc.default has no lock_ycbcr, so video frames
 * could not be imported and SurfaceFlinger aborted. Buffers come from minigbm, whose native
 * handle already carries per-plane offsets and strides; this module reports them. It maps
 * nothing and allocates nothing. Its name is deliberately not "CrOS Gralloc", so Mesa keeps
 * using the fallback path for everything else.
 *
 * SPDX-License-Identifier: Apache-2.0
 */
#include <errno.h>
#include <stdint.h>
#include <string.h>

#include <hardware/gralloc.h>
#include <log/log.h>

#include "cros_gralloc_handle.h"

namespace {

constexpr uint32_t kCrosGrallocMagic = 0xABCDDCBA;

constexpr uint32_t Fourcc(char a, char b, char c, char d) {
    return uint32_t(a) | (uint32_t(b) << 8) | (uint32_t(c) << 16) | (uint32_t(d) << 24);
}
constexpr uint32_t kYVU420 = Fourcc('Y', 'V', '1', '2');
constexpr uint32_t kYUV420 = Fourcc('Y', 'U', '1', '2');
constexpr uint32_t kNV12 = Fourcc('N', 'V', '1', '2');
constexpr uint32_t kNV21 = Fourcc('N', 'V', '2', '1');
constexpr uint32_t kYVU420Android = Fourcc('9', '9', '9', '7');  // minigbm's HAL YV12

const cros_gralloc_handle* ToCros(buffer_handle_t handle) {
    if (handle == nullptr) return nullptr;
    // fds + ints together make up the whole cros_gralloc_handle after native_handle_t.
    constexpr int kIntsNeeded = (sizeof(cros_gralloc_handle) - sizeof(native_handle_t)) / sizeof(int);
    if (handle->numFds + handle->numInts < kIntsNeeded) return nullptr;
    auto* h = reinterpret_cast<const cros_gralloc_handle*>(handle);
    return h->magic == kCrosGrallocMagic ? h : nullptr;
}

void* Off(uint32_t offset) { return reinterpret_cast<void*>(uintptr_t(offset)); }

int LockYCbCr(const gralloc_module_t*, buffer_handle_t handle, int usage, int, int, int, int,
              android_ycbcr* ycbcr) {
    // Offsets only: CPU access would need a mapping this module doesn't do.
    if (usage & (GRALLOC_USAGE_SW_READ_MASK | GRALLOC_USAGE_SW_WRITE_MASK)) return -EINVAL;
    const cros_gralloc_handle* h = ToCros(handle);
    if (h == nullptr || ycbcr == nullptr) return -EINVAL;
    memset(ycbcr, 0, sizeof(*ycbcr));
    switch (h->format) {
        case kYVU420:
        case kYVU420Android:  // Y, Cr, Cb
            ycbcr->y = Off(h->offsets[0]);
            ycbcr->cr = Off(h->offsets[1]);
            ycbcr->cb = Off(h->offsets[2]);
            ycbcr->chroma_step = 1;
            break;
        case kYUV420:  // Y, Cb, Cr
            ycbcr->y = Off(h->offsets[0]);
            ycbcr->cb = Off(h->offsets[1]);
            ycbcr->cr = Off(h->offsets[2]);
            ycbcr->chroma_step = 1;
            break;
        case kNV12:  // Y, CbCr interleaved
            ycbcr->y = Off(h->offsets[0]);
            ycbcr->cb = Off(h->offsets[1]);
            ycbcr->cr = Off(h->offsets[1] + 1);
            ycbcr->chroma_step = 2;
            break;
        case kNV21:  // Y, CrCb interleaved
            ycbcr->y = Off(h->offsets[0]);
            ycbcr->cr = Off(h->offsets[1]);
            ycbcr->cb = Off(h->offsets[1] + 1);
            ycbcr->chroma_step = 2;
            break;
        default:
            ALOGW("lock_ycbcr: unsupported format 0x%08x", h->format);
            return -EINVAL;
    }
    ycbcr->ystride = h->strides[0];
    ycbcr->cstride = h->strides[1];
    return 0;
}

int Unlock(const gralloc_module_t*, buffer_handle_t) { return 0; }
int Register(const gralloc_module_t*, buffer_handle_t) { return 0; }
int Lock(const gralloc_module_t*, buffer_handle_t, int, int, int, int, int, void**) {
    return -EINVAL;
}
int Open(const hw_module_t*, const char*, hw_device_t**) { return -ENODEV; }

hw_module_methods_t gMethods = {.open = Open};

}  // namespace

extern "C" __attribute__((visibility("default"))) gralloc_module_t HAL_MODULE_INFO_SYM = {
    .common =
            {
                    .tag = HARDWARE_MODULE_TAG,
                    .module_api_version = GRALLOC_MODULE_API_VERSION_0_2,
                    .hal_api_version = HARDWARE_HAL_API_VERSION,
                    .id = GRALLOC_HARDWARE_MODULE_ID,
                    .name = "SurfaceLineage YCbCr layout (minigbm)",
                    .author = "SurfaceLineage",
                    .methods = &gMethods,
            },
    .registerBuffer = Register,
    .unregisterBuffer = Register,
    .lock = Lock,
    .unlock = Unlock,
    .lock_ycbcr = LockYCbCr,
};
