/* Memory blocks, buffers, images, acceleration structures, pipelines, and the one descriptor set. */
#pragma once
#include "gpu_device.h"

/* ---- memory. G.lock is held by the caller. ---- */

static int32_t memory_type(uint32_t bits, VkMemoryPropertyFlags want, VkMemoryPropertyFlags avoid) {
    for (uint32_t i = 0; i < G.mem.memoryTypeCount; i++) {
        VkMemoryPropertyFlags f = G.mem.memoryTypes[i].propertyFlags;
        if (bits >> i & 1 && (f & want) == want && !(f & avoid)) return (int32_t)i;
    }
    return -1;
}

static VkResult allocate(uint64_t bytes, uint32_t type, bool addressed, const void *dedicated, VkDeviceMemory *out) {
    VkMemoryAllocateFlagsInfo fi = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO, .pNext = dedicated, .flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT};
    VkMemoryAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .pNext = addressed ? &fi : dedicated, .allocationSize = bytes, .memoryTypeIndex = type};
    if (bytes > G.max_allocation) return VK_ERROR_OUT_OF_DEVICE_MEMORY;
    return vkAllocateMemory(G.device, &ai, NULL, out);
}

static bool range_insert(Block *b, uint32_t i, Range r) {
    if (b->free_count == b->free_cap) {
        uint32_t cap = b->free_cap ? b->free_cap * 2 : 64;
        Range *p = realloc(b->free, cap * sizeof *p);
        if (!p) return false;
        b->free = p;
        b->free_cap = cap;
    }
    memmove(b->free + i + 1, b->free + i, (b->free_count - i) * sizeof *b->free);
    b->free[i] = r;
    b->free_count++;
    return true;
}

/* First fit over ranges sorted by offset. */
static bool block_take(Block *b, uint64_t bytes, uint64_t align, uint64_t *at) {
    for (uint32_t i = 0; i < b->free_count; i++) {
        Range r = b->free[i];
        uint64_t a = (r.at + align - 1) & ~(align - 1);
        if (a + bytes > r.at + r.bytes) continue;
        Range before = {r.at, a - r.at}, after = {a + bytes, r.at + r.bytes - a - bytes};
        if (before.bytes && after.bytes) {
            if (!range_insert(b, i + 1, after)) return false;
            b->free[i] = before;
        } else if (before.bytes || after.bytes) {
            b->free[i] = before.bytes ? before : after;
        } else {
            memmove(b->free + i, b->free + i + 1, (b->free_count - i - 1) * sizeof *b->free);
            b->free_count--;
        }
        b->used += bytes;
        *at = a;
        return true;
    }
    return false;
}

static void block_give(Block *b, uint64_t at, uint64_t bytes) {
    uint32_t i = 0;
    while (i < b->free_count && b->free[i].at < at) i++;
    bool left = i && b->free[i - 1].at + b->free[i - 1].bytes == at;
    bool right = i < b->free_count && at + bytes == b->free[i].at;
    if (left && right) {
        b->free[i - 1].bytes += bytes + b->free[i].bytes;
        memmove(b->free + i, b->free + i + 1, (b->free_count - i - 1) * sizeof *b->free);
        b->free_count--;
    } else if (left) b->free[i - 1].bytes += bytes;
    else if (right) b->free[i] = (Range){at, bytes + b->free[i].bytes};
    else range_insert(b, i, (Range){at, bytes});
    b->used -= bytes;
}

static void memory_free(Memory *m) {
    if (!m->memory) return;
    if (m->block < 0) {
        vkFreeMemory(G.device, m->memory, NULL);
        G.dedicated_bytes -= m->bytes;
    } else {
        Block *b = &G.blocks[m->block];
        block_give(b, m->at, m->bytes);
        /* Keep one empty block per kind, so load and unload do not thrash the driver. */
        if (!b->used)
            for (uint32_t i = 0; i < MAX_BLOCKS; i++) {
                Block *o = &G.blocks[i];
                if (o == b || !o->memory || o->used || o->type != b->type || o->images != b->images) continue;
                vkFreeMemory(G.device, b->memory, NULL);
                free(b->free);
                *b = (Block){0};
                G.block_bytes -= BLOCK_BYTES;
                break;
            }
    }
    G.used_bytes -= m->bytes;
    *m = (Memory){0};
}

/* Device-local memory from a block, or its own allocation when `dedicated` is set or it is large. */
static int32_t memory_get(VkMemoryRequirements r, bool images, const void *dedicated, bool alone, Memory *m) {
    int32_t type = memory_type(r.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
    if (type < 0) type = memory_type(r.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0);
    if (type < 0) return ts_fail(ERR_MEMORY, "no device-local memory type");
    *m = (Memory){.bytes = r.size, .block = -1};
    if (!alone && r.size <= DEDICATED_BYTES) {
        int32_t empty = -1;
        for (int32_t i = 0; i < MAX_BLOCKS; i++) {
            Block *b = &G.blocks[i];
            if (!b->memory) {
                if (empty < 0) empty = i;
                continue;
            }
            if (b->type == (uint32_t)type && b->images == images && block_take(b, r.size, r.alignment, &m->at)) {
                m->memory = b->memory;
                m->block = i;
                G.used_bytes += r.size;
                return ST_OK;
            }
        }
        VkDeviceMemory fresh;
        if (empty >= 0 && allocate(BLOCK_BYTES, (uint32_t)type, !images, NULL, &fresh) == VK_SUCCESS) {
            Block *b = &G.blocks[empty];
            *b = (Block){.memory = fresh, .type = (uint32_t)type, .images = images};
            range_insert(b, 0, (Range){0, BLOCK_BYTES});
            G.block_bytes += BLOCK_BYTES;
            block_take(b, r.size, r.alignment, &m->at);
            m->memory = fresh;
            m->block = empty;
            G.used_bytes += r.size;
            return ST_OK;
        }
        /* No room for a whole block: a small allocation may still fit. */
    }
    VkResult e = allocate(r.size, (uint32_t)type, !images, dedicated, &m->memory);
    if (e != VK_SUCCESS) return vk_fail(e, "vkAllocateMemory");
    G.dedicated_bytes += r.size;
    G.used_bytes += r.size;
    return ST_OK;
}

/* ---- buffers ---- */

static const VkBufferUsageFlags buffer_usage =
    VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT |
    VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT | VK_BUFFER_USAGE_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT_KHR;

static VkResult raw_buffer(uint64_t bytes, VkBufferUsageFlags usage, VkBuffer *h, VkMemoryRequirements *r) {
    VkBufferCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = bytes, .usage = usage, .sharingMode = VK_SHARING_MODE_EXCLUSIVE};
    if (G.async) ci.sharingMode = VK_SHARING_MODE_CONCURRENT, ci.queueFamilyIndexCount = 2, ci.pQueueFamilyIndices = G.family;
    VkResult e = vkCreateBuffer(G.device, &ci, NULL, h);
    if (e != VK_SUCCESS) return e;
    VkBufferMemoryRequirementsInfo2 ri = {.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_REQUIREMENTS_INFO_2, .buffer = *h};
    VkMemoryRequirements2 r2 = {.sType = VK_STRUCTURE_TYPE_MEMORY_REQUIREMENTS_2};
    vkGetBufferMemoryRequirements2(G.device, &ri, &r2);
    *r = r2.memoryRequirements;
    return e;
}

static VkResult bind_buffer(VkBuffer h, const Memory *m) {
    VkBindBufferMemoryInfo b = {.sType = VK_STRUCTURE_TYPE_BIND_BUFFER_MEMORY_INFO, .buffer = h, .memory = m->memory, .memoryOffset = m->at};
    return vkBindBufferMemory2(G.device, 1, &b);
}

static VkDeviceAddress address_of(VkBuffer h) {
    VkBufferDeviceAddressInfo i = {.sType = VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO, .buffer = h};
    return vkGetBufferDeviceAddress(G.device, &i);
}

static void buffer_free(Buffer *b) {
    if (b->h) vkDestroyBuffer(G.device, b->h, NULL);
    memory_free(&b->mem);
    *b = (Buffer){0};
}

/* Mapped memory of its own. `types` lists property sets, best first. */
static int32_t mapped_buffer(Buffer *b, uint64_t bytes, const VkMemoryPropertyFlags *types, size_t n) {
    VkMemoryRequirements r;
    VkResult e = raw_buffer(bytes, buffer_usage, &b->h, &r);
    if (e != VK_SUCCESS) return vk_fail(e, "vkCreateBuffer");
    b->bytes = bytes;
    b->mem = (Memory){.bytes = r.size, .block = -1};
    e = VK_ERROR_OUT_OF_HOST_MEMORY;
    for (size_t i = 0; i < n && e != VK_SUCCESS; i++) {
        int32_t t = memory_type(r.memoryTypeBits, types[i] | VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, 0);
        if (t >= 0) e = allocate(r.size, (uint32_t)t, true, NULL, &b->mem.memory);
    }
    if (e != VK_SUCCESS) {
        b->mem = (Memory){0};
        buffer_free(b);
        return vk_fail(e, "mapped memory");
    }
    G.dedicated_bytes += r.size;
    G.used_bytes += r.size;
    e = bind_buffer(b->h, &b->mem);
    if (e == VK_SUCCESS) e = vkMapMemory(G.device, b->mem.memory, 0, VK_WHOLE_SIZE, 0, &b->mem.map);
    if (e != VK_SUCCESS) {
        buffer_free(b);
        return vk_fail(e, "vkMapMemory");
    }
    b->address = address_of(b->h);
    return ST_OK;
}

#define LOCKED(expr) ({ SDL_LockMutex(G.lock); int32_t r_ = (expr); SDL_UnlockMutex(G.lock); r_; })

static int32_t buffer_create(uint32_t slot, const BufferDesc *d) {
    if (!slot || slot >= MAX_BUFFERS) return ts_fail(ERR_ARG, "buffer slot %u is outside 1..%u", slot, MAX_BUFFERS - 1);
    Buffer *b = &buffers[slot];
    if (b->h) return ts_fail(ERR_ARG, "buffer slot %u is in use", slot);
    if (!d->bytes || d->usage) return ts_fail(ERR_ARG, "buffer %u: bytes must be positive and usage 0", slot);
    if (d->flags & BUFFER_READBACK) {
        static const VkMemoryPropertyFlags t[] = {VK_MEMORY_PROPERTY_HOST_CACHED_BIT, 0};
        return mapped_buffer(b, d->bytes, t, COUNT(t));
    }
    VkMemoryRequirements r;
    VkResult e = raw_buffer(d->bytes, buffer_usage, &b->h, &r);
    if (e != VK_SUCCESS) return vk_fail(e, "vkCreateBuffer");
    int32_t s = memory_get(r, false, NULL, d->flags & BUFFER_DEDICATED, &b->mem);
    if (!s && (e = bind_buffer(b->h, &b->mem)) != VK_SUCCESS) s = vk_fail(e, "vkBindBufferMemory2");
    if (s) {
        buffer_free(b);
        return s;
    }
    b->bytes = d->bytes;
    b->address = address_of(b->h);
    return ST_OK;
}

/* Any thread. address[0] receives the device address. */
int32_t ts_buffer_create(uint32_t slot, const BufferDesc *d, uint64_t *address, size_t n) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    int32_t r = LOCKED(buffer_create(slot, d));
    if (!r && n) address[0] = buffers[slot].address;
    return r;
}

/* Slot 0 is the ring region of the frame being built, valid between begin_frame and submit. */
uint64_t ts_address(uint32_t slot) {
    if (!slot) return buffers[0].address + G.frame % SLOTS * G.ring_bytes;
    return slot < MAX_BUFFERS ? buffers[slot].address : 0;
}

int32_t ts_readback(uint32_t slot, uint64_t offset, uint8_t *out, size_t n) {
    if (!slot || slot >= MAX_BUFFERS || !buffers[slot].h || !buffers[slot].mem.map) return ts_fail(ERR_ARG, "readback: buffer %u was not made with BUFFER_READBACK", slot);
    Buffer *b = &buffers[slot];
    if (offset > b->bytes || n > b->bytes - offset) return ts_fail(ERR_ARG, "readback: %llu + %zu is past the end of buffer %u", (unsigned long long)offset, n, slot);
    if (b->last > G.completed) return ts_fail(ERR_IN_USE, "readback: frame %llu still writes buffer %u", (unsigned long long)b->last, slot);
    if (n) memcpy(out, (const uint8_t *)b->mem.map + offset, n);
    return ST_OK;
}

/* Any thread, disjoint ranges. Goes to the open frame's ring region. */
int32_t ts_upload(uint64_t offset, const uint8_t *bytes, size_t n) {
    if (!G.open_frame) return ts_fail(ERR_ARG, "upload outside a frame");
    if (offset > G.ring_bytes || n > G.ring_bytes - offset) return ts_fail(ERR_ARG, "upload: %llu + %zu does not fit the %llu byte ring", (unsigned long long)offset, n, (unsigned long long)G.ring_bytes);
    if (n) memcpy((uint8_t *)buffers[0].mem.map + G.frame % SLOTS * G.ring_bytes + offset, bytes, n);
    return ST_OK;
}

static int32_t ring_make(uint32_t mb) {
    if (!mb) mb = 16;
    if (mb > 512) return ts_fail(ERR_ARG, "ring of %u MB", mb);
    G.ring_bytes = (uint64_t)mb << 20;
    /* A small ring goes into the 256 MB window of video memory, so shaders read constants at full speed. */
    static const VkMemoryPropertyFlags small[] = {VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0}, big[] = {0};
    return mb <= 32 ? mapped_buffer(&buffers[0], G.ring_bytes * SLOTS, small, 2) : mapped_buffer(&buffers[0], G.ring_bytes * SLOTS, big, 1);
}

/* ---- images ---- */

typedef struct {
    VkFormat vk;
    uint8_t bytes, block, kind; /* kind: 0 float or unorm, 1 uint, 2 depth, 3 sRGB */
} Format;
static const Format formats[] = {
    [TS_FMT_NONE] = {VK_FORMAT_UNDEFINED, 0, 1, 0},
    [TS_FMT_RGBA8] = {VK_FORMAT_R8G8B8A8_UNORM, 4, 1, 0},
    [TS_FMT_RGBA8_SRGB] = {VK_FORMAT_R8G8B8A8_SRGB, 4, 1, 3},
    [TS_FMT_RGB10A2] = {VK_FORMAT_A2B10G10R10_UNORM_PACK32, 4, 1, 0},
    [TS_FMT_RGBA16F] = {VK_FORMAT_R16G16B16A16_SFLOAT, 8, 1, 0},
    [TS_FMT_RG16F] = {VK_FORMAT_R16G16_SFLOAT, 4, 1, 0},
    [TS_FMT_R16F] = {VK_FORMAT_R16_SFLOAT, 2, 1, 0},
    [TS_FMT_R32F] = {VK_FORMAT_R32_SFLOAT, 4, 1, 0},
    [TS_FMT_R32U] = {VK_FORMAT_R32_UINT, 4, 1, 1},
    [TS_FMT_RG32U] = {VK_FORMAT_R32G32_UINT, 8, 1, 1},
    [TS_FMT_D32F] = {VK_FORMAT_D32_SFLOAT, 4, 1, 2},
    [TS_FMT_D16] = {VK_FORMAT_D16_UNORM, 2, 1, 2},
    [TS_FMT_BC7] = {VK_FORMAT_BC7_UNORM_BLOCK, 16, 4, 0},
    [TS_FMT_BC7_SRGB] = {VK_FORMAT_BC7_SRGB_BLOCK, 16, 4, 3},
    [TS_FMT_BC5] = {VK_FORMAT_BC5_UNORM_BLOCK, 16, 4, 0},
    [TS_FMT_BC4] = {VK_FORMAT_BC4_UNORM_BLOCK, 8, 4, 0},
    [TS_FMT_BC6H] = {VK_FORMAT_BC6H_UFLOAT_BLOCK, 16, 4, 0},
    [TS_FMT_R8] = {VK_FORMAT_R8_UNORM, 1, 1, 0},
    [TS_FMT_RG8] = {VK_FORMAT_R8G8_UNORM, 2, 1, 0},
    [TS_FMT_RGBA32F] = {VK_FORMAT_R32G32B32A32_SFLOAT, 16, 1, 0},
};

static bool is_depth(uint32_t format) { return formats[format].kind == 2; }
static VkImageAspectFlags aspect(uint32_t format) { return is_depth(format) ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT; }
static uint32_t at_least_1(uint32_t x) { return x ? x : 1; }

/* Elements that name no image read as zero and swallow writes. Without this a shader that samples a slot after its image
   went, or one never filled, reads through a stale address and takes the GPU down. */
static void unbind(VkDescriptorType type, uint32_t from, uint32_t n) {
    if (!G.has_null || !G.set) return;
    static const VkDescriptorImageInfo none[256];
    for (uint32_t k; n; from += k, n -= k) {
        k = n < COUNT(none) ? n : COUNT(none);
        VkWriteDescriptorSet w = {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = G.set, .dstBinding = type == VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, .dstArrayElement = from, .descriptorCount = k, .descriptorType = type, .pImageInfo = none};
        vkUpdateDescriptorSets(G.device, 1, &w, 0, NULL);
    }
}

static void image_free(Image *m) {
    if (m->sampled) unbind(VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, m->sampled_at, 1);
    if (m->mips) unbind(VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, m->storage_at, m->levels);
    if (m->sampled) vkDestroyImageView(G.device, m->sampled, NULL);
    for (uint32_t i = 0; m->mips && i < m->levels; i++) vkDestroyImageView(G.device, m->mips[i], NULL);
    for (uint32_t i = 0; m->targets && i < m->levels * m->layers; i++) vkDestroyImageView(G.device, m->targets[i], NULL);
    free(m->mips);
    free(m->targets);
    if (m->h) vkDestroyImage(G.device, m->h, NULL);
    memory_free(&m->mem);
    *m = (Image){0};
}

static VkResult view(const Image *m, VkImageViewType type, uint32_t mip, uint32_t mips, uint32_t layer, uint32_t layers, VkImageUsageFlags use, VkImageView *out) {
    VkImageViewUsageCreateInfo u = {.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_USAGE_CREATE_INFO, .usage = use};
    VkImageViewCreateInfo ci = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .pNext = &u, .image = m->h, .viewType = type, .format = formats[m->format].vk,
        .subresourceRange = {aspect(m->format), mip, mips, layer, layers},
    };
    return vkCreateImageView(G.device, &ci, NULL, out);
}

static int32_t image_fill(uint32_t slot, const ImageDesc *d) {
    Image *m = &images[slot];
    const Format *f = &formats[d->format];
    bool volume = d->flags & IMAGE_VOLUME, cube = d->flags & IMAGE_CUBE;
    VkImageCreateInfo ci = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .flags = cube ? VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT : 0,
        .imageType = volume ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D,
        .format = f->vk, .extent = {m->w, m->h_, m->d}, .mipLevels = m->levels, .arrayLayers = m->layers, .samples = VK_SAMPLE_COUNT_1_BIT,
        .tiling = VK_IMAGE_TILING_OPTIMAL, .usage = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
    };
    if (d->usage & IMAGE_SAMPLED) ci.usage |= VK_IMAGE_USAGE_SAMPLED_BIT;
    if (d->usage & IMAGE_STORAGE) ci.usage |= VK_IMAGE_USAGE_STORAGE_BIT;
    if (d->usage & IMAGE_COLOR) ci.usage |= VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    if (d->usage & IMAGE_DEPTH) ci.usage |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
    if (G.async && d->flags & IMAGE_ASYNC) ci.sharingMode = VK_SHARING_MODE_CONCURRENT, ci.queueFamilyIndexCount = 2, ci.pQueueFamilyIndices = G.family;

    VkPhysicalDeviceImageFormatInfo2 fi = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_IMAGE_FORMAT_INFO_2, .format = ci.format, .type = ci.imageType, .tiling = ci.tiling, .usage = ci.usage, .flags = ci.flags};
    VkImageFormatProperties2 fp = {.sType = VK_STRUCTURE_TYPE_IMAGE_FORMAT_PROPERTIES_2};
    VkResult e = vkGetPhysicalDeviceImageFormatProperties2(G.gpu, &fi, &fp);
    if (e != VK_SUCCESS) return ts_fail(ERR_ARG, "image %u: format %u cannot be used as 0x%x on this GPU", slot, d->format, d->usage);
    VkImageFormatProperties l = fp.imageFormatProperties;
    if (m->w > l.maxExtent.width || m->h_ > l.maxExtent.height || m->d > l.maxExtent.depth || m->levels > l.maxMipLevels || m->layers > l.maxArrayLayers)
        return ts_fail(ERR_ARG, "image %u: %ux%ux%u with %u mips and %u layers is over the GPU limit", slot, m->w, m->h_, m->d, m->levels, m->layers);

    e = vkCreateImage(G.device, &ci, NULL, &m->h);
    if (e != VK_SUCCESS) return vk_fail(e, "vkCreateImage");
    VkImageMemoryRequirementsInfo2 ri = {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_REQUIREMENTS_INFO_2, .image = m->h};
    VkMemoryDedicatedRequirements dr = {.sType = VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS};
    VkMemoryRequirements2 r = {.sType = VK_STRUCTURE_TYPE_MEMORY_REQUIREMENTS_2, .pNext = &dr};
    vkGetImageMemoryRequirements2(G.device, &ri, &r);
    VkMemoryDedicatedAllocateInfo di = {.sType = VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO, .image = m->h};
    bool alone = dr.requiresDedicatedAllocation || dr.prefersDedicatedAllocation || d->usage & (IMAGE_COLOR | IMAGE_DEPTH);
    int32_t s = memory_get(r.memoryRequirements, true, &di, alone, &m->mem);
    if (s) return s;
    VkBindImageMemoryInfo bi = {.sType = VK_STRUCTURE_TYPE_BIND_IMAGE_MEMORY_INFO, .image = m->h, .memory = m->mem.memory, .memoryOffset = m->mem.at};
    TRY(vkBindImageMemory2(G.device, 1, &bi));

    bool array = m->layers > 1 || d->flags & IMAGE_ARRAY;
    VkImageViewType flat = volume ? VK_IMAGE_VIEW_TYPE_3D : array ? VK_IMAGE_VIEW_TYPE_2D_ARRAY : VK_IMAGE_VIEW_TYPE_2D;
    if (d->usage & IMAGE_SAMPLED) {
        VkImageViewType t = !cube ? flat : m->layers > 6 ? VK_IMAGE_VIEW_TYPE_CUBE_ARRAY : VK_IMAGE_VIEW_TYPE_CUBE;
        TRY(view(m, t, 0, m->levels, 0, m->layers, VK_IMAGE_USAGE_SAMPLED_BIT, &m->sampled));
    }
    if (d->usage & IMAGE_STORAGE) {
        m->mips = calloc(m->levels, sizeof *m->mips);
        for (uint32_t i = 0; i < m->levels; i++) TRY(view(m, flat, i, 1, 0, m->layers, VK_IMAGE_USAGE_STORAGE_BIT, &m->mips[i]));
    }
    if (d->usage & (IMAGE_COLOR | IMAGE_DEPTH)) {
        VkImageUsageFlags u = d->usage & IMAGE_COLOR ? VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
        m->targets = calloc((size_t)m->levels * m->layers, sizeof *m->targets);
        for (uint32_t i = 0; i < m->levels * m->layers; i++) TRY(view(m, VK_IMAGE_VIEW_TYPE_2D, i % m->levels, 1, i / m->levels, 1, u, &m->targets[i]));
    }

    VkDescriptorImageInfo si = {.imageView = m->sampled, .imageLayout = is_depth(d->format) ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL}, sti[16];
    VkWriteDescriptorSet w[2];
    uint32_t n = 0;
    if (m->sampled) w[n++] = (VkWriteDescriptorSet){.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = G.set, .dstBinding = 0, .dstArrayElement = d->sampled_index, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, .pImageInfo = &si};
    if (m->mips) {
        for (uint32_t i = 0; i < m->levels; i++) sti[i] = (VkDescriptorImageInfo){.imageView = m->mips[i], .imageLayout = VK_IMAGE_LAYOUT_GENERAL};
        w[n++] = (VkWriteDescriptorSet){.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = G.set, .dstBinding = 1, .dstArrayElement = d->storage_index, .descriptorCount = m->levels, .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, .pImageInfo = sti};
    }
    if (n) vkUpdateDescriptorSets(G.device, n, w, 0, NULL);
    return ST_OK;
}

static int32_t image_create(uint32_t slot, const ImageDesc *d) {
    if (!slot || slot >= MAX_IMAGES) return ts_fail(ERR_ARG, "image slot %u is outside 1..%u", slot, MAX_IMAGES - 1);
    Image *m = &images[slot];
    if (m->h) return ts_fail(ERR_ARG, "image slot %u is in use", slot);
    if (!d->format || d->format >= COUNT(formats) || !d->width || !d->height) return ts_fail(ERR_ARG, "image %u: bad format or size", slot);
    uint32_t mips = at_least_1(d->mips), layers = at_least_1(d->layers), depth = at_least_1(d->depth);
    if (d->flags & IMAGE_VOLUME ? layers > 1 || d->usage & (IMAGE_COLOR | IMAGE_DEPTH) : depth > 1) return ts_fail(ERR_ARG, "image %u: depth needs IMAGE_VOLUME, which allows no layers and no raster use", slot);
    if (mips > 16 || (d->usage & (IMAGE_COLOR | IMAGE_DEPTH) && mips * layers > 256)) return ts_fail(ERR_ARG, "image %u: too many mips or layers", slot);
    if (d->flags & IMAGE_CUBE && (layers % 6 || d->width != d->height)) return ts_fail(ERR_ARG, "image %u: a cube needs square faces and a multiple of 6 layers", slot);
    if (is_depth(d->format) ? d->usage & IMAGE_COLOR : d->usage & IMAGE_DEPTH) return ts_fail(ERR_ARG, "image %u: format and raster use disagree", slot);
    if (d->usage & IMAGE_SAMPLED && d->sampled_index >= SAMPLED_COUNT) return ts_fail(ERR_ARG, "image %u: sampled_index %u", slot, d->sampled_index);
    if (d->usage & IMAGE_STORAGE && (d->storage_index >= STORAGE_COUNT || mips > STORAGE_COUNT - d->storage_index)) return ts_fail(ERR_ARG, "image %u: storage_index %u", slot, d->storage_index);
    if (d->usage & IMAGE_STORAGE && formats[d->format].kind == 3) return ts_fail(ERR_ARG, "image %u: an sRGB format has no storage view; use FMT_RGBA8", slot);
    *m = (Image){.format = d->format, .w = d->width, .h_ = d->height, .d = depth, .layers = layers, .levels = mips, .usage = d->usage, .sampled_at = d->sampled_index, .storage_at = d->storage_index};
    int32_t r = image_fill(slot, d);
    if (r) image_free(m);
    return r;
}

/* Any thread. */
int32_t ts_image_create(uint32_t slot, const ImageDesc *d) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    return LOCKED(image_create(slot, d));
}

/* ---- acceleration structures ---- */

static void accel_free(Accel *a) {
    if (a->h) vkDestroyAccelerationStructureKHR(G.device, a->h, NULL);
    if (a->buffer) vkDestroyBuffer(G.device, a->buffer, NULL);
    memory_free(&a->mem);
    *a = (Accel){0};
}

static VkBuildAccelerationStructureFlagsKHR build_flags(uint32_t kind) {
    VkBuildAccelerationStructureFlagsKHR f = kind & ACCEL_FAST_BUILD ? VK_BUILD_ACCELERATION_STRUCTURE_PREFER_FAST_BUILD_BIT_KHR : VK_BUILD_ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT_KHR;
    if (kind & ACCEL_UPDATE) f |= VK_BUILD_ACCELERATION_STRUCTURE_ALLOW_UPDATE_BIT_KHR;
    if (kind & ACCEL_ALLOW_COMPACT) f |= VK_BUILD_ACCELERATION_STRUCTURE_ALLOW_COMPACTION_BIT_KHR;
    return f;
}

static VkAccelerationStructureGeometryKHR geometry(uint32_t kind, uint64_t vertices, uint64_t indices, uint64_t instances, uint32_t stride, uint32_t max_vertex) {
    VkAccelerationStructureGeometryKHR g = {.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_KHR, .flags = kind & ACCEL_ALPHA ? 0 : VK_GEOMETRY_OPAQUE_BIT_KHR};
    if ((kind & ACCEL_KIND) == ACCEL_TLAS) {
        g.geometryType = VK_GEOMETRY_TYPE_INSTANCES_KHR;
        g.geometry.instances = (VkAccelerationStructureGeometryInstancesDataKHR){.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_INSTANCES_DATA_KHR, .data.deviceAddress = instances};
        return g;
    }
    g.geometryType = VK_GEOMETRY_TYPE_TRIANGLES_KHR;
    g.geometry.triangles = (VkAccelerationStructureGeometryTrianglesDataKHR){
        .sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_TRIANGLES_DATA_KHR,
        .vertexFormat = kind & ACCEL_SNORM16 ? VK_FORMAT_R16G16B16A16_SNORM : VK_FORMAT_R32G32B32_SFLOAT,
        .vertexData.deviceAddress = vertices, .vertexStride = stride, .maxVertex = max_vertex,
        .indexType = !indices ? VK_INDEX_TYPE_NONE_KHR : kind & ACCEL_INDEX16 ? VK_INDEX_TYPE_UINT16 : VK_INDEX_TYPE_UINT32, .indexData.deviceAddress = indices,
    };
    return g;
}

static uint64_t compact_size(uint32_t slot) {
    uint64_t v[2] = {0};
    if (!accels[slot].compact_asked || accels[slot].compact_asked > G.completed) return 0;
    VkResult r = vkGetQueryPoolResults(G.device, G.compact, slot, 1, sizeof v, v, sizeof v, VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WITH_AVAILABILITY_BIT);
    return r == VK_SUCCESS && v[1] ? v[0] : 0;
}

static int32_t accel_create(uint32_t slot, const AccelDesc *d, AccelInfo *info) {
    if (!slot || slot >= MAX_ACCELS) return ts_fail(ERR_ARG, "acceleration structure slot %u is outside 1..%u", slot, MAX_ACCELS - 1);
    Accel *a = &accels[slot];
    if (a->h) return ts_fail(ERR_ARG, "acceleration structure slot %u is in use", slot);
    uint32_t kind = d->kind & ACCEL_KIND;
    if (kind > ACCEL_COMPACT || !d->count) return ts_fail(ERR_ARG, "acceleration structure %u: bad kind or count", slot);
    if (kind == ACCEL_TLAS && d->stride >= TLAS_COUNT) return ts_fail(ERR_ARG, "top level %u: stride is its element in binding 3, 0 or 1", slot);
    uint64_t bytes;
    *a = (Accel){.kind = d->kind, .count = d->count, .max_vertex = d->max_vertex};
    if (kind == ACCEL_COMPACT) {
        uint32_t from = d->count;
        bytes = from < MAX_ACCELS && accels[from].h ? compact_size(from) : 0;
        *a = (Accel){0};
        if (!bytes) return ts_fail(ERR_ARG, "acceleration structure %u: slot %u has no compacted size yet", slot, from);
        a->kind = accels[from].kind & ~(uint32_t)ACCEL_ALLOW_COMPACT;
        a->count = accels[from].count;
        a->info.build_bytes = bytes;
    } else {
        VkAccelerationStructureGeometryKHR g = geometry(d->kind, d->vertices, d->indices, 0, d->stride, d->max_vertex);
        VkAccelerationStructureBuildGeometryInfoKHR b = {
            .sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_GEOMETRY_INFO_KHR,
            .type = kind == ACCEL_TLAS ? VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR : VK_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL_KHR,
            .flags = build_flags(d->kind), .geometryCount = 1, .pGeometries = &g,
        };
        VkAccelerationStructureBuildSizesInfoKHR s = {.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_SIZES_INFO_KHR};
        vkGetAccelerationStructureBuildSizesKHR(G.device, VK_ACCELERATION_STRUCTURE_BUILD_TYPE_DEVICE_KHR, &b, &d->count, &s);
        bytes = s.accelerationStructureSize;
        a->info.build_bytes = bytes;
        a->info.scratch_bytes = s.buildScratchSize > s.updateScratchSize ? s.buildScratchSize : s.updateScratchSize;
    }
    VkMemoryRequirements r;
    VkResult e = raw_buffer(bytes, VK_BUFFER_USAGE_ACCELERATION_STRUCTURE_STORAGE_BIT_KHR | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT, &a->buffer, &r);
    int32_t s = e == VK_SUCCESS ? memory_get(r, false, NULL, false, &a->mem) : vk_fail(e, "vkCreateBuffer");
    if (!s && (e = bind_buffer(a->buffer, &a->mem)) != VK_SUCCESS) s = vk_fail(e, "vkBindBufferMemory2");
    if (!s) {
        VkAccelerationStructureCreateInfoKHR ci = {
            .sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_CREATE_INFO_KHR, .buffer = a->buffer, .size = bytes,
            .type = kind == ACCEL_TLAS ? VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR : VK_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL_KHR,
        };
        if ((e = vkCreateAccelerationStructureKHR(G.device, &ci, NULL, &a->h)) != VK_SUCCESS) s = vk_fail(e, "vkCreateAccelerationStructureKHR");
    }
    if (s) {
        accel_free(a);
        return s;
    }
    VkAccelerationStructureDeviceAddressInfoKHR ai = {.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_DEVICE_ADDRESS_INFO_KHR, .accelerationStructure = a->h};
    a->info.address = a->address = vkGetAccelerationStructureDeviceAddressKHR(G.device, &ai);
    if (kind == ACCEL_TLAS) {
        VkWriteDescriptorSetAccelerationStructureKHR wa = {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET_ACCELERATION_STRUCTURE_KHR, .accelerationStructureCount = 1, .pAccelerationStructures = &a->h};
        VkWriteDescriptorSet w = {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .pNext = &wa, .dstSet = G.set, .dstBinding = 3, .dstArrayElement = d->stride, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_ACCELERATION_STRUCTURE_KHR};
        vkUpdateDescriptorSets(G.device, 1, &w, 0, NULL);
    }
    *info = a->info;
    return ST_OK;
}

/* Any thread. For ACCEL_COMPACT, count is the source slot. */
int32_t ts_accel_create(uint32_t slot, const AccelDesc *d, AccelInfo *info) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    return LOCKED(accel_create(slot, d, info));
}

/* compact_bytes stays 0 until the build of an ACCEL_ALLOW_COMPACT structure has finished on the GPU. */
int32_t ts_accel_info(uint32_t slot, AccelInfo *info) {
    if (!slot || slot >= MAX_ACCELS || !accels[slot].h) return ts_fail(ERR_ARG, "acceleration structure %u does not exist", slot);
    accels[slot].info.compact_bytes = compact_size(slot);
    *info = accels[slot].info;
    return ST_OK;
}

/* ---- pipelines ---- */

typedef struct {
    char name[64];
    VkShaderStageFlagBits stage;
} Entry;

/* Reads the entry points out of the module, so the caller never names stages. */
static uint32_t find_entries(const uint32_t *w, size_t n, Entry *out, uint32_t max) {
    uint32_t k = 0;
    for (size_t i = 5; i < n && k < max;) {
        uint32_t len = w[i] >> 16, op = w[i] & 0xFFFF;
        if (!len || i + len > n || op == 54) break; /* 54 = OpFunction: declarations are over */
        if (op == 15 && len > 3) {
            VkShaderStageFlagBits s = 0;
            switch (w[i + 1]) {
            case 0: s = VK_SHADER_STAGE_VERTEX_BIT; break;
            case 4: s = VK_SHADER_STAGE_FRAGMENT_BIT; break;
            case 5: s = VK_SHADER_STAGE_COMPUTE_BIT; break;
            case 5364: s = VK_SHADER_STAGE_TASK_BIT_EXT; break;
            case 5365: s = VK_SHADER_STAGE_MESH_BIT_EXT; break;
            default: break;
            }
            if (s) {
                snprintf(out[k].name, sizeof out[k].name, "%.*s", (int)((len - 3) * 4), (const char *)&w[i + 3]);
                out[k++].stage = s;
            }
        }
        i += len;
    }
    return k;
}

static VkPipelineColorBlendAttachmentState blend_state(uint32_t blend) {
    VkPipelineColorBlendAttachmentState b = {.blendEnable = blend != 0, .colorBlendOp = VK_BLEND_OP_ADD, .alphaBlendOp = VK_BLEND_OP_ADD, .colorWriteMask = 15};
    b.srcColorBlendFactor = blend == 3 ? VK_BLEND_FACTOR_SRC_ALPHA : blend == 4 ? VK_BLEND_FACTOR_ZERO : VK_BLEND_FACTOR_ONE;
    b.dstColorBlendFactor = blend == 2 ? VK_BLEND_FACTOR_ONE : blend == 4 ? VK_BLEND_FACTOR_SRC_COLOR : VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
    b.srcAlphaBlendFactor = blend == 4 ? VK_BLEND_FACTOR_ZERO : VK_BLEND_FACTOR_ONE;
    b.dstAlphaBlendFactor = blend == 2 || blend == 4 || blend == 5 ? VK_BLEND_FACTOR_ONE : VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
    return b;
}

static int32_t pipeline_build(uint32_t slot, const PipelineDesc *d, const uint32_t *code, size_t bytes, VkPipeline *out) {
    if (bytes < 20 || code[0] != 0x07230203) return ts_fail(ERR_ARG, "pipeline %u: not SPIR-V", slot);
    Entry e[8];
    uint32_t n = find_entries(code, bytes / 4, e, COUNT(e));
    VkPipelineShaderStageRequiredSubgroupSizeCreateInfo sub = {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_REQUIRED_SUBGROUP_SIZE_CREATE_INFO, .requiredSubgroupSize = d->subgroup};
    /* A wish, not a demand: Intel stops at 32, NVIDIA has only 32, AMD offers 32 and 64. */
    if (sub.requiredSubgroupSize > G.subgroup_max) sub.requiredSubgroupSize = G.subgroup_max;
    if (sub.requiredSubgroupSize < G.subgroup_min) sub.requiredSubgroupSize = G.subgroup_min;
    VkShaderModuleCreateInfo module = {.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = bytes, .pCode = code};
    VkPipelineShaderStageCreateInfo st[4];
    uint32_t k = 0;
    VkShaderStageFlags have = 0, want = d->kind == TS_PIPE_COMPUTE ? VK_SHADER_STAGE_COMPUTE_BIT : d->kind == TS_PIPE_MESH ? VK_SHADER_STAGE_MESH_BIT_EXT : VK_SHADER_STAGE_VERTEX_BIT;
    VkShaderStageFlags allowed = want | (d->kind == TS_PIPE_COMPUTE ? 0 : VK_SHADER_STAGE_FRAGMENT_BIT) | (d->kind == TS_PIPE_MESH ? VK_SHADER_STAGE_TASK_BIT_EXT : 0);
    for (uint32_t i = 0; i < n && k < 4; i++) {
        if (e[i].stage & ~allowed || e[i].stage & have) continue;
        have |= e[i].stage;
        st[k++] = (VkPipelineShaderStageCreateInfo){.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = e[i].stage, .pName = e[i].name};
    }
    if (!(have & want)) return ts_fail(ERR_ARG, "pipeline %u: the module has no entry point for kind %u", slot, d->kind);
    VkShaderModule m;
    TRY(vkCreateShaderModule(G.device, &module, NULL, &m));
    for (uint32_t i = 0; i < k; i++) {
        st[i].module = m;
        if (d->subgroup && st[i].stage != VK_SHADER_STAGE_FRAGMENT_BIT && st[i].stage != VK_SHADER_STAGE_VERTEX_BIT) st[i].pNext = &sub;
    }

    VkResult r;
    if (d->kind == TS_PIPE_COMPUTE) {
        VkComputePipelineCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, .stage = st[0], .layout = G.layout, .basePipelineIndex = -1};
        r = vkCreateComputePipelines(G.device, G.cache, 1, &ci, NULL, out);
    } else {
        VkFormat cf[4];
        VkPipelineColorBlendAttachmentState ba[4];
        for (uint32_t i = 0; i < d->color_count; i++) {
            cf[i] = formats[d->color_format[i]].vk;
            ba[i] = blend_state(formats[d->color_format[i]].kind == 1 ? 0 : d->blend);
        }
        static const VkCompareOp op[] = {VK_COMPARE_OP_ALWAYS, VK_COMPARE_OP_GREATER_OR_EQUAL, VK_COMPARE_OP_LESS_OR_EQUAL, VK_COMPARE_OP_EQUAL, VK_COMPARE_OP_GREATER};
        static const VkPrimitiveTopology topo[] = {VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP, VK_PRIMITIVE_TOPOLOGY_LINE_LIST};
        static const VkDynamicState dyn[] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR};
        VkPipelineRenderingCreateInfo ri = {.sType = VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO, .colorAttachmentCount = d->color_count, .pColorAttachmentFormats = cf, .depthAttachmentFormat = formats[d->depth_format].vk};
        VkPipelineVertexInputStateCreateInfo vi = {.sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        VkPipelineInputAssemblyStateCreateInfo ia = {.sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, .topology = topo[d->topology]};
        VkPipelineViewportStateCreateInfo vp = {.sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, .viewportCount = 1, .scissorCount = 1};
        VkPipelineRasterizationStateCreateInfo rs = {
            .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .depthClampEnable = (d->depth_test & DEPTH_CLAMP) != 0,
            .cullMode = d->cull == 1 ? VK_CULL_MODE_BACK_BIT : d->cull == 2 ? VK_CULL_MODE_FRONT_BIT : VK_CULL_MODE_NONE, .frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE, .lineWidth = 1,
        };
        VkPipelineMultisampleStateCreateInfo ms = {.sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT};
        VkPipelineDepthStencilStateCreateInfo ds = {
            .sType = VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO, .depthTestEnable = (d->depth_test & 0xFF) != 0 || d->depth_write,
            .depthWriteEnable = d->depth_write != 0, .depthCompareOp = op[d->depth_test & 0xFF],
        };
        VkPipelineColorBlendStateCreateInfo cb = {.sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = d->color_count, .pAttachments = ba};
        VkPipelineDynamicStateCreateInfo dy = {.sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, .dynamicStateCount = COUNT(dyn), .pDynamicStates = dyn};
        bool mesh = d->kind == TS_PIPE_MESH;
        VkGraphicsPipelineCreateInfo ci = {
            .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .pNext = &ri, .stageCount = k, .pStages = st, .pVertexInputState = mesh ? NULL : &vi, .pInputAssemblyState = mesh ? NULL : &ia,
            .pViewportState = &vp, .pRasterizationState = &rs, .pMultisampleState = &ms, .pDepthStencilState = &ds, .pColorBlendState = &cb, .pDynamicState = &dy, .layout = G.layout, .basePipelineIndex = -1,
        };
        r = vkCreateGraphicsPipelines(G.device, G.cache, 1, &ci, NULL, out);
    }
    vkDestroyShaderModule(G.device, m, NULL);
    return r == VK_SUCCESS ? ST_OK : vk_fail(r, "pipeline creation");
}

/* Any thread: the slow part runs outside the lock. */
int32_t ts_pipeline_create(uint32_t slot, const PipelineDesc *d, const uint8_t *spirv, size_t n) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    if (!slot || slot >= MAX_PIPELINES) return ts_fail(ERR_ARG, "pipeline slot %u is outside 1..%u", slot, MAX_PIPELINES - 1);
    if (d->kind > TS_PIPE_MESH || d->color_count > 4 || d->depth_format >= COUNT(formats) || d->cull > 2 || d->blend > 5 || (d->depth_test & 0xFF) > 4 || d->topology > 2 || d->push_bytes > PUSH_BYTES)
        return ts_fail(ERR_ARG, "pipeline %u: a field of PipelineDesc is out of range", slot);
    if (d->depth_format && !is_depth(d->depth_format)) return ts_fail(ERR_ARG, "pipeline %u: depth_format is not a depth format", slot);
    for (uint32_t i = 0; i < d->color_count; i++)
        if (!d->color_format[i] || d->color_format[i] >= COUNT(formats) || is_depth(d->color_format[i])) return ts_fail(ERR_ARG, "pipeline %u: colour format %u", slot, d->color_format[i]);
    if (pipelines[slot].h) return ts_fail(ERR_ARG, "pipeline slot %u is in use", slot);
    uint32_t *copy = NULL;
    const uint32_t *code = (const uint32_t *)(const void *)spirv;
    if ((uintptr_t)spirv & 3) {
        copy = malloc(n + 4);
        memcpy(copy, spirv, n);
        code = copy;
    }
    VkPipeline p = VK_NULL_HANDLE;
    int32_t r = pipeline_build(slot, d, code, n & ~(size_t)3, &p);
    free(copy);
    if (r) return r;
    SDL_LockMutex(G.lock);
    bool taken = pipelines[slot].h != VK_NULL_HANDLE;
    if (!taken) pipelines[slot] = (Pipeline){.h = p, .kind = d->kind, .push = d->push_bytes};
    SDL_UnlockMutex(G.lock);
    if (!taken) return ST_OK;
    vkDestroyPipeline(G.device, p, NULL);
    return ts_fail(ERR_ARG, "pipeline slot %u is in use", slot);
}

/* The driver checks its own header too, but a torn file must not reach it. */
typedef struct {
    uint32_t magic, vendor, device, driver;
    uint8_t uuid[VK_UUID_SIZE];
    uint64_t bytes, hash;
} CacheHead;

static uint64_t fnv(const uint8_t *p, size_t n) {
    uint64_t h = 0xcbf29ce484222325ull;
    for (size_t i = 0; i < n; i++) h = (h ^ p[i]) * 0x100000001b3ull;
    return h;
}

static CacheHead cache_head(const void *data, size_t n) {
    CacheHead h = {.magic = 0x43505354, .vendor = G.caps.vendor, .device = G.caps.device, .driver = G.caps.driver, .bytes = n, .hash = fnv(data, n)};
    memcpy(h.uuid, G.cache_uuid, VK_UUID_SIZE);
    return h;
}

static int32_t cache_open(void) {
    VkPipelineCacheCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO};
    size_t n = 0;
    uint8_t *file = NULL;
    if (*tp_cache_dir()) {
        char path[1100];
        snprintf(path, sizeof path, "%s/pipelines.bin", tp_cache_dir());
        file = SDL_LoadFile(path, &n);
        if (file && n > sizeof(CacheHead)) {
            CacheHead want = cache_head(file + sizeof want, n - sizeof want);
            if (!memcmp(&want, file, sizeof want)) ci.pInitialData = file + sizeof want, ci.initialDataSize = n - sizeof want;
            else ts_say("pipeline cache is for another driver or damaged; starting empty");
        }
    }
    VkResult r = vkCreatePipelineCache(G.device, &ci, NULL, &G.cache);
    SDL_free(file);
    return r == VK_SUCCESS ? ST_OK : vk_fail(r, "vkCreatePipelineCache");
}

/* Call once after loading; close does it too. */
int32_t ts_save_pipelines(void) {
    if (!G.cache || !*tp_cache_dir()) return ST_OK;
    size_t n = 0;
    TRY(vkGetPipelineCacheData(G.device, G.cache, &n, NULL));
    uint8_t *p = malloc(sizeof(CacheHead) + n);
    VkResult r = vkGetPipelineCacheData(G.device, G.cache, &n, p + sizeof(CacheHead));
    if (r != VK_SUCCESS) {
        free(p);
        return vk_fail(r, "vkGetPipelineCacheData");
    }
    CacheHead h = cache_head(p + sizeof h, n);
    memcpy(p, &h, sizeof h);
    char path[1100], tmp[1104];
    snprintf(path, sizeof path, "%s/pipelines.bin", tp_cache_dir());
    snprintf(tmp, sizeof tmp, "%s.tmp", path);
    bool ok = SDL_SaveFile(tmp, p, sizeof h + n) && SDL_RenamePath(tmp, path);
    free(p);
    return ok ? ST_OK : ts_fail(ERR, "%s: %s", path, SDL_GetError());
}

/* ---- the descriptor set ---- */

/* Sampler table, mirrored in native.blood: address u and v, filter, anisotropy, compare, reduction. */
static VkSamplerCreateInfo sampler_info(uint32_t i) {
    const VkSamplerAddressMode rep = VK_SAMPLER_ADDRESS_MODE_REPEAT, clamp = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, mirror = VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT, border = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER;
    VkSamplerCreateInfo s = {
        .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = VK_FILTER_LINEAR, .minFilter = VK_FILTER_LINEAR, .mipmapMode = VK_SAMPLER_MIPMAP_MODE_LINEAR,
        .addressModeU = clamp, .addressModeV = clamp, .addressModeW = clamp, .maxLod = VK_LOD_CLAMP_NONE, .borderColor = VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK,
    };
#define ADDR(u, v) (s.addressModeU = s.addressModeW = u, s.addressModeV = v)
#define NEAREST() (s.magFilter = s.minFilter = VK_FILTER_NEAREST, s.mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST)
#define ANISO(x) (s.anisotropyEnable = VK_TRUE, s.maxAnisotropy = x)
#define COMPARE(op) (s.compareEnable = VK_TRUE, s.compareOp = op)
    static VkSamplerReductionModeCreateInfo red[2] = {
        {.sType = VK_STRUCTURE_TYPE_SAMPLER_REDUCTION_MODE_CREATE_INFO, .reductionMode = VK_SAMPLER_REDUCTION_MODE_MIN},
        {.sType = VK_STRUCTURE_TYPE_SAMPLER_REDUCTION_MODE_CREATE_INFO, .reductionMode = VK_SAMPLER_REDUCTION_MODE_MAX},
    };
    switch (i) {
    case 0: ADDR(rep, rep), ANISO(16); break;
    case 1: break;
    case 2: NEAREST(); break;
    case 3: ADDR(rep, rep), NEAREST(); break;
    case 4: ADDR(mirror, mirror); break;
    case 5: ADDR(rep, rep); break;
    case 6: COMPARE(VK_COMPARE_OP_GREATER_OR_EQUAL); break;
    case 7: COMPARE(VK_COMPARE_OP_LESS_OR_EQUAL); break;
    case 8: s.pNext = &red[0], s.mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST; break;
    case 9: s.pNext = &red[1], s.mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST; break;
    case 10: ANISO(16); break;
    case 11: ADDR(border, border), s.borderColor = VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK; break;
    case 12: ADDR(border, border), s.borderColor = VK_BORDER_COLOR_FLOAT_OPAQUE_WHITE; break;
    case 13: ADDR(rep, clamp); break;
    case 14: ADDR(rep, rep), ANISO(4); break;
    default: ADDR(border, border), COMPARE(VK_COMPARE_OP_GREATER_OR_EQUAL), s.borderColor = VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK; break;
    }
#undef ADDR
#undef NEAREST
#undef ANISO
#undef COMPARE
    return s;
}

static int32_t create_bindings(void) {
    for (uint32_t i = 0; i < SAMPLER_COUNT; i++) {
        VkSamplerCreateInfo s = sampler_info(i);
        TRY(vkCreateSampler(G.device, &s, NULL, &G.samplers[i]));
    }
    VkDescriptorSetLayoutBinding b[4] = {
        {0, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, SAMPLED_COUNT, VK_SHADER_STAGE_ALL, NULL},
        {1, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, STORAGE_COUNT, VK_SHADER_STAGE_ALL, NULL},
        {2, VK_DESCRIPTOR_TYPE_SAMPLER, SAMPLER_COUNT, VK_SHADER_STAGE_ALL, G.samplers},
        {3, VK_DESCRIPTOR_TYPE_ACCELERATION_STRUCTURE_KHR, TLAS_COUNT, VK_SHADER_STAGE_ALL, NULL},
    };
    const VkDescriptorBindingFlags live = VK_DESCRIPTOR_BINDING_UPDATE_AFTER_BIND_BIT | VK_DESCRIPTOR_BINDING_UPDATE_UNUSED_WHILE_PENDING_BIT | VK_DESCRIPTOR_BINDING_PARTIALLY_BOUND_BIT;
    VkDescriptorBindingFlags bf[4] = {live, live, 0, live};
    VkDescriptorSetLayoutBindingFlagsCreateInfo fi = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS_CREATE_INFO, .bindingCount = 4, .pBindingFlags = bf};
    VkDescriptorSetLayoutCreateInfo li = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .pNext = &fi, .flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_UPDATE_AFTER_BIND_POOL_BIT, .bindingCount = 4, .pBindings = b};
    TRY(vkCreateDescriptorSetLayout(G.device, &li, NULL, &G.set_layout));
    VkDescriptorPoolSize ps[4];
    for (int i = 0; i < 4; i++) ps[i] = (VkDescriptorPoolSize){b[i].descriptorType, b[i].descriptorCount};
    VkDescriptorPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .flags = VK_DESCRIPTOR_POOL_CREATE_UPDATE_AFTER_BIND_BIT, .maxSets = 1, .poolSizeCount = 4, .pPoolSizes = ps};
    TRY(vkCreateDescriptorPool(G.device, &pi, NULL, &G.pool));
    VkDescriptorSetAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = G.pool, .descriptorSetCount = 1, .pSetLayouts = &G.set_layout};
    TRY(vkAllocateDescriptorSets(G.device, &ai, &G.set));
    unbind(VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 0, SAMPLED_COUNT);
    unbind(VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, 0, STORAGE_COUNT);
    VkPushConstantRange pr = {VK_SHADER_STAGE_ALL, 0, PUSH_BYTES};
    VkPipelineLayoutCreateInfo pl = {.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &G.set_layout, .pushConstantRangeCount = 1, .pPushConstantRanges = &pr};
    TRY(vkCreatePipelineLayout(G.device, &pl, NULL, &G.layout));
    VkQueryPoolCreateInfo qi = {.sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO, .queryType = VK_QUERY_TYPE_ACCELERATION_STRUCTURE_COMPACTED_SIZE_KHR, .queryCount = MAX_ACCELS};
    TRY(vkCreateQueryPool(G.device, &qi, NULL, &G.compact));
    return cache_open();
}

/* ---- destroy, names, totals ---- */

static int32_t destroy(uint32_t kind, uint32_t slot) {
    static const uint32_t max[] = {0, MAX_BUFFERS, MAX_IMAGES, MAX_ACCELS, MAX_PIPELINES};
    if (kind < TS_KIND_BUFFER || kind > TS_KIND_PIPELINE || !slot || slot >= max[kind]) return ts_fail(ERR_ARG, "destroy: kind %u slot %u", kind, slot);
    uint64_t last = kind == TS_KIND_BUFFER ? buffers[slot].last : kind == TS_KIND_IMAGE ? images[slot].last : kind == TS_KIND_ACCEL ? accels[slot].last : pipelines[slot].last;
    if (last > G.completed && !G.lost) {
        int32_t r = ts_fail(ERR_IN_USE, "destroy: kind %u slot %u was used by frame %llu, and only %llu has finished", kind, slot, (unsigned long long)last, (unsigned long long)G.completed);
        if (G.desc.flags & OPEN_VALIDATE) abort();
        return r;
    }
    switch (kind) {
    case TS_KIND_BUFFER: buffer_free(&buffers[slot]); break;
    case TS_KIND_IMAGE: image_free(&images[slot]); break;
    case TS_KIND_ACCEL: accel_free(&accels[slot]); break;
    default:
        if (pipelines[slot].h) vkDestroyPipeline(G.device, pipelines[slot].h, NULL);
        pipelines[slot] = (Pipeline){0};
    }
    return ST_OK;
}

/* Immediate. Refused (or an abort under OPEN_VALIDATE) when a stream that names the slot is still running. */
int32_t ts_destroy(uint32_t kind, uint32_t slot) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    return LOCKED(destroy(kind, slot));
}

/* For validation messages and GPU captures. A no-op unless OPEN_VALIDATE is set. */
void ts_name(uint32_t kind, uint32_t slot, const uint8_t *text, size_t n) {
    if (!G.debug_names || !vkSetDebugUtilsObjectNameEXT) return;
    char name[128];
    VkDebugUtilsObjectNameInfoEXT i = {.sType = VK_STRUCTURE_TYPE_DEBUG_UTILS_OBJECT_NAME_INFO_EXT, .pObjectName = tp_text(name, sizeof name, text, n)};
    if (kind == TS_KIND_BUFFER && slot < MAX_BUFFERS) i.objectType = VK_OBJECT_TYPE_BUFFER, i.objectHandle = (uint64_t)buffers[slot].h;
    else if (kind == TS_KIND_IMAGE && slot < MAX_IMAGES) i.objectType = VK_OBJECT_TYPE_IMAGE, i.objectHandle = (uint64_t)images[slot].h;
    else if (kind == TS_KIND_ACCEL && slot < MAX_ACCELS) i.objectType = VK_OBJECT_TYPE_ACCELERATION_STRUCTURE_KHR, i.objectHandle = (uint64_t)accels[slot].h;
    else if (kind == TS_KIND_PIPELINE && slot < MAX_PIPELINES) i.objectType = VK_OBJECT_TYPE_PIPELINE, i.objectHandle = (uint64_t)pipelines[slot].h;
    if (i.objectHandle) vkSetDebugUtilsObjectNameEXT(G.device, &i);
}

/* All in bytes. budget is what the driver says this process may use now. */
void ts_memory(MemoryInfo *m) {
    *m = (MemoryInfo){0};
    if (!G.device) return;
    SDL_LockMutex(G.lock);
    *m = (MemoryInfo){.used = G.used_bytes, .budget = G.caps.vram_bytes, .blocks = G.block_bytes, .dedicated = G.dedicated_bytes};
    SDL_UnlockMutex(G.lock);
    if (!G.has_budget) return;
    VkPhysicalDeviceMemoryBudgetPropertiesEXT b = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_BUDGET_PROPERTIES_EXT};
    VkPhysicalDeviceMemoryProperties2 p = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_PROPERTIES_2, .pNext = &b};
    vkGetPhysicalDeviceMemoryProperties2(G.gpu, &p);
    uint64_t best = 0;
    for (uint32_t i = 0; i < p.memoryProperties.memoryHeapCount; i++)
        if (p.memoryProperties.memoryHeaps[i].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT && p.memoryProperties.memoryHeaps[i].size > best) best = p.memoryProperties.memoryHeaps[i].size, m->budget = b.heapBudget[i];
}
