/* Swapchain, pacing, frame slots, GPU timings. */
#pragma once
#include "gpu_resource.h"

/* ---- pacing thread: turns "frame n reached the screen" into a time stamp ---- */

static int SDLCALL pacer_main(void *user) {
    (void)user;
    SDL_LockMutex(G.pace_lock);
    while (!G.pace_stop) {
        if (G.pace_shown >= G.pace_asked) {
            SDL_WaitCondition(G.pace_cond, G.pace_lock);
            continue;
        }
        uint64_t id = G.pace_shown + 1;
        SDL_UnlockMutex(G.pace_lock);
        const uint64_t slice = 50000000;
        VkResult r;
        if (G.present_wait == 2) {
            VkPresentWait2InfoKHR i = {.sType = VK_STRUCTURE_TYPE_PRESENT_WAIT_2_INFO_KHR, .presentId = id, .timeout = slice};
            r = vkWaitForPresent2KHR(G.device, G.swap, &i);
        } else r = vkWaitForPresentKHR(G.device, G.swap, id, slice);
        uint64_t now = ts_now_ns();
        SDL_LockMutex(G.pace_lock);
        /* An error means this swapchain is on its way out; nobody should wait on it. */
        if (r != VK_TIMEOUT) {
            G.pace_shown = id;
            if (r >= 0) G.pace_shown_ns = now;
            SDL_BroadcastCondition(G.pace_cond);
        }
    }
    SDL_UnlockMutex(G.pace_lock);
    return 0;
}

static void pacer_stop(void) {
    if (!G.pacer) return;
    SDL_LockMutex(G.pace_lock);
    G.pace_stop = true;
    SDL_BroadcastCondition(G.pace_cond);
    SDL_UnlockMutex(G.pace_lock);
    SDL_WaitThread(G.pacer, NULL);
    G.pacer = NULL;
}

static void pacer_start(void) {
    if (!G.present_wait || !G.swap) return;
    G.pace_stop = false;
    G.pace_shown = G.pace_asked = G.frame;
    G.pacer = SDL_CreateThread(pacer_main, "pacer", NULL);
}

/* ---- swapchain ---- */

static void swap_free(void) {
    pacer_stop();
    for (uint32_t i = 0; i < G.swap_count; i++) vkDestroySemaphore(G.device, G.swap_done[i], NULL);
    G.swap_count = 0;
    if (G.swap) vkDestroySwapchainKHR(G.device, G.swap, NULL);
    G.swap = VK_NULL_HANDLE;
}

/* ST_SKIP while the window has no area. The device must be idle. */
static int32_t swap_make(void) {
    pacer_stop();
    int pw = 0, ph = 0;
    SDL_GetWindowSizeInPixels(tp_window(), &pw, &ph);
    VkSurfaceCapabilitiesKHR c;
    bool can2 = false;
    if (vkGetPhysicalDeviceSurfaceCapabilities2KHR && G.present_wait == 2) {
        VkSurfaceCapabilitiesPresentWait2KHR w2 = {.sType = VK_STRUCTURE_TYPE_SURFACE_CAPABILITIES_PRESENT_WAIT_2_KHR};
        VkSurfaceCapabilitiesPresentId2KHR i2 = {.sType = VK_STRUCTURE_TYPE_SURFACE_CAPABILITIES_PRESENT_ID_2_KHR, .pNext = &w2};
        VkSurfaceCapabilities2KHR c2 = {.sType = VK_STRUCTURE_TYPE_SURFACE_CAPABILITIES_2_KHR, .pNext = &i2};
        VkPhysicalDeviceSurfaceInfo2KHR si = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SURFACE_INFO_2_KHR, .surface = G.surface};
        TRY(vkGetPhysicalDeviceSurfaceCapabilities2KHR(G.gpu, &si, &c2));
        c = c2.surfaceCapabilities;
        can2 = w2.presentWait2Supported && i2.presentId2Supported;
    } else TRY(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(G.gpu, G.surface, &c));
    if (G.present_wait == 2 && !can2) G.present_wait = vkWaitForPresentKHR ? 1 : 0;
    G.caps.present_wait = G.present_wait;

    VkExtent2D e = c.currentExtent;
    if (e.width == UINT32_MAX) e = (VkExtent2D){SDL_clamp((uint32_t)pw, c.minImageExtent.width, c.maxImageExtent.width), SDL_clamp((uint32_t)ph, c.minImageExtent.height, c.maxImageExtent.height)};
    if (!e.width || !e.height || !pw || !ph) return ST_SKIP;

    VkSurfaceFormatKHR f[64];
    uint32_t n = COUNT(f);
    if (vkGetPhysicalDeviceSurfaceFormatsKHR(G.gpu, G.surface, &n, f) < 0 || !n) return ts_fail(ERR, "the window offers no surface format");
    VkSurfaceFormatKHR pick = {0};
    for (uint32_t i = 0; i < n; i++)
        if ((f[i].format == VK_FORMAT_B8G8R8A8_UNORM || f[i].format == VK_FORMAT_R8G8B8A8_UNORM) && f[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR && !pick.format) pick = f[i];
    if (!pick.format) return ts_fail(ERR_UNSUPPORTED, "the window offers no 8-bit unorm sRGB surface");

    VkPresentModeKHR modes[8], mode = VK_PRESENT_MODE_FIFO_KHR;
    n = COUNT(modes);
    vkGetPhysicalDeviceSurfacePresentModesKHR(G.gpu, G.surface, &n, modes);
    for (uint32_t i = 0; i < n && !G.vsync; i++)
        if (modes[i] == VK_PRESENT_MODE_IMMEDIATE_KHR || (modes[i] == VK_PRESENT_MODE_MAILBOX_KHR && mode == VK_PRESENT_MODE_FIFO_KHR)) mode = modes[i];

    uint32_t want = c.minImageCount > 3 ? c.minImageCount : 3;
    if (c.maxImageCount && want > c.maxImageCount) want = c.maxImageCount;
    VkSwapchainKHR old = G.swap;
    VkSwapchainCreateInfoKHR ci = {
        .sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR, .surface = G.surface, .minImageCount = want, .imageFormat = pick.format, .imageColorSpace = pick.colorSpace,
        .flags = G.present_wait == 2 ? VK_SWAPCHAIN_CREATE_PRESENT_ID_2_BIT_KHR | VK_SWAPCHAIN_CREATE_PRESENT_WAIT_2_BIT_KHR : 0,
        .imageExtent = e, .imageArrayLayers = 1, .imageUsage = VK_IMAGE_USAGE_TRANSFER_DST_BIT, .imageSharingMode = VK_SHARING_MODE_EXCLUSIVE,
        .preTransform = c.currentTransform, .compositeAlpha = c.supportedCompositeAlpha & VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR ? VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR : VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR,
        .presentMode = mode, .clipped = VK_TRUE, .oldSwapchain = old,
    };
    VkSwapchainKHR fresh;
    VkResult r = vkCreateSwapchainKHR(G.device, &ci, NULL, &fresh);
    if (r != VK_SUCCESS) return vk_fail(r, "vkCreateSwapchainKHR");
    swap_free();
    G.swap = fresh;
    G.swap_format = pick.format;
    G.swap_w = e.width;
    G.swap_h = e.height;
    n = MAX_SWAP;
    r = vkGetSwapchainImagesKHR(G.device, G.swap, &n, G.swap_images);
    if (r != VK_SUCCESS) return ts_fail(ERR, "the driver made more than %d swapchain images", MAX_SWAP);
    for (G.swap_count = 0; G.swap_count < n; G.swap_count++) {
        VkSemaphoreCreateInfo si = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        TRY(vkCreateSemaphore(G.device, &si, NULL, &G.swap_done[G.swap_count]));
    }
    const SDL_DisplayMode *dm = SDL_GetCurrentDisplayMode(SDL_GetDisplayForWindow(tp_window()));
    G.refresh_ns = dm && dm->refresh_rate > 1 ? (uint64_t)(1e9 / (double)dm->refresh_rate) : 16666667;
    G.swap_dirty = false;
    pacer_start();
    ts_say("swapchain %ux%u, %u images, present mode %d, present_wait %u, %.2f Hz", e.width, e.height, n, mode, G.present_wait, 1e9 / (double)G.refresh_ns);
    return ST_OK;
}

/* ---- frames ---- */

static int32_t frames_make(void) {
    VkSemaphoreTypeCreateInfo ti = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO, .semaphoreType = VK_SEMAPHORE_TYPE_TIMELINE};
    VkSemaphoreCreateInfo tl = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO, .pNext = &ti}, bin = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    for (int q = 0; q < 2; q++) TRY(vkCreateSemaphore(G.device, &tl, NULL, &G.timeline[q]));
    for (int i = 0; i < SLOTS; i++) {
        Slot *s = &G.slot[i];
        s->harvested = true;
        TRY(vkCreateSemaphore(G.device, &bin, NULL, &s->acquired));
        for (int q = 0; q < 2; q++) {
            VkCommandPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT, .queueFamilyIndex = G.family[q]};
            TRY(vkCreateCommandPool(G.device, &pi, NULL, &s->pool[q]));
            VkCommandBufferAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = s->pool[q], .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = MAX_BATCHES};
            TRY(vkAllocateCommandBuffers(G.device, &ai, s->cb[q]));
        }
        VkQueryPoolCreateInfo qi = {.sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO, .queryType = VK_QUERY_TYPE_TIMESTAMP, .queryCount = 2 * (MAX_SCOPES + MAX_BATCHES)};
        TRY(vkCreateQueryPool(G.device, &qi, NULL, &s->stamps));
        vkResetQueryPool(G.device, s->stamps, 0, qi.queryCount);
    }
    return ST_OK;
}

static void find_completed(void) {
    uint64_t v[2] = {0};
    for (int q = 0; q < 2; q++)
        if (vkGetSemaphoreCounterValue(G.device, G.timeline[q], &v[q]) != VK_SUCCESS) return;
    for (int i = 0; i < HISTORY; i++)
        if (G.history[i].frame > G.completed && G.history[i].value[0] <= v[0] && G.history[i].value[1] <= v[1]) G.completed = G.history[i].frame;
}

/* Turns a finished slot's queries into rows on the host clock. */
static void harvest(Slot *s) {
    s->harvested = true;
    static uint64_t t[2 * (MAX_SCOPES + MAX_BATCHES)];
    if (!s->queries || vkGetQueryPoolResults(G.device, s->stamps, 0, s->queries, sizeof t, t, sizeof *t, VK_QUERY_RESULT_64_BIT) != VK_SUCCESS) return;
    G.row_count = 0;
    GpuTiming whole[2] = {{SCOPE_FRAME, 0, UINT64_MAX, 0}, {SCOPE_FRAME, 1, UINT64_MAX, 0}};
    for (uint32_t i = 0; i < s->scope_count; i++) {
        GpuTiming r = {s->scopes[i].scope, s->scopes[i].queue, tick_ns(t[s->scopes[i].begin]), tick_ns(t[s->scopes[i].end])};
        if (r.scope != SCOPE_FRAME) {
            G.rows[G.row_count++] = r;
            continue;
        }
        GpuTiming *w = &whole[r.queue];
        if (r.begin_ns < w->begin_ns) w->begin_ns = r.begin_ns;
        if (r.end_ns > w->end_ns) w->end_ns = r.end_ns;
    }
    for (int q = 0; q < 2; q++)
        if (whole[q].end_ns) G.rows[G.row_count++] = whole[q];
    G.row_frame = s->frame;
}

/* Rows of the newest finished frame; the last one or two have scope SCOPE_FRAME and span a whole queue. */
uint64_t ts_timings(GpuTiming *rows, size_t n) {
    if (n > G.row_count) n = G.row_count;
    if (n) memcpy(rows, G.rows, n * sizeof *rows);
    return n;
}
/* The frame those rows belong to, 0 before the first. */
uint64_t ts_timings_frame(void) { return G.row_frame; }

static int32_t wait_frame(const uint64_t value[2]) {
    VkSemaphoreWaitInfo w = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO, .semaphoreCount = 2, .pSemaphores = G.timeline, .pValues = value};
    VkResult r = vkWaitSemaphores(G.device, &w, 10000000000ull);
    if (r == VK_TIMEOUT) {
        device_lost("the GPU did not finish a frame in 10 s");
        return ST_LOST;
    }
    return r == VK_SUCCESS ? ST_OK : vk_fail(r, "vkWaitSemaphores");
}

/* Waits for all submitted work. Afterwards every frame so far counts as completed. */
int32_t ts_idle(void) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    if (G.lost) return ST_LOST;
    int32_t r = wait_frame(G.submitted);
    if (!r) find_completed();
    return r;
}

/* Replaces the upload ring; between frames only. Loading wants 64 MB per slot, play 16. */
int32_t ts_ring(uint32_t mb) {
    if (G.open_frame) return ts_fail(ERR_ARG, "ring: a frame is open");
    int32_t r = ts_idle();
    if (r) return r;
    SDL_LockMutex(G.lock);
    buffer_free(&buffers[0]);
    r = ring_make(mb);
    SDL_UnlockMutex(G.lock);
    return r;
}

/* On or off, applied at the next frame. */
void ts_vsync(uint32_t on) {
    if (G.vsync != (on != 0)) G.swap_dirty = true;
    G.vsync = on != 0;
}

static void fill_size(FrameInfo *info) {
    info->width = G.surface ? G.swap_w : G.desc.width;
    info->height = G.surface ? G.swap_h : G.desc.height;
}

/* 0: a frame is open and must be submitted. 1: nothing to draw to now. 2: new size in info, call again. 3: lost. */
int32_t ts_begin_frame(FrameInfo *info) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    if (G.lost) return ST_LOST;
    if (G.open_frame) return ts_fail(ERR_ARG, "begin_frame: the last frame was not submitted");
    *info = (FrameInfo){.completed_frame = G.completed, .refresh_ns = G.refresh_ns, .frame = G.frame};
    fill_size(info);
    if (G.surface && tp_take_resized()) {
        int w = 0, h = 0;
        SDL_GetWindowSizeInPixels(tp_window(), &w, &h);
        if ((uint32_t)w != G.swap_w || (uint32_t)h != G.swap_h) G.swap_dirty = true;
    }
    if (G.surface && (G.swap_dirty || !G.swap)) {
        int32_t r = ts_idle();
        if (r) return r;
        /* Presents are not covered by the timeline. */
        vkDeviceWaitIdle(G.device);
        uint32_t w = G.swap_w, h = G.swap_h;
        r = swap_make();
        if (r == ST_SKIP) SDL_Delay(10);
        if (r) return r;
        fill_size(info);
        info->completed_frame = G.completed;
        if (w != G.swap_w || h != G.swap_h) return ST_RESIZED;
    }
    uint64_t n = G.frame + 1;
    Slot *s = &G.slot[n % SLOTS];

    /* At most one finished frame may queue for the screen. */
    if (G.pacer && n > 2) {
        SDL_LockMutex(G.pace_lock);
        uint64_t end = ts_now_ns() + 100000000;
        while (G.pace_shown + 2 < n && ts_now_ns() < end) SDL_WaitConditionTimeout(G.pace_cond, G.pace_lock, 20);
        SDL_UnlockMutex(G.pace_lock);
    }
    int32_t r = wait_frame(s->value);
    if (r) return r;
    find_completed();
    if (++G.cal_age > 120) calibrate();
    for (uint64_t f = n > SLOTS ? n - SLOTS : 1; f < n; f++) {
        Slot *o = &G.slot[f % SLOTS];
        if (!o->harvested && o->frame == f && f <= G.completed) harvest(o);
    }

    if (G.surface) {
        VkResult a = vkAcquireNextImageKHR(G.device, G.swap, 100000000, s->acquired, VK_NULL_HANDLE, &G.swap_index);
        if (a == VK_TIMEOUT || a == VK_NOT_READY) return ST_SKIP;
        if (a == VK_ERROR_OUT_OF_DATE_KHR) {
            G.swap_dirty = true;
            return ST_SKIP;
        }
        if (a == VK_SUBOPTIMAL_KHR) G.swap_dirty = true;
        else if (a != VK_SUCCESS) return vk_fail(a, "vkAcquireNextImageKHR");
    }
    /* The slot is ours only from here on: a skipped frame must leave it alone. */
    for (int q = 0; q < 2; q++) TRY(vkResetCommandPool(G.device, s->pool[q], 0));
    if (s->queries) vkResetQueryPool(G.device, s->stamps, 0, s->queries);
    s->queries = s->scope_count = 0;
    G.frame = n;
    G.open_frame = true;

    info->frame = n;
    info->completed_frame = G.completed;
    info->slot = (uint32_t)(n % SLOTS);
    if (G.pacer) {
        SDL_LockMutex(G.pace_lock);
        uint64_t shown = G.pace_shown;
        info->last_present_ns = G.pace_shown_ns;
        SDL_UnlockMutex(G.pace_lock);
        if (G.history[shown % HISTORY].frame == shown) info->last_input_id = G.history[shown % HISTORY].input;
        if (info->last_present_ns) info->target_present_ns = info->last_present_ns + (n - shown) * G.refresh_ns;
    }
    uint64_t now = ts_now_ns();
    if (info->target_present_ns < now) info->target_present_ns = now + G.refresh_ns;
    return ST_OK;
}
