/* Instance, device choice, clock calibration. */
#pragma once
#include "gpu_state.h"

static VKAPI_ATTR VkBool32 VKAPI_CALL on_message(VkDebugUtilsMessageSeverityFlagBitsEXT sev, VkDebugUtilsMessageTypeFlagsEXT type,
                                                 const VkDebugUtilsMessengerCallbackDataEXT *d, void *user) {
    (void)type, (void)user;
    bool error = sev >= VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT;
    atomic_fetch_add(&validation_errors, 1);
    ts_say("validation %s: %s", error ? "error" : "warning", d->pMessage);
    return VK_FALSE;
}

static int32_t load_instance(void) {
    PFN_vkGetInstanceProcAddr get = (PFN_vkGetInstanceProcAddr)tp_vulkan();
    if (!get) return ts_fail(ERR_UNSUPPORTED, "the Vulkan loader has no vkGetInstanceProcAddr");
#define LOAD(n) vk##n = (PFN_vk##n)get(NULL, "vk" #n);
    FN_GLOBAL(LOAD)
#undef LOAD
    uint32_t version = VK_API_VERSION_1_0;
    if (vkEnumerateInstanceVersion) vkEnumerateInstanceVersion(&version);
    if (version < VK_API_VERSION_1_3) return ts_fail(ERR_UNSUPPORTED, "Vulkan 1.3 is needed; this system has %u.%u. Update the graphics driver.", VK_API_VERSION_MAJOR(version), VK_API_VERSION_MINOR(version));

    const char *ext[24], *layers[1];
    uint32_t n = 0, layer_count = 0;
    if (tp_window()) {
        Uint32 k = 0;
        const char *const *want = SDL_Vulkan_GetInstanceExtensions(&k);
        for (Uint32 i = 0; i < k && n < 16; i++) ext[n++] = want[i];
    }
    static VkExtensionProperties have[256];
    uint32_t have_count = COUNT(have);
    vkEnumerateInstanceExtensionProperties(NULL, &have_count, have);
    bool debug = false;
    for (uint32_t i = 0; i < have_count; i++) {
        if (tp_window() && !strcmp(have[i].extensionName, VK_KHR_GET_SURFACE_CAPABILITIES_2_EXTENSION_NAME)) ext[n++] = VK_KHR_GET_SURFACE_CAPABILITIES_2_EXTENSION_NAME;
        if (!strcmp(have[i].extensionName, VK_EXT_DEBUG_UTILS_EXTENSION_NAME)) debug = true;
    }
    bool validate = G.desc.flags & (OPEN_VALIDATE | OPEN_SYNC_VALIDATE);
    if (validate) {
        static VkLayerProperties lp[64];
        uint32_t k = COUNT(lp);
        vkEnumerateInstanceLayerProperties(&k, lp);
        for (uint32_t i = 0; i < k; i++)
            if (!strcmp(lp[i].layerName, "VK_LAYER_KHRONOS_validation")) layers[layer_count++] = "VK_LAYER_KHRONOS_validation";
        if (!layer_count) return ts_fail(ERR_UNSUPPORTED, "validation was asked for, but VK_LAYER_KHRONOS_validation is not installed (set VK_LAYER_PATH)");
        if (debug) ext[n++] = VK_EXT_DEBUG_UTILS_EXTENSION_NAME;
        ext[n++] = VK_EXT_LAYER_SETTINGS_EXTENSION_NAME;
        G.debug_names = debug;
    }
    VkDebugUtilsMessengerCreateInfoEXT mi = {
        .sType = VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .messageSeverity = VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT,
        .pfnUserCallback = on_message,
    };
    VkBool32 on = VK_TRUE;
    VkLayerSettingEXT set = {"VK_LAYER_KHRONOS_validation", "validate_sync", VK_LAYER_SETTING_TYPE_BOOL32_EXT, 1, &on};
    VkLayerSettingsCreateInfoEXT ls = {.sType = VK_STRUCTURE_TYPE_LAYER_SETTINGS_CREATE_INFO_EXT, .pNext = debug ? &mi : NULL, .settingCount = G.desc.flags & OPEN_SYNC_VALIDATE ? 1 : 0, .pSettings = &set};
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .pApplicationName = "torino", .apiVersion = VK_API_VERSION_1_3};
    VkInstanceCreateInfo ci = {
        .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pNext = validate ? &ls : NULL, .pApplicationInfo = &app,
        .enabledLayerCount = layer_count, .ppEnabledLayerNames = layers, .enabledExtensionCount = n, .ppEnabledExtensionNames = ext,
    };
    TRY(vkCreateInstance(&ci, NULL, &G.instance));
#define LOAD(n) vk##n = (PFN_vk##n)get(G.instance, "vk" #n);
    FN_INSTANCE(LOAD)
    FN_INSTANCE_OPT(LOAD)
#undef LOAD
    if (validate && debug) TRY(vkCreateDebugUtilsMessengerEXT(G.instance, &mi, NULL, &G.messenger));
    return ST_OK;
}

/* Every feature the renderer may count on. A bit missing from the device ends up in the refusal text. */
typedef struct {
    VkPhysicalDeviceFeatures2 f;
    VkPhysicalDeviceVulkan11Features v11;
    VkPhysicalDeviceVulkan12Features v12;
    VkPhysicalDeviceVulkan13Features v13;
    VkPhysicalDeviceMeshShaderFeaturesEXT mesh;
    VkPhysicalDeviceAccelerationStructureFeaturesKHR accel;
    VkPhysicalDeviceRayQueryFeaturesKHR ray;
    VkPhysicalDeviceRayTracingPositionFetchFeaturesKHR fetch;
    VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR deriv;
    VkPhysicalDeviceFragmentShaderBarycentricFeaturesKHR bary;
    VkPhysicalDevicePresentIdFeaturesKHR id1;
    VkPhysicalDevicePresentWaitFeaturesKHR wait1;
    VkPhysicalDevicePresentId2FeaturesKHR id2;
    VkPhysicalDevicePresentWait2FeaturesKHR wait2;
    VkPhysicalDeviceFaultFeaturesEXT fault;
    VkPhysicalDeviceRobustness2FeaturesEXT null;
} Features;

#define REQUIRED(F) \
    F(f.features.shaderInt64) F(f.features.shaderInt16) F(f.features.samplerAnisotropy) F(f.features.textureCompressionBC) \
    F(f.features.multiDrawIndirect) F(f.features.drawIndirectFirstInstance) F(f.features.independentBlend) F(f.features.depthClamp) \
    F(f.features.fragmentStoresAndAtomics) F(f.features.vertexPipelineStoresAndAtomics) F(f.features.imageCubeArray) \
    F(f.features.shaderStorageImageReadWithoutFormat) F(f.features.shaderStorageImageWriteWithoutFormat) \
    F(f.features.shaderStorageImageExtendedFormats) F(f.features.shaderCullDistance) F(f.features.shaderClipDistance) \
    F(v11.storageBuffer16BitAccess) F(v11.shaderDrawParameters) \
    F(v12.drawIndirectCount) F(v12.storageBuffer8BitAccess) F(v12.shaderInt8) F(v12.shaderFloat16) F(v12.descriptorIndexing) \
    F(v12.shaderSampledImageArrayNonUniformIndexing) F(v12.shaderStorageImageArrayNonUniformIndexing) \
    F(v12.descriptorBindingSampledImageUpdateAfterBind) F(v12.descriptorBindingStorageImageUpdateAfterBind) \
    F(v12.descriptorBindingUpdateUnusedWhilePending) F(v12.descriptorBindingPartiallyBound) F(v12.runtimeDescriptorArray) \
    F(v12.samplerFilterMinmax) F(v12.scalarBlockLayout) F(v12.uniformBufferStandardLayout) F(v12.hostQueryReset) F(v12.timelineSemaphore) \
    F(v12.bufferDeviceAddress) F(v12.vulkanMemoryModel) F(v12.vulkanMemoryModelDeviceScope) F(v12.shaderSubgroupExtendedTypes) \
    F(v13.synchronization2) F(v13.dynamicRendering) F(v13.maintenance4) F(v13.subgroupSizeControl) F(v13.computeFullSubgroups) \
    F(v13.shaderDemoteToHelperInvocation) F(v13.shaderIntegerDotProduct) F(v13.shaderZeroInitializeWorkgroupMemory) \
    F(mesh.meshShader) F(mesh.taskShader) F(accel.accelerationStructure) F(accel.descriptorBindingAccelerationStructureUpdateAfterBind) F(ray.rayQuery)
/* Taken when present: shaders that need them are the caller's choice. */
#define OPTIONAL(F) \
    F(f.features.shaderFloat64) F(f.features.robustBufferAccess) F(v12.shaderBufferInt64Atomics) F(v12.shaderOutputLayer) F(v12.shaderOutputViewportIndex) \
    F(v12.subgroupBroadcastDynamicId) F(v12.uniformAndStorageBuffer8BitAccess) F(v11.uniformAndStorageBuffer16BitAccess) \
    F(v11.storagePushConstant16) F(v13.robustImageAccess) F(v13.shaderTerminateInvocation) F(fetch.rayTracingPositionFetch) \
    F(deriv.computeDerivativeGroupQuads) F(deriv.computeDerivativeGroupLinear) F(bary.fragmentShaderBarycentric)

typedef struct {
    char name[VK_MAX_PHYSICAL_DEVICE_NAME_SIZE], missing[256];
    bool present, fetch, deriv, bary, id1, wait1, id2, wait2, fault, null, budget, cal_khr, cal_ext;
    int score;
    uint32_t family[2], stamp_bits[2];
} Candidate;

static void chain(Features *x, const Candidate *c) {
    memset(x, 0, sizeof *x);
    void **tail = &x->f.pNext;
    x->f.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
#define LINK(m, s) (x->m.sType = s, *tail = &x->m, tail = &x->m.pNext)
    LINK(v11, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES);
    LINK(v12, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES);
    LINK(v13, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES);
    LINK(mesh, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MESH_SHADER_FEATURES_EXT);
    LINK(accel, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ACCELERATION_STRUCTURE_FEATURES_KHR);
    LINK(ray, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_RAY_QUERY_FEATURES_KHR);
    if (c->fetch) LINK(fetch, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_RAY_TRACING_POSITION_FETCH_FEATURES_KHR);
    if (c->deriv) LINK(deriv, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_COMPUTE_SHADER_DERIVATIVES_FEATURES_KHR);
    if (c->bary) LINK(bary, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FRAGMENT_SHADER_BARYCENTRIC_FEATURES_KHR);
    if (c->id1) LINK(id1, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PRESENT_ID_FEATURES_KHR);
    if (c->wait1) LINK(wait1, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PRESENT_WAIT_FEATURES_KHR);
    if (c->id2) LINK(id2, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PRESENT_ID_2_FEATURES_KHR);
    if (c->wait2) LINK(wait2, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PRESENT_WAIT_2_FEATURES_KHR);
    if (c->fault) LINK(fault, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FAULT_FEATURES_EXT);
    if (c->null) LINK(null, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ROBUSTNESS_2_FEATURES_EXT);
#undef LINK
}

static const char *const need_ext[] = {VK_EXT_MESH_SHADER_EXTENSION_NAME, VK_KHR_ACCELERATION_STRUCTURE_EXTENSION_NAME, VK_KHR_DEFERRED_HOST_OPERATIONS_EXTENSION_NAME, VK_KHR_RAY_QUERY_EXTENSION_NAME};

static void miss(Candidate *c, const char *what) {
    size_t n = strlen(c->missing);
    snprintf(c->missing + n, sizeof c->missing - n, "%s%s", n ? ", " : "", what);
}

static void examine(VkPhysicalDevice gpu, Candidate *c) {
    memset(c, 0, sizeof *c);
    VkPhysicalDeviceProperties2 p = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2};
    vkGetPhysicalDeviceProperties2(gpu, &p);
    memcpy(c->name, p.properties.deviceName, sizeof c->name);
    switch (p.properties.deviceType) {
    case VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU: c->score = 3; break;
    case VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU: c->score = 2; break;
    case VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU: c->score = 1; break;
    default: miss(c, "a hardware GPU"); return;
    }
    if (p.properties.apiVersion < VK_API_VERSION_1_3) {
        miss(c, "Vulkan 1.3");
        return;
    }
    uint32_t n = 0;
    vkEnumerateDeviceExtensionProperties(gpu, NULL, &n, NULL);
    VkExtensionProperties *e = calloc(n + 1, sizeof *e);
    vkEnumerateDeviceExtensionProperties(gpu, NULL, &n, e);
    bool got[COUNT(need_ext)] = {0};
    for (uint32_t i = 0; i < n; i++) {
        const char *s = e[i].extensionName;
        for (size_t k = 0; k < COUNT(need_ext); k++) got[k] |= !strcmp(s, need_ext[k]);
#define FLAG(field, name) c->field |= !strcmp(s, name)
        FLAG(present, VK_KHR_SWAPCHAIN_EXTENSION_NAME);
        FLAG(fetch, VK_KHR_RAY_TRACING_POSITION_FETCH_EXTENSION_NAME);
        FLAG(deriv, VK_KHR_COMPUTE_SHADER_DERIVATIVES_EXTENSION_NAME);
        FLAG(bary, VK_KHR_FRAGMENT_SHADER_BARYCENTRIC_EXTENSION_NAME);
        FLAG(id1, VK_KHR_PRESENT_ID_EXTENSION_NAME);
        FLAG(wait1, VK_KHR_PRESENT_WAIT_EXTENSION_NAME);
        FLAG(id2, VK_KHR_PRESENT_ID_2_EXTENSION_NAME);
        FLAG(wait2, VK_KHR_PRESENT_WAIT_2_EXTENSION_NAME);
        FLAG(fault, VK_EXT_DEVICE_FAULT_EXTENSION_NAME);
        FLAG(null, VK_EXT_ROBUSTNESS_2_EXTENSION_NAME);
        FLAG(budget, VK_EXT_MEMORY_BUDGET_EXTENSION_NAME);
        FLAG(cal_khr, VK_KHR_CALIBRATED_TIMESTAMPS_EXTENSION_NAME);
        FLAG(cal_ext, VK_EXT_CALIBRATED_TIMESTAMPS_EXTENSION_NAME);
#undef FLAG
    }
    free(e);
    if (!G.surface) c->id1 = c->wait1 = c->id2 = c->wait2 = false;
    for (size_t k = 0; k < COUNT(need_ext); k++)
        if (!got[k]) miss(c, need_ext[k]);
    if (G.surface && !c->present) miss(c, VK_KHR_SWAPCHAIN_EXTENSION_NAME);
    if (c->missing[0]) return;

    static Features x;
    chain(&x, c);
    vkGetPhysicalDeviceFeatures2(gpu, &x.f);
#define NEED(m) if (!x.m) miss(c, strrchr("." #m, '.') + 1);
    REQUIRED(NEED)
#undef NEED
    if (c->id1 && !(x.id1.presentId && x.wait1.presentWait)) c->id1 = c->wait1 = false;
    if (!c->wait1) c->id1 = false;
    if (!c->id1) c->wait1 = false;
    if (!(c->id2 && c->wait2 && x.id2.presentId2 && x.wait2.presentWait2)) c->id2 = c->wait2 = false;
    if (!x.fault.deviceFault) c->fault = false;
    if (!x.null.nullDescriptor) c->null = false;
    if (p.properties.limits.maxPushConstantsSize < PUSH_BYTES) miss(c, "128 push constant bytes");

    VkQueueFamilyProperties q[16];
    uint32_t k = COUNT(q);
    vkGetPhysicalDeviceQueueFamilyProperties(gpu, &k, q);
    c->family[0] = c->family[1] = UINT32_MAX;
    for (uint32_t i = 0; i < k; i++) {
        VkBool32 shows = VK_TRUE;
        if (G.surface) vkGetPhysicalDeviceSurfaceSupportKHR(gpu, i, G.surface, &shows);
        bool graphics = q[i].queueFlags & VK_QUEUE_GRAPHICS_BIT, compute = q[i].queueFlags & VK_QUEUE_COMPUTE_BIT;
        if (graphics && compute && shows && c->family[0] == UINT32_MAX) c->family[0] = i, c->stamp_bits[0] = q[i].timestampValidBits;
        if (!graphics && compute && c->family[1] == UINT32_MAX) c->family[1] = i, c->stamp_bits[1] = q[i].timestampValidBits;
    }
    if (c->family[0] == UINT32_MAX) miss(c, G.surface ? "a graphics queue that can present to this window" : "a graphics queue");
}

static VkTimeDomainKHR host_domain(void) {
#ifdef _WIN32
    return VK_TIME_DOMAIN_QUERY_PERFORMANCE_COUNTER_KHR;
#else
    return VK_TIME_DOMAIN_CLOCK_MONOTONIC_KHR;
#endif
}

/* Ties GPU ticks to ts_now_ns. Without the extension GPU times keep their own origin. */
static void calibrate(void) {
    if (!G.can_calibrate) return;
    VkCalibratedTimestampInfoKHR in[2] = {
        {.sType = VK_STRUCTURE_TYPE_CALIBRATED_TIMESTAMP_INFO_KHR, .timeDomain = VK_TIME_DOMAIN_DEVICE_KHR},
        {.sType = VK_STRUCTURE_TYPE_CALIBRATED_TIMESTAMP_INFO_KHR, .timeDomain = host_domain()},
    };
    uint64_t t[2], deviation;
    PFN_vkGetCalibratedTimestampsKHR get = vkGetCalibratedTimestampsKHR ? vkGetCalibratedTimestampsKHR : (PFN_vkGetCalibratedTimestampsKHR)vkGetCalibratedTimestampsEXT;
    if (get(G.device, 2, in, t, &deviation) != VK_SUCCESS) return;
#ifdef _WIN32
    uint64_t hz = SDL_GetPerformanceFrequency();
    t[1] = t[1] / hz * 1000000000ull + t[1] % hz * 1000000000ull / hz;
#endif
    G.cal_device = t[0];
    G.cal_host = t[1];
    G.cal_age = 0;
}

static uint64_t tick_ns(uint64_t t) { return G.cal_host + (uint64_t)(int64_t)((double)(int64_t)(t - G.cal_device) * G.period); }

static int32_t create_device(void) {
    VkPhysicalDevice gpus[16];
    uint32_t n = COUNT(gpus);
    VkResult r = vkEnumeratePhysicalDevices(G.instance, &n, gpus);
    if (r < 0) return vk_fail(r, "vkEnumeratePhysicalDevices");
    if (!n) return ts_fail(ERR_UNSUPPORTED, "no Vulkan GPU found");
    static Candidate all[16];
    int best = -1;
    for (uint32_t i = 0; i < n; i++) {
        examine(gpus[i], &all[i]);
        if (!all[i].missing[0] && (best < 0 || all[i].score > all[best].score)) best = (int)i;
    }
    if (best < 0) {
        char s[900] = "";
        size_t k = 0;
        for (uint32_t i = 0; i < n && k < sizeof s; i++) k += (size_t)snprintf(s + k, sizeof s - k, "\n%.60s lacks: %s", all[i].name, all[i].missing);
        return ts_fail(ERR_UNSUPPORTED, "This game needs a GPU with mesh shaders and ray tracing (AMD RX 6000, NVIDIA RTX 20, Intel Arc or newer).%s", s);
    }
    Candidate *c = &all[best];
    G.gpu = gpus[best];
    memcpy(G.gpu_name, c->name, sizeof G.gpu_name);
    G.family[0] = c->family[0];
    G.async = c->family[1] != UINT32_MAX && !(G.desc.flags & OPEN_NO_ASYNC);
    G.family[1] = G.async ? c->family[1] : c->family[0];
    G.stamps_async = c->stamp_bits[1] == 64;
    G.has_budget = c->budget;
    G.has_fault = c->fault;
    G.has_null = c->null;
    G.present_wait = c->wait2 ? 2 : c->wait1 ? 1 : 0;

    static Features have, want;
    chain(&have, c);
    chain(&want, c);
    vkGetPhysicalDeviceFeatures2(G.gpu, &have.f);
#define TAKE(m) want.m = have.m;
    REQUIRED(TAKE)
    OPTIONAL(TAKE)
#undef TAKE
    want.f.features.robustBufferAccess = VK_FALSE;
    want.id1.presentId = want.wait1.presentWait = want.id2.presentId2 = want.wait2.presentWait2 = want.fault.deviceFault = want.null.nullDescriptor = VK_TRUE;

    const char *ext[24];
    uint32_t k = 0;
    for (size_t i = 0; i < COUNT(need_ext); i++) ext[k++] = need_ext[i];
    if (G.surface) ext[k++] = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
    if (c->fetch) ext[k++] = VK_KHR_RAY_TRACING_POSITION_FETCH_EXTENSION_NAME;
    if (c->deriv) ext[k++] = VK_KHR_COMPUTE_SHADER_DERIVATIVES_EXTENSION_NAME;
    if (c->bary) ext[k++] = VK_KHR_FRAGMENT_SHADER_BARYCENTRIC_EXTENSION_NAME;
    if (c->id1) ext[k++] = VK_KHR_PRESENT_ID_EXTENSION_NAME;
    if (c->wait1) ext[k++] = VK_KHR_PRESENT_WAIT_EXTENSION_NAME;
    if (c->id2) ext[k++] = VK_KHR_PRESENT_ID_2_EXTENSION_NAME;
    if (c->wait2) ext[k++] = VK_KHR_PRESENT_WAIT_2_EXTENSION_NAME;
    if (c->fault) ext[k++] = VK_EXT_DEVICE_FAULT_EXTENSION_NAME;
    if (c->null) ext[k++] = VK_EXT_ROBUSTNESS_2_EXTENSION_NAME;
    if (c->budget) ext[k++] = VK_EXT_MEMORY_BUDGET_EXTENSION_NAME;
    if (c->cal_khr) ext[k++] = VK_KHR_CALIBRATED_TIMESTAMPS_EXTENSION_NAME;
    else if (c->cal_ext) ext[k++] = VK_EXT_CALIBRATED_TIMESTAMPS_EXTENSION_NAME;

    float one = 1;
    VkDeviceQueueCreateInfo q[2] = {
        {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = G.family[0], .queueCount = 1, .pQueuePriorities = &one},
        {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = G.family[1], .queueCount = 1, .pQueuePriorities = &one},
    };
    VkDeviceCreateInfo di = {.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .pNext = &want.f, .queueCreateInfoCount = G.async ? 2 : 1, .pQueueCreateInfos = q, .enabledExtensionCount = k, .ppEnabledExtensionNames = ext};
    TRY(vkCreateDevice(G.gpu, &di, NULL, &G.device));
#define LOAD(n) \
    vk##n = (PFN_vk##n)vkGetDeviceProcAddr(G.device, "vk" #n); \
    if (!vk##n) return ts_fail(ERR_UNSUPPORTED, "the driver has no vk" #n);
    FN_DEVICE(LOAD)
#undef LOAD
#define LOAD(n) vk##n = (PFN_vk##n)vkGetDeviceProcAddr(G.device, "vk" #n);
    FN_DEVICE_OPT(LOAD)
#undef LOAD
    vkGetDeviceQueue(G.device, G.family[0], 0, &G.queue[0]);
    vkGetDeviceQueue(G.device, G.family[1], 0, &G.queue[1]);

    VkPhysicalDeviceMemoryProperties2 m = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_PROPERTIES_2};
    vkGetPhysicalDeviceMemoryProperties2(G.gpu, &m);
    G.mem = m.memoryProperties;
    VkPhysicalDeviceAccelerationStructurePropertiesKHR ap = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ACCELERATION_STRUCTURE_PROPERTIES_KHR};
    VkPhysicalDeviceMeshShaderPropertiesEXT mp = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MESH_SHADER_PROPERTIES_EXT, .pNext = &ap};
    VkPhysicalDeviceVulkan11Properties p11 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_PROPERTIES, .pNext = &mp};
    VkPhysicalDeviceVulkan13Properties p13 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_PROPERTIES, .pNext = &p11};
    VkPhysicalDeviceProperties2 p = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &p13};
    vkGetPhysicalDeviceProperties2(G.gpu, &p);
    G.subgroup_min = p13.minSubgroupSize, G.subgroup_max = p13.maxSubgroupSize;
    G.scratch_align = ap.minAccelerationStructureScratchOffsetAlignment;
    G.max_allocation = p11.maxMemoryAllocationSize;
    G.period = (double)p.properties.limits.timestampPeriod;
    memcpy(G.cache_uuid, p.properties.pipelineCacheUUID, VK_UUID_SIZE);
    uint64_t vram = 0;
    for (uint32_t i = 0; i < G.mem.memoryHeapCount; i++)
        if (G.mem.memoryHeaps[i].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT && G.mem.memoryHeaps[i].size > vram) vram = G.mem.memoryHeaps[i].size;
    G.caps = (DeviceCaps){
        .api = p.properties.apiVersion, .vendor = p.properties.vendorID, .device = p.properties.deviceID, .driver = p.properties.driverVersion,
        .mesh = 1, .ray_query = 1, .async_queue = G.async, .present_wait = G.present_wait, .vram_bytes = vram,
        .timestamp_ns = p.properties.limits.timestampPeriod, .subgroup = p11.subgroupSize, .max_mesh_groups = mp.maxMeshWorkGroupCount[0],
    };

    VkTimeDomainKHR d[8];
    uint32_t dn = COUNT(d);
    PFN_vkGetPhysicalDeviceCalibrateableTimeDomainsKHR domains = c->cal_khr ? vkGetPhysicalDeviceCalibrateableTimeDomainsKHR : c->cal_ext ? (PFN_vkGetPhysicalDeviceCalibrateableTimeDomainsKHR)vkGetPhysicalDeviceCalibrateableTimeDomainsEXT : NULL;
    if (domains && domains(G.gpu, &dn, d) >= 0)
        for (uint32_t i = 0; i < dn; i++) G.can_calibrate |= d[i] == host_domain();
    if (!G.can_calibrate) ts_say("no calibrated timestamps: GPU times have their own origin");
    calibrate();
    return ST_OK;
}
