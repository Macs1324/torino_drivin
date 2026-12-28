/* Vulkan 1.3 behind one flat command stream. One device, one window. The parts are headers so the build stays one object. */
#include "gpu_stream.h"

void ts_close(void) {
    if (G.device) {
        if (!G.lost) {
            vkDeviceWaitIdle(G.device);
            G.completed = G.frame;
            ts_save_pipelines();
        }
        swap_free();
        for (uint32_t i = 0; i < MAX_PIPELINES; i++) if (pipelines[i].h) vkDestroyPipeline(G.device, pipelines[i].h, NULL);
        for (uint32_t i = 0; i < MAX_ACCELS; i++) if (accels[i].h) accel_free(&accels[i]);
        for (uint32_t i = 0; i < MAX_IMAGES; i++) if (images[i].h) image_free(&images[i]);
        for (uint32_t i = 0; i < MAX_BUFFERS; i++) if (buffers[i].h) buffer_free(&buffers[i]);
        for (int i = 0; i < SLOTS; i++) {
            Slot *s = &G.slot[i];
            if (s->acquired) vkDestroySemaphore(G.device, s->acquired, NULL);
            if (s->stamps) vkDestroyQueryPool(G.device, s->stamps, NULL);
            for (int q = 0; q < 2; q++) if (s->pool[q]) vkDestroyCommandPool(G.device, s->pool[q], NULL);
        }
        for (int q = 0; q < 2; q++) if (G.timeline[q]) vkDestroySemaphore(G.device, G.timeline[q], NULL);
        if (G.compact) vkDestroyQueryPool(G.device, G.compact, NULL);
        if (G.cache) vkDestroyPipelineCache(G.device, G.cache, NULL);
        if (G.layout) vkDestroyPipelineLayout(G.device, G.layout, NULL);
        if (G.pool) vkDestroyDescriptorPool(G.device, G.pool, NULL);
        if (G.set_layout) vkDestroyDescriptorSetLayout(G.device, G.set_layout, NULL);
        for (int i = 0; i < SAMPLER_COUNT; i++) if (G.samplers[i]) vkDestroySampler(G.device, G.samplers[i], NULL);
        for (int i = 0; i < MAX_BLOCKS; i++) {
            if (G.blocks[i].memory) vkFreeMemory(G.device, G.blocks[i].memory, NULL);
            free(G.blocks[i].free);
        }
        vkDestroyDevice(G.device, NULL);
    }
    if (G.surface) SDL_Vulkan_DestroySurface(G.instance, G.surface, NULL);
    if (G.messenger) vkDestroyDebugUtilsMessengerEXT(G.instance, G.messenger, NULL);
    if (G.instance) vkDestroyInstance(G.instance, NULL);
    if (G.lock) SDL_DestroyMutex(G.lock);
    if (G.pace_lock) SDL_DestroyMutex(G.pace_lock);
    if (G.pace_cond) SDL_DestroyCondition(G.pace_cond);
    memset(&G, 0, sizeof G);
    memset(pipelines, 0, sizeof pipelines);
    tp_close();
}

static int32_t open_gpu(void) {
    int32_t r = load_instance();
    if (r) return r;
    if (tp_window() && !(G.desc.flags & OPEN_HEADLESS) && !SDL_Vulkan_CreateSurface(tp_window(), G.instance, NULL, &G.surface)) return ts_fail(ERR, "SDL_Vulkan_CreateSurface: %s", SDL_GetError());
    if ((r = create_device())) return r;
    if ((r = create_bindings())) return r;
    if ((r = ring_make(G.desc.ring_mb))) return r;
    if ((r = frames_make())) return r;
    G.refresh_ns = 16666667;
    if (G.surface && (r = swap_make()) == ST_SKIP) r = ST_OK;
    return r;
}

/* Negative on failure, with everything released again. ERR_UNSUPPORTED means: tell the player, exit 3. */
int32_t ts_open(const uint8_t *title, size_t title_len, const OpenDesc *d, DeviceCaps *caps) {
    if (G.instance) return ts_fail(ERR_ARG, "the bridge is already open");
    if (!d->width || !d->height || d->width > 16384 || d->height > 16384) return ts_fail(ERR_ARG, "open: size %ux%u", d->width, d->height);
    G.desc = *d;
    G.vsync = !(d->flags & OPEN_NO_VSYNC);
    atomic_store(&validation_errors, 0);
    char name[256];
    int32_t r = tp_open(tp_text(name, sizeof name, title, title_len), d);
    if (!r) {
        G.lock = SDL_CreateMutex();
        G.pace_lock = SDL_CreateMutex();
        G.pace_cond = SDL_CreateCondition();
        r = open_gpu();
    }
    if (r) {
        ts_close();
        return r;
    }
    *caps = G.caps;
    ts_say("%s, Vulkan %u.%u, %llu MB, async %u%s", G.gpu_name, VK_API_VERSION_MAJOR(G.caps.api), VK_API_VERSION_MINOR(G.caps.api), (unsigned long long)(G.caps.vram_bytes >> 20), G.async, G.surface ? "" : ", headless");
    return ST_OK;
}

/* The GPU's name for the settings screen and the perf files. */
uint64_t ts_gpu_name(uint8_t *out, size_t n) {
    size_t len = strlen(G.gpu_name);
    if (len > n) len = n;
    if (len) memcpy(out, G.gpu_name, len);
    return len;
}

/* Warnings and errors from the validation layer since open. */
uint64_t ts_validation_count(void) { return atomic_load(&validation_errors); }
