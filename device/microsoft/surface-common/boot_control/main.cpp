#include <android-base/logging.h>
#include <android/binder_manager.h>
#include <android/binder_process.h>

#include "BootControl.h"

using aidl::android::hardware::boot::BootControl;

int main(int, char* argv[]) {
    android::base::InitLogging(argv, android::base::KernelLogger);
    ABinderProcess_setThreadPoolMaxThreadCount(0);
    auto service = ndk::SharedRefBase::make<BootControl>();
    const std::string instance = std::string(BootControl::descriptor) + "/default";
    CHECK_EQ(AServiceManager_addService(service->asBinder().get(), instance.c_str()), STATUS_OK)
            << "can't register " << instance;
    service->startTrialWatcher();
    ABinderProcess_joinThreadPool();
    return EXIT_FAILURE;
}
