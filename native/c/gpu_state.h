/* Vulkan function table and the one global state. Included by ts_gpu.c only. */
#pragma once
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include "ts_internal.h"
#include <SDL3/SDL_vulkan.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FN_GLOBAL(F) F(CreateInstance) F(EnumerateInstanceVersion) F(EnumerateInstanceLayerProperties) F(EnumerateInstanceExtensionProperties)
#define FN_INSTANCE(F) \
    F(DestroyInstance) F(EnumeratePhysicalDevices) F(GetPhysicalDeviceProperties2) F(GetPhysicalDeviceFeatures2) \
    F(GetPhysicalDeviceQueueFamilyProperties) F(GetPhysicalDeviceMemoryProperties2) F(GetPhysicalDeviceImageFormatProperties2) \
    F(EnumerateDeviceExtensionProperties) F(CreateDevice) F(GetDeviceProcAddr)
/* Absent when the instance extension is absent. */
#define FN_INSTANCE_OPT(F) \
    F(GetPhysicalDeviceSurfaceSupportKHR) F(GetPhysicalDeviceSurfaceCapabilities2KHR) F(GetPhysicalDeviceSurfaceFormatsKHR) \
    F(GetPhysicalDeviceSurfaceCapabilitiesKHR) F(GetPhysicalDeviceSurfacePresentModesKHR) F(DestroySurfaceKHR) \
    F(CreateDebugUtilsMessengerEXT) F(DestroyDebugUtilsMessengerEXT) F(CmdBeginDebugUtilsLabelEXT) F(CmdEndDebugUtilsLabelEXT) \
    F(SetDebugUtilsObjectNameEXT) F(GetPhysicalDeviceCalibrateableTimeDomainsKHR) F(GetPhysicalDeviceCalibrateableTimeDomainsEXT)
#define FN_DEVICE(F) \
    F(DestroyDevice) F(GetDeviceQueue) F(DeviceWaitIdle) F(QueueSubmit2) F(AllocateMemory) F(FreeMemory) F(MapMemory) \
    F(CreateBuffer) F(DestroyBuffer) F(GetBufferMemoryRequirements2) F(BindBufferMemory2) F(GetBufferDeviceAddress) \
    F(CreateImage) F(DestroyImage) F(GetImageMemoryRequirements2) F(BindImageMemory2) F(CreateImageView) F(DestroyImageView) \
    F(CreateSampler) F(DestroySampler) F(CreateDescriptorSetLayout) F(DestroyDescriptorSetLayout) F(CreateDescriptorPool) \
    F(DestroyDescriptorPool) F(AllocateDescriptorSets) F(UpdateDescriptorSets) F(CreatePipelineLayout) F(DestroyPipelineLayout) \
    F(CreatePipelineCache) F(DestroyPipelineCache) F(GetPipelineCacheData) F(CreateComputePipelines) F(CreateGraphicsPipelines) \
    F(DestroyPipeline) F(CreateShaderModule) F(DestroyShaderModule) F(CreateSemaphore) F(DestroySemaphore) F(WaitSemaphores) F(GetSemaphoreCounterValue) F(CreateCommandPool) \
    F(DestroyCommandPool) F(ResetCommandPool) F(AllocateCommandBuffers) F(BeginCommandBuffer) F(EndCommandBuffer) F(CreateQueryPool) \
    F(DestroyQueryPool) F(ResetQueryPool) F(GetQueryPoolResults) F(CmdResetQueryPool) F(CmdWriteTimestamp2) F(CmdPipelineBarrier2) F(CmdBeginRendering) \
    F(CmdEndRendering) F(CmdSetViewport) F(CmdSetScissor) F(CmdBindPipeline) F(CmdBindDescriptorSets) F(CmdPushConstants) \
    F(CmdDispatch) F(CmdDispatchIndirect) F(CmdDraw) F(CmdDrawMeshTasksIndirectCountEXT) F(CmdDrawMeshTasksIndirectEXT) \
    F(CmdCopyBuffer2) F(CmdCopyBufferToImage2) F(CmdCopyImageToBuffer2) F(CmdBlitImage2) F(CmdFillBuffer) F(CmdClearColorImage) \
    F(CmdBuildAccelerationStructuresKHR) F(CmdCopyAccelerationStructureKHR) F(CmdWriteAccelerationStructuresPropertiesKHR) \
    F(GetAccelerationStructureBuildSizesKHR) F(CreateAccelerationStructureKHR) F(DestroyAccelerationStructureKHR) \
    F(GetAccelerationStructureDeviceAddressKHR)
#define FN_DEVICE_OPT(F) \
    F(CreateSwapchainKHR) F(DestroySwapchainKHR) F(GetSwapchainImagesKHR) F(AcquireNextImageKHR) F(QueuePresentKHR) \
    F(WaitForPresentKHR) F(WaitForPresent2KHR) F(GetCalibratedTimestampsKHR) F(GetCalibratedTimestampsEXT) F(GetDeviceFaultInfoEXT)

#define DECLARE(n) static PFN_vk##n vk##n;
FN_GLOBAL(DECLARE)
FN_INSTANCE(DECLARE)
FN_INSTANCE_OPT(DECLARE)
FN_DEVICE(DECLARE)
FN_DEVICE_OPT(DECLARE)
#undef DECLARE

enum {
    MAX_BUFFERS = 4096, MAX_IMAGES = 16384, MAX_ACCELS = 4096, MAX_PIPELINES = 256,
    SAMPLED_COUNT = 16384, STORAGE_COUNT = 16384, SAMPLER_COUNT = 16, TLAS_COUNT = 2,
    PUSH_BYTES = 128, SLOTS = 2, MAX_BATCHES = 32, MAX_SCOPES = 128, MAX_SWAP = 8, HISTORY = 8,
    MAX_BLOCKS = 256, MAX_BARRIERS = 1024, MAX_BUILDS = 1024,
};
#define BLOCK_BYTES (256ull << 20)
#define DEDICATED_BYTES (64ull << 20)
#define SCOPE_FRAME 0xFFFFFFFFu

/* BufferDesc.flags, ImageDesc.usage and .flags, AccelDesc.kind bits: mirrored in native.blood */
enum { BUFFER_READBACK = 1, BUFFER_DEDICATED = 2 };
enum { IMAGE_SAMPLED = 1, IMAGE_STORAGE = 2, IMAGE_COLOR = 4, IMAGE_DEPTH = 8 };
enum { IMAGE_CUBE = 1, IMAGE_ARRAY = 2, IMAGE_ASYNC = 4, IMAGE_VOLUME = 8 };
enum { ACCEL_BLAS = 0, ACCEL_TLAS = 1, ACCEL_COMPACT = 2, ACCEL_KIND = 0xFF, ACCEL_FAST_BUILD = 0x100, ACCEL_UPDATE = 0x200, ACCEL_ALPHA = 0x400, ACCEL_SNORM16 = 0x800, ACCEL_INDEX16 = 0x1000, ACCEL_ALLOW_COMPACT = 0x2000 };
enum { BUILD_UPDATE = 1 };
enum { TARGET_CLEAR_ONE = 1, TARGET_DEPTH_READ = 2 };
enum { DEPTH_CLAMP = 0x100 };

typedef struct {
    VkDeviceMemory memory;
    uint64_t at, bytes;
    void *map;
    int32_t block; /* -1 dedicated */
} Memory;

typedef struct {
    uint64_t at, bytes;
} Range;
typedef struct {
    VkDeviceMemory memory;
    Range *free;
    uint32_t free_count, free_cap, type;
    uint64_t used;
    bool images;
} Block;

typedef struct {
    VkBuffer h;
    VkDeviceAddress address;
    uint64_t bytes, last;
    Memory mem;
} Buffer;
typedef struct {
    VkImage h;
    VkImageView sampled, *mips, *targets; /* mips: one storage view each. targets: mip + layer * mips */
    Memory mem;
    uint64_t last;
    uint32_t format, w, h_, d, layers, levels, usage, sampled_at, storage_at;
} Image;
typedef struct {
    VkAccelerationStructureKHR h;
    VkDeviceAddress address;
    VkBuffer buffer;
    Memory mem;
    uint64_t last;
    uint32_t kind, count, max_vertex;
    AccelInfo info;
    uint64_t compact_asked; /* the frame that last wrote the query, 0 = none */
} Accel;
typedef struct {
    VkPipeline h;
    uint64_t last;
    uint32_t kind, push;
} Pipeline;

typedef struct {
    uint64_t frame, value[2];
    uint32_t queries, scope_count;
    struct { uint32_t scope, queue, begin, end; } scopes[MAX_SCOPES + MAX_BATCHES];
    bool harvested;
    VkCommandPool pool[2];
    VkCommandBuffer cb[2][MAX_BATCHES];
    VkSemaphore acquired;
    VkQueryPool stamps;
} Slot;

static struct {
    OpenDesc desc;
    DeviceCaps caps;
    VkInstance instance;
    VkDebugUtilsMessengerEXT messenger;
    VkPhysicalDevice gpu;
    VkDevice device;
    VkQueue queue[2];
    uint32_t family[2];
    uint32_t subgroup_min, subgroup_max;
    bool async, debug_names, has_budget, has_fault, has_null, lost, stamps_async;
    char gpu_name[VK_MAX_PHYSICAL_DEVICE_NAME_SIZE];
    uint8_t cache_uuid[VK_UUID_SIZE];
    VkPhysicalDeviceMemoryProperties mem;
    uint32_t scratch_align;
    uint64_t max_allocation;

    SDL_Mutex *lock; /* memory blocks, tables, descriptor writes */
    Block blocks[MAX_BLOCKS];
    uint64_t block_bytes, dedicated_bytes, used_bytes;

    VkSampler samplers[SAMPLER_COUNT];
    VkDescriptorSetLayout set_layout;
    VkDescriptorPool pool;
    VkDescriptorSet set;
    VkPipelineLayout layout;
    VkPipelineCache cache;
    VkQueryPool compact;

    VkSemaphore timeline[2];
    uint64_t submitted[2];
    Slot slot[SLOTS];
    uint64_t frame, completed;
    bool open_frame;
    struct { uint64_t frame, value[2], input; } history[HISTORY];

    /* ring */
    uint64_t ring_bytes; /* per slot */

    /* clock: ns = host + (ticks - device) * period */
    uint64_t cal_device, cal_host;
    double period;
    uint32_t cal_age;
    bool can_calibrate;
    GpuTiming rows[MAX_SCOPES + 2];
    uint32_t row_count;
    uint64_t row_frame;

    /* swapchain */
    VkSurfaceKHR surface;
    VkSwapchainKHR swap;
    VkFormat swap_format;
    uint32_t swap_w, swap_h, swap_count, swap_index;
    VkImage swap_images[MAX_SWAP];
    VkSemaphore swap_done[MAX_SWAP];
    bool swap_dirty, vsync;
    uint32_t present_wait; /* 0 none, 1 VK_KHR_present_wait, 2 VK_KHR_present_wait2 */
    uint64_t refresh_ns;

    /* pacing thread */
    SDL_Thread *pacer;
    SDL_Mutex *pace_lock;
    SDL_Condition *pace_cond;
    uint64_t pace_asked, pace_shown, pace_shown_ns;
    bool pace_stop;
} G;

static Buffer buffers[MAX_BUFFERS]; /* slot 0 is the upload ring */
static Image images[MAX_IMAGES];
static Accel accels[MAX_ACCELS];
static Pipeline pipelines[MAX_PIPELINES];
static atomic_ullong validation_errors;

static const char *vk_text(VkResult r) {
    switch (r) {
    case VK_ERROR_OUT_OF_HOST_MEMORY: return "out of system memory";
    case VK_ERROR_OUT_OF_DEVICE_MEMORY: return "out of video memory";
    case VK_ERROR_DEVICE_LOST: return "device lost";
    case VK_ERROR_SURFACE_LOST_KHR: return "surface lost";
    case VK_ERROR_FORMAT_NOT_SUPPORTED: return "format not supported";
    case VK_ERROR_EXTENSION_NOT_PRESENT: return "extension not present";
    case VK_ERROR_FEATURE_NOT_PRESENT: return "feature not present";
    case VK_ERROR_INITIALIZATION_FAILED: return "initialization failed";
    case VK_ERROR_OUT_OF_DATE_KHR: return "swapchain out of date";
    default: return "Vulkan error";
    }
}

/* What lies at or next to an address that faulted. The driver reports pages, so what starts within one may be meant too. */
static void name_address(uint64_t at) {
    const uint64_t low = (1ull << 48) - 1;
    struct { const char *kind; uint32_t slot; uint64_t from, bytes; } best[2] = {{0}}; /* below, above */
    for (uint32_t i = 0; i < MAX_BUFFERS + MAX_ACCELS; i++) {
        bool b = i < MAX_BUFFERS;
        uint32_t k = b ? i : i - MAX_BUFFERS;
        uint64_t from = (b ? buffers[k].address : accels[k].address) & low, bytes = b ? buffers[k].bytes : accels[k].info.build_bytes;
        if (!from) continue;
        int side = from > (at & low);
        if (best[side].kind && (side ? from >= best[1].from : from <= best[0].from)) continue;
        best[side].kind = b ? "buffer" : "acceleration structure", best[side].slot = k, best[side].from = from, best[side].bytes = bytes;
    }
    for (int k = 0; k < 2; k++) if (best[k].kind) {
        int64_t off = (int64_t)((at & low) - best[k].from);
        ts_say("  %s: %s %u, %llu bytes, starts %lld bytes %s%s", k ? "above" : "below", best[k].kind, best[k].slot, (unsigned long long)best[k].bytes, (long long)(k ? -off : off), k ? "after it" : "before it", !k && (uint64_t)off < best[k].bytes ? ", CONTAINS it" : "");
    }
}

static void device_lost(const char *where) {
    if (G.lost) return;
    G.lost = true;
    ts_fail(ST_LOST, "%s: device lost in frame %llu", where, (unsigned long long)G.frame);
    if (G.has_fault) {
        VkDeviceFaultAddressInfoEXT at[8];
        VkDeviceFaultVendorInfoEXT vendor[8];
        VkDeviceFaultCountsEXT n = {.sType = VK_STRUCTURE_TYPE_DEVICE_FAULT_COUNTS_EXT, .addressInfoCount = 8, .vendorInfoCount = 8};
        VkDeviceFaultInfoEXT f = {.sType = VK_STRUCTURE_TYPE_DEVICE_FAULT_INFO_EXT, .pAddressInfos = at, .pVendorInfos = vendor};
        if (vkGetDeviceFaultInfoEXT(G.device, &n, &f) >= 0) {
            ts_say("fault: %s", f.description);
            for (uint32_t i = 0; i < n.addressInfoCount; i++) {
                ts_say("fault address %llx type %d", (unsigned long long)at[i].reportedAddress, at[i].addressType);
                name_address(at[i].reportedAddress);
            }
        }
    }
    tp_crash_write("device lost");
}

static int32_t vk_fail(VkResult r, const char *what) {
    if (r == VK_ERROR_DEVICE_LOST) {
        device_lost(what);
        return ST_LOST;
    }
    bool memory = r == VK_ERROR_OUT_OF_DEVICE_MEMORY || r == VK_ERROR_OUT_OF_HOST_MEMORY;
    return ts_fail(memory ? ERR_MEMORY : ERR, "%s: %s (%d)", what, vk_text(r), r);
}
#define TRY(call) do { VkResult r_ = (call); if (r_ < 0) return vk_fail(r_, #call); } while (0)
