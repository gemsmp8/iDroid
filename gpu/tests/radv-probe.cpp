// SPDX-License-Identifier: GPL-3.0-or-later

// Small Android process probe for the RADV Xclipse HAL package. This intentionally uses
// libadrenotools plus Android's Vulkan loader, just as gpu/host/vulkan_shim.c does, but
// reports the driver ID after physical-device enumeration so a silent system-driver
// fallback cannot count as a successful RADV load.

#include <android/log.h>
#include <adrenotools/driver.h>
#include <dlfcn.h>
#include <vulkan/vulkan.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace {

constexpr const char* kTag = "iDroidRADVProbe";

void report(const char* message) {
    std::fprintf(stderr, "%s: %s\n", kTag, message);
    __android_log_print(ANDROID_LOG_INFO, kTag, "%s", message);
}

template <typename T>
T proc(PFN_vkGetInstanceProcAddr gipa, VkInstance instance, const char* name) {
    return reinterpret_cast<T>(gipa(instance, name));
}

}  // namespace

int main(int argc, char** argv) {
    if (argc != 4) {
        std::fprintf(stderr, "usage: %s <hook-library-dir/> <driver-dir/> <driver-library-name>\n", argv[0]);
        return 2;
    }

    const char* hooks = argv[1];
    const char* driver_dir = argv[2];
    const char* driver_name = argv[3];
    void* loader = adrenotools_open_libvulkan(RTLD_NOW, ADRENOTOOLS_DRIVER_CUSTOM, nullptr,
                                               hooks, driver_dir, driver_name, nullptr, nullptr);
    if (!loader) {
        const char* error = dlerror();
        std::fprintf(stderr, "%s: adrenotools_open_libvulkan failed: %s\n", kTag,
                     error ? error : "no dlerror detail");
        return 3;
    }

    auto gipa = reinterpret_cast<PFN_vkGetInstanceProcAddr>(dlsym(loader, "vkGetInstanceProcAddr"));
    if (!gipa) {
        const char* error = dlerror();
        std::fprintf(stderr, "%s: Android Vulkan loader has no vkGetInstanceProcAddr: %s\n", kTag,
                     error ? error : "no symbol detail");
        return 4;
    }

    auto create_instance = proc<PFN_vkCreateInstance>(gipa, VK_NULL_HANDLE, "vkCreateInstance");
    if (!create_instance) {
        report("Vulkan loader is missing vkCreateInstance");
        return 5;
    }

    VkApplicationInfo app = {};
    app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app.pApplicationName = "iDroid RADV loader probe";
    app.apiVersion = VK_API_VERSION_1_2;
    VkInstanceCreateInfo create = {};
    create.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    create.pApplicationInfo = &app;
    VkInstance instance = VK_NULL_HANDLE;
    VkResult result = create_instance(&create, nullptr, &instance);
    if (result != VK_SUCCESS) {
        std::fprintf(stderr, "%s: vkCreateInstance failed: VkResult %d\n", kTag, result);
        return 6;
    }

    auto enumerate = proc<PFN_vkEnumeratePhysicalDevices>(gipa, instance,
                                                           "vkEnumeratePhysicalDevices");
    auto destroy_instance = proc<PFN_vkDestroyInstance>(gipa, instance, "vkDestroyInstance");
    if (!enumerate || !destroy_instance) {
        report("Vulkan instance is missing a required dispatch entrypoint");
        if (destroy_instance) destroy_instance(instance, nullptr);
        return 7;
    }

    uint32_t count = 0;
    result = enumerate(instance, &count, nullptr);
    if (result != VK_SUCCESS || count == 0) {
        std::fprintf(stderr, "%s: physical-device count query failed: VkResult %d, count %u\n",
                     kTag, result, count);
        destroy_instance(instance, nullptr);
        return 8;
    }

    VkPhysicalDevice* devices = new VkPhysicalDevice[count];
    result = enumerate(instance, &count, devices);
    if (result != VK_SUCCESS) {
        std::fprintf(stderr, "%s: physical-device enumeration failed: VkResult %d\n", kTag, result);
        delete[] devices;
        destroy_instance(instance, nullptr);
        return 9;
    }

    auto get_properties = proc<PFN_vkGetPhysicalDeviceProperties>(gipa, instance,
                                                                  "vkGetPhysicalDeviceProperties");
    auto get_properties2 = proc<PFN_vkGetPhysicalDeviceProperties2>(gipa, instance,
                                                                    "vkGetPhysicalDeviceProperties2");
    bool radv = false;
    for (uint32_t i = 0; i < count; ++i) {
        VkPhysicalDeviceProperties properties = {};
        if (get_properties) get_properties(devices[i], &properties);
        VkPhysicalDeviceDriverProperties driver = {};
        driver.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES;
        VkPhysicalDeviceProperties2 properties2 = {};
        properties2.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
        properties2.pNext = &driver;
        if (get_properties2) get_properties2(devices[i], &properties2);
        std::fprintf(stderr,
                     "%s: device[%u] name=\"%s\" vendor=0x%04x device=0x%04x api=%u.%u.%u driverID=%u driver=\"%s\"\n",
                     kTag, i, properties.deviceName, properties.vendorID, properties.deviceID,
                     VK_VERSION_MAJOR(properties.apiVersion), VK_VERSION_MINOR(properties.apiVersion),
                     VK_VERSION_PATCH(properties.apiVersion),
                     get_properties2 ? static_cast<unsigned>(driver.driverID) : 0,
                     get_properties2 ? driver.driverName : "(properties2 unavailable)");
        if (get_properties2 && driver.driverID == VK_DRIVER_ID_MESA_RADV) radv = true;
    }

    delete[] devices;
    destroy_instance(instance, nullptr);
    dlclose(loader);
    if (!radv) {
        report("Vulkan initialized, but RADV was not identified; this is not a RADV success");
        return 10;
    }
    report("RADV identified by VK_DRIVER_ID_MESA_RADV after physical-device enumeration");
    return 0;
}
