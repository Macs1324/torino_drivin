/* Checks a command stream, then replays it. */
#pragma once
#include "gpu_frame.h"

/* ---- barrier states: the one table ---- */

typedef struct {
    VkPipelineStageFlags2 stage;
    VkAccessFlags2 access;
    VkImageLayout color, depth;
} State;

#define ST2(x) VK_PIPELINE_STAGE_2_##x
#define AC2(x) VK_ACCESS_2_##x
#define LAY(x) VK_IMAGE_LAYOUT_##x
#define GFX_SHADERS (ST2(FRAGMENT_SHADER_BIT) | ST2(VERTEX_SHADER_BIT) | ST2(MESH_SHADER_BIT_EXT) | ST2(TASK_SHADER_BIT_EXT))
#define ANY_SHADER (GFX_SHADERS | ST2(COMPUTE_SHADER_BIT))
#define FRAGMENT_TESTS (ST2(EARLY_FRAGMENT_TESTS_BIT) | ST2(LATE_FRAGMENT_TESTS_BIT))
#define NO_LAYOUT VK_IMAGE_LAYOUT_MAX_ENUM

static const State states[] = {
    /* As `before`: contents are not wanted, but earlier work on the memory must end. */
    [TS_STATE_NONE] = {ST2(ALL_COMMANDS_BIT), AC2(MEMORY_WRITE_BIT), LAY(UNDEFINED), LAY(UNDEFINED)},
    [TS_STATE_XFER_SRC] = {ST2(ALL_TRANSFER_BIT), AC2(TRANSFER_READ_BIT), LAY(TRANSFER_SRC_OPTIMAL), LAY(TRANSFER_SRC_OPTIMAL)},
    [TS_STATE_XFER_DST] = {ST2(ALL_TRANSFER_BIT), AC2(TRANSFER_WRITE_BIT), LAY(TRANSFER_DST_OPTIMAL), LAY(TRANSFER_DST_OPTIMAL)},
    [TS_STATE_SAMPLED_CS] = {ST2(COMPUTE_SHADER_BIT), AC2(SHADER_READ_BIT), LAY(SHADER_READ_ONLY_OPTIMAL), LAY(DEPTH_STENCIL_READ_ONLY_OPTIMAL)},
    [TS_STATE_SAMPLED_GFX] = {GFX_SHADERS, AC2(SHADER_READ_BIT), LAY(SHADER_READ_ONLY_OPTIMAL), LAY(DEPTH_STENCIL_READ_ONLY_OPTIMAL)},
    [TS_STATE_STORAGE_R] = {ANY_SHADER, AC2(SHADER_STORAGE_READ_BIT), LAY(GENERAL), LAY(GENERAL)},
    [TS_STATE_STORAGE_W] = {ANY_SHADER, AC2(SHADER_STORAGE_WRITE_BIT), LAY(GENERAL), LAY(GENERAL)},
    [TS_STATE_STORAGE_RW] = {ANY_SHADER, AC2(SHADER_STORAGE_READ_BIT) | AC2(SHADER_STORAGE_WRITE_BIT), LAY(GENERAL), LAY(GENERAL)},
    [TS_STATE_COLOR] = {ST2(COLOR_ATTACHMENT_OUTPUT_BIT), AC2(COLOR_ATTACHMENT_READ_BIT) | AC2(COLOR_ATTACHMENT_WRITE_BIT), LAY(COLOR_ATTACHMENT_OPTIMAL), NO_LAYOUT},
    [TS_STATE_DEPTH_RW] = {FRAGMENT_TESTS, AC2(DEPTH_STENCIL_ATTACHMENT_READ_BIT) | AC2(DEPTH_STENCIL_ATTACHMENT_WRITE_BIT), NO_LAYOUT, LAY(DEPTH_STENCIL_ATTACHMENT_OPTIMAL)},
    [TS_STATE_DEPTH_R] = {FRAGMENT_TESTS | ANY_SHADER, AC2(DEPTH_STENCIL_ATTACHMENT_READ_BIT) | AC2(SHADER_READ_BIT), NO_LAYOUT, LAY(DEPTH_STENCIL_READ_ONLY_OPTIMAL)},
    [TS_STATE_INDIRECT] = {ST2(DRAW_INDIRECT_BIT), AC2(INDIRECT_COMMAND_READ_BIT), NO_LAYOUT, NO_LAYOUT},
    [TS_STATE_ACCEL_BUILD] = {ST2(ACCELERATION_STRUCTURE_BUILD_BIT_KHR), AC2(ACCELERATION_STRUCTURE_READ_BIT_KHR) | AC2(ACCELERATION_STRUCTURE_WRITE_BIT_KHR) | AC2(SHADER_READ_BIT), NO_LAYOUT, NO_LAYOUT},
    [TS_STATE_ACCEL_READ] = {ANY_SHADER, AC2(ACCELERATION_STRUCTURE_READ_BIT_KHR), NO_LAYOUT, NO_LAYOUT},
    [TS_STATE_HOST_READ] = {ST2(HOST_BIT), AC2(HOST_READ_BIT), NO_LAYOUT, NO_LAYOUT},
    [TS_STATE_PRESENT] = {ST2(ALL_TRANSFER_BIT), AC2(TRANSFER_READ_BIT), LAY(TRANSFER_SRC_OPTIMAL), NO_LAYOUT},
};

/* A compute queue may not name graphics stages. The other queue's work is already ordered by a semaphore. */
static void clip_to_queue(uint32_t queue, VkPipelineStageFlags2 *stage, VkAccessFlags2 *access) {
    if (!queue) return;
    *stage &= ~(GFX_SHADERS | FRAGMENT_TESTS | ST2(COLOR_ATTACHMENT_OUTPUT_BIT));
    *access &= ~(AC2(COLOR_ATTACHMENT_READ_BIT) | AC2(COLOR_ATTACHMENT_WRITE_BIT) | AC2(DEPTH_STENCIL_ATTACHMENT_READ_BIT) | AC2(DEPTH_STENCIL_ATTACHMENT_WRITE_BIT));
    if (!*stage) *stage = ST2(ALL_COMMANDS_BIT), *access = 0;
}

static bool image_range(const Image *m, const GpuBarrier *b, VkImageSubresourceRange *r) {
    uint32_t mips = b->mips ? b->mips : m->levels - b->base_mip, layers = b->layers ? b->layers : m->layers - b->base_layer;
    *r = (VkImageSubresourceRange){aspect(m->format), b->base_mip, mips, b->base_layer, layers};
    return b->base_mip < m->levels && mips <= m->levels - b->base_mip && b->base_layer < m->layers && layers <= m->layers - b->base_layer;
}

/* ---- checking ---- */

/* Which GpuCmd fields an op may set, so a stray value is an error and not a silent surprise. */
enum { P = 1, U = 2, A = 4, B = 8, C = 16, D = 32, X = 64, Y = 128, Z = 256, W = 512 };
static const uint16_t op_fields[] = {
    [TS_OP_NOP] = 0, [TS_OP_BATCH] = X | Y | Z, [TS_OP_BARRIERS] = A | X, [TS_OP_RASTER_BEGIN] = A, [TS_OP_RASTER_END] = 0,
    [TS_OP_VIEWPORT] = A | X | Y | Z | W, [TS_OP_DISPATCH] = P | U | X | Y | Z, [TS_OP_DISPATCH_INDIRECT] = P | U | A | B,
    [TS_OP_DRAW] = P | U | X | Y | Z | W, [TS_OP_DRAW_MESH_INDIRECT_COUNT] = P | U | A | B | C | D | X | Y, [TS_OP_COPY_BUFFER] = A | B | C | D | X,
    [TS_OP_COPY_TO_IMAGE] = A | B | C | D | X | Y | Z | W, [TS_OP_COPY_FROM_IMAGE] = A | B | C | D | X | Y | Z | W, [TS_OP_FILL] = A | B | X | Y,
    [TS_OP_ACCEL_BUILD] = A | X, [TS_OP_SCOPE_BEGIN] = X, [TS_OP_SCOPE_END] = X, [TS_OP_PRESENT] = A,
};

typedef struct {
    const GpuCmd *cmds;
    size_t n;
    const uint8_t *data;
    size_t bytes;
} Stream;

/* Room for `count` records of `size` at data offset `at`. Records are read with memcpy, so 4-byte alignment is enough. */
static bool side(const Stream *s, uint64_t at, uint64_t count, size_t size) {
    return !(at & 3) && at <= s->bytes && count <= (s->bytes - at) / size;
}

static bool buffer_span(uint64_t slot, uint64_t at, uint64_t bytes) {
    uint64_t size = slot ? slot < MAX_BUFFERS && buffers[slot].h ? buffers[slot].bytes : 0 : G.ring_bytes;
    return size && at <= size && bytes <= size - at;
}

/* Bytes of one tightly packed copy, and the region it fills; false if it does not fit the image. */
static bool image_region(const GpuCmd *c, VkBufferImageCopy2 *r, uint64_t *bytes) {
    if (!c->c || c->c >= MAX_IMAGES || !images[c->c].h) return false;
    const Image *m = &images[c->c];
    const Format *f = &formats[m->format];
    if (c->x >= m->levels || c->d > UINT32_MAX) return false;
    uint32_t n = c->d ? (uint32_t)c->d : 1, mw = at_least_1(m->w >> c->x), mh = at_least_1(m->h_ >> c->x), md = at_least_1(m->d >> c->x);
    bool volume = m->d > 1;
    uint32_t depth = volume ? md : m->layers;
    if (!c->z || !c->w || c->z > mw || c->w > mh || c->y >= depth || n > depth - c->y) return false;
    *bytes = (uint64_t)((c->z + f->block - 1) / f->block) * ((c->w + f->block - 1) / f->block) * f->bytes * n;
    *r = (VkBufferImageCopy2){
        .sType = VK_STRUCTURE_TYPE_BUFFER_IMAGE_COPY_2, .bufferOffset = c->b, .imageSubresource = {aspect(m->format), c->x, volume ? 0 : c->y, volume ? 1 : n},
        .imageOffset = {0, 0, volume ? (int32_t)c->y : 0}, .imageExtent = {c->z, c->w, volume ? n : 1},
    };
    return !(c->b % f->bytes) && !(c->b & 3);
}

static int32_t check(const Stream *s) {
#define BAD(...) do { char t_[256]; snprintf(t_, sizeof t_, __VA_ARGS__); return ts_fail(ERR_STREAM, "command %zu (op %u): %s", i, c->op, t_); } while (0)
    uint32_t batches = 0, queue = 0, scopes = 0, depth = 0, open[16];
    bool raster = false, presented = false;
    for (size_t i = 0; i < s->n; i++) {
        const GpuCmd *c = &s->cmds[i];
        if (c->op >= COUNT(op_fields)) BAD("unknown op");
        uint32_t set = (c->pipeline ? P : 0) | (c->push_at || c->push_len ? U : 0) | (c->a ? A : 0) | (c->b ? B : 0) | (c->c ? C : 0) | (c->d ? D : 0) | (c->x ? X : 0) | (c->y ? Y : 0) | (c->z ? Z : 0) | (c->w ? W : 0);
        if (set & ~(uint32_t)op_fields[c->op]) BAD("sets a field it does not use (mask %x)", set & ~(uint32_t)op_fields[c->op]);
        if (!batches && c->op != TS_OP_BATCH && c->op != TS_OP_NOP) BAD("the stream must start with BATCH");
        bool draws = c->op == TS_OP_DRAW || c->op == TS_OP_DRAW_MESH_INDIRECT_COUNT;
        if (draws && !raster) BAD("draw outside RASTER_BEGIN and RASTER_END");
        if (raster && !draws && c->op != TS_OP_NOP && c->op != TS_OP_VIEWPORT && c->op != TS_OP_RASTER_END && c->op != TS_OP_SCOPE_BEGIN && c->op != TS_OP_SCOPE_END) BAD("not allowed while rasterising");
        if (op_fields[c->op] & P) {
            if (!c->pipeline || c->pipeline >= MAX_PIPELINES || !pipelines[c->pipeline].h) BAD("pipeline %u does not exist", c->pipeline);
            uint32_t want = !draws ? TS_PIPE_COMPUTE : c->op == TS_OP_DRAW ? TS_PIPE_GRAPHICS : TS_PIPE_MESH;
            if (pipelines[c->pipeline].kind != want) BAD("pipeline %u is of kind %u, not %u", c->pipeline, pipelines[c->pipeline].kind, want);
            if (c->push_len & 3 || c->push_len > PUSH_BYTES || !side(s, c->push_at, c->push_len, 1)) BAD("push constants %u + %u", c->push_at, c->push_len);
            if (c->push_len != pipelines[c->pipeline].push) BAD("pipeline %u takes %u push bytes, not %u", c->pipeline, pipelines[c->pipeline].push, c->push_len);
        }
        switch (c->op) {
        case TS_OP_BATCH:
            if (depth) BAD("scope %u is still open", open[depth - 1]);
            if (batches == MAX_BATCHES - 1) BAD("too many batches");
            if (c->x > 1) BAD("queue %u", c->x);
            if (c->y > batches || c->z > batches) BAD("waits for a batch that has not been started");
            queue = c->x;
            batches++;
            break;
        case TS_OP_BARRIERS: {
            if (c->x > MAX_BARRIERS || !side(s, c->a, c->x, sizeof(GpuBarrier))) BAD("barrier records");
            for (uint32_t k = 0; k < c->x; k++) {
                GpuBarrier b;
                memcpy(&b, s->data + c->a + k * sizeof b, sizeof b);
                if (b.before >= COUNT(states) || b.after >= COUNT(states)) BAD("barrier %u: state", k);
                if (b.kind == TS_KIND_IMAGE) {
                    if (!b.slot || b.slot >= MAX_IMAGES || !images[b.slot].h) BAD("barrier %u: image %u does not exist", k, b.slot);
                    const Image *m = &images[b.slot];
                    VkImageSubresourceRange r;
                    if (b.after == TS_STATE_NONE) BAD("barrier %u: an image cannot go to NONE", k);
                    const State *p = &states[b.before], *q = &states[b.after];
                    if ((is_depth(m->format) ? p->depth : p->color) == NO_LAYOUT || (is_depth(m->format) ? q->depth : q->color) == NO_LAYOUT) BAD("barrier %u: image %u cannot be in state %u or %u", k, b.slot, b.before, b.after);
                    if (!image_range(m, &b, &r)) BAD("barrier %u: image %u has no such mips or layers", k, b.slot);
                } else if (b.kind == TS_KIND_BUFFER) {
                    if (b.slot >= MAX_BUFFERS || !buffers[b.slot].h) BAD("barrier %u: buffer %u does not exist", k, b.slot);
                } else if (b.kind == TS_KIND_ACCEL) {
                    if (!b.slot || b.slot >= MAX_ACCELS || !accels[b.slot].h) BAD("barrier %u: acceleration structure %u does not exist", k, b.slot);
                } else BAD("barrier %u: kind %u", k, b.kind);
            }
            break;
        }
        case TS_OP_RASTER_BEGIN: {
            PassTargets t;
            if (queue) BAD("raster on the async queue");
            if (!side(s, c->a, 1, sizeof t)) BAD("PassTargets");
            memcpy(&t, s->data + c->a, sizeof t);
            for (int k = 0; k < 4; k++) {
                const uint32_t *k4 = &t.color[k * 4];
                if (!k4[0]) continue;
                if (k4[0] >= MAX_IMAGES || !images[k4[0]].targets || is_depth(images[k4[0]].format)) BAD("colour target %d: image %u", k, k4[0]);
                if (k4[1] > TS_LOAD_DISCARD || (k4[3] & 0xFFFF) >= images[k4[0]].levels || k4[3] >> 16 >= images[k4[0]].layers) BAD("colour target %d: load, mip or layer", k);
            }
            if (t.depth_slot && (t.depth_slot >= MAX_IMAGES || !images[t.depth_slot].targets || !is_depth(images[t.depth_slot].format) || t.depth_layer >= images[t.depth_slot].layers || t.depth_load > TS_LOAD_DISCARD)) BAD("depth target %u", t.depth_slot);
            if (!t.width || !t.height) BAD("empty render area");
            raster = true;
            break;
        }
        case TS_OP_RASTER_END:
            if (!raster) BAD("no raster pass is open");
            raster = false;
            break;
        case TS_OP_VIEWPORT:
            if (c->a > 1 || !c->z || !c->w) BAD("empty viewport");
            break;
        case TS_OP_DISPATCH:
            break;
        case TS_OP_DISPATCH_INDIRECT:
            if (c->b & 3 || !buffer_span(c->a, c->b, 12)) BAD("indirect buffer %llu + %llu", (unsigned long long)c->a, (unsigned long long)c->b);
            break;
        case TS_OP_DRAW:
            break;
        case TS_OP_DRAW_MESH_INDIRECT_COUNT:
            if (c->b & 3 || c->y & 3 || (c->x > 1 && c->y < 12) || (c->x && !buffer_span(c->a, c->b, (uint64_t)(c->x - 1) * c->y + 12))) BAD("argument buffer %llu", (unsigned long long)c->a);
            if (c->c ? c->d & 3 || !buffer_span(c->c, c->d, 4) : c->d != 0) BAD("count buffer %llu", (unsigned long long)c->c);
            break;
        case TS_OP_COPY_BUFFER:
            if (!c->x || !buffer_span(c->a, c->b, c->x) || !c->c || !buffer_span(c->c, c->d, c->x)) BAD("copy of %u bytes from buffer %llu to %llu", c->x, (unsigned long long)c->a, (unsigned long long)c->c);
            break;
        case TS_OP_COPY_TO_IMAGE:
        case TS_OP_COPY_FROM_IMAGE: {
            VkBufferImageCopy2 r;
            uint64_t bytes;
            if (!image_region(c, &r, &bytes)) BAD("image %llu: mip %u, layer %u, size %ux%u, or a misaligned offset", (unsigned long long)c->c, c->x, c->y, c->z, c->w);
            if ((c->op == TS_OP_COPY_FROM_IMAGE && !c->a) || !buffer_span(c->a, c->b, bytes)) BAD("buffer %llu is too small for %llu bytes", (unsigned long long)c->a, (unsigned long long)bytes);
            break;
        }
        case TS_OP_FILL:
            if (!c->a || c->b & 3 || c->x & 3 || !c->x || !buffer_span(c->a, c->b, c->x)) BAD("fill of buffer %llu", (unsigned long long)c->a);
            break;
        case TS_OP_ACCEL_BUILD:
            if (!c->x || c->x > MAX_BUILDS || !side(s, c->a, c->x, sizeof(AccelBuild))) BAD("build records");
            for (uint32_t k = 0; k < c->x; k++) {
                AccelBuild b;
                memcpy(&b, s->data + c->a + k * sizeof b, sizeof b);
                if (!b.slot || b.slot >= MAX_ACCELS || !accels[b.slot].h) BAD("build %u: acceleration structure %u does not exist", k, b.slot);
                if (b.kind == ACCEL_COMPACT) {
                    if (b.count >= MAX_ACCELS || !accels[b.count].h) BAD("build %u: no source %u to compact", k, b.count);
                    continue;
                }
                const Accel *a = &accels[b.slot];
                if (b.kind != (a->kind & ACCEL_KIND)) BAD("build %u: kind %u differs from acceleration structure %u", k, b.kind, b.slot);
                if (b.count > a->count || b.max_vertex > a->max_vertex) BAD("build %u: larger than acceleration structure %u was made for", k, b.slot);
                if (!b.scratch || b.scratch % G.scratch_align) BAD("build %u: scratch address must be a multiple of %u", k, G.scratch_align);
                if (b.flags & BUILD_UPDATE && !(a->kind & ACCEL_UPDATE)) BAD("build %u: acceleration structure %u was not made with ACCEL_UPDATE", k, b.slot);
                if (b.kind == ACCEL_TLAS ? b.instances & 15 : !b.vertices || !b.stride) BAD("build %u: input addresses", k);
            }
            break;
        case TS_OP_SCOPE_BEGIN:
            if (++scopes > MAX_SCOPES || depth == COUNT(open)) BAD("too many scopes");
            if (c->x == SCOPE_FRAME) BAD("scope id is reserved");
            open[depth++] = c->x;
            break;
        case TS_OP_SCOPE_END:
            if (!depth || open[depth - 1] != c->x) BAD("does not close scope %u", c->x);
            depth--;
            break;
        case TS_OP_PRESENT:
            if (queue) BAD("present on the async queue");
            if (presented) BAD("second present");
            if (!c->a || c->a >= MAX_IMAGES || !images[c->a].h || is_depth(images[c->a].format)) BAD("image %llu", (unsigned long long)c->a);
            presented = true;
            break;
        default: break;
        }
        if (c->op == TS_OP_BATCH && raster) BAD("a raster pass is still open");
    }
    if (raster || depth) return ts_fail(ERR_STREAM, "the stream ends inside a %s", raster ? "raster pass" : "scope");
    return ST_OK;
#undef BAD
}

/* ---- replay ---- */

typedef struct {
    VkCommandBuffer cb;
    uint32_t queue, frame_scope;
    uint64_t wait_other; /* timeline value of the other queue, 0 = none */
    uint64_t value;
    bool presents;
} Batch;

static void stamp(VkCommandBuffer cb, Slot *s, uint32_t queue, uint32_t query) {
    if (queue && !G.stamps_async) return;
    vkCmdWriteTimestamp2(cb, ST2(ALL_COMMANDS_BIT), s->stamps, query);
}

static void full_barrier(VkCommandBuffer cb) {
    VkMemoryBarrier2 m = {.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER_2, .srcStageMask = ST2(ALL_COMMANDS_BIT), .srcAccessMask = AC2(MEMORY_WRITE_BIT), .dstStageMask = ST2(ALL_COMMANDS_BIT), .dstAccessMask = AC2(MEMORY_READ_BIT) | AC2(MEMORY_WRITE_BIT)};
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = 1, .pMemoryBarriers = &m};
    vkCmdPipelineBarrier2(cb, &d);
}

static void do_barriers(const Batch *b, const uint8_t *at, uint32_t n) {
    static VkImageMemoryBarrier2 ib[MAX_BARRIERS];
    uint32_t k = 0;
    VkMemoryBarrier2 m = {.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER_2};
    for (uint32_t i = 0; i < n; i++) {
        GpuBarrier r;
        memcpy(&r, at + i * sizeof r, sizeof r);
        State p = states[r.before], q = states[r.after];
        clip_to_queue(b->queue, &p.stage, &p.access);
        clip_to_queue(b->queue, &q.stage, &q.access);
        if (r.kind != TS_KIND_IMAGE) {
            if (r.kind == TS_KIND_BUFFER) buffers[r.slot].last = G.frame;
            else accels[r.slot].last = G.frame;
            m.srcStageMask |= p.stage, m.srcAccessMask |= p.access;
            if (r.after != TS_STATE_NONE) m.dstStageMask |= q.stage, m.dstAccessMask |= q.access;
            continue;
        }
        Image *g = &images[r.slot];
        g->last = G.frame;
        ib[k] = (VkImageMemoryBarrier2){
            .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2, .srcStageMask = p.stage, .srcAccessMask = p.access, .dstStageMask = q.stage, .dstAccessMask = q.access,
            .oldLayout = is_depth(g->format) ? p.depth : p.color, .newLayout = is_depth(g->format) ? q.depth : q.color,
            .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = g->h,
        };
        image_range(g, &r, &ib[k].subresourceRange);
        k++;
    }
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = m.dstStageMask ? 1 : 0, .pMemoryBarriers = &m, .imageMemoryBarrierCount = k, .pImageMemoryBarriers = ib};
    if (d.memoryBarrierCount || k) vkCmdPipelineBarrier2(b->cb, &d);
}

static void set_view(VkCommandBuffer cb, bool viewport, float x, float y, uint32_t w, uint32_t h) {
    VkViewport v = {x, y, (float)w, (float)h, 0, 1};
    VkRect2D r = {{(int32_t)x, (int32_t)y}, {w, h}};
    if (viewport) vkCmdSetViewport(cb, 0, 1, &v);
    vkCmdSetScissor(cb, 0, 1, &r);
}

static VkAttachmentLoadOp load_op(uint32_t l) { return l == TS_LOAD_LOAD ? VK_ATTACHMENT_LOAD_OP_LOAD : l == TS_LOAD_CLEAR ? VK_ATTACHMENT_LOAD_OP_CLEAR : VK_ATTACHMENT_LOAD_OP_DONT_CARE; }

static void do_raster(VkCommandBuffer cb, const PassTargets *t) {
    VkRenderingAttachmentInfo c[4], z = {.sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO};
    uint32_t n = 0;
    for (uint32_t i = 0; i < 4; i++) {
        const uint32_t *k = &t->color[i * 4];
        c[i] = (VkRenderingAttachmentInfo){.sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO};
        if (!k[0]) continue;
        Image *m = &images[k[0]];
        m->last = G.frame;
        c[i].imageView = m->targets[(k[3] & 0xFFFF) + (k[3] >> 16) * m->levels];
        c[i].imageLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        c[i].loadOp = load_op(k[1]);
        c[i].storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        for (int b = 0; b < 4; b++) c[i].clearValue.color.float32[b] = (float)(k[2] >> 8 * b & 255) / 255.0f;
        if (formats[m->format].kind == 1) c[i].clearValue.color = (VkClearColorValue){.uint32 = {k[2], k[2], k[2], k[2]}};
        n = i + 1;
    }
    if (t->depth_slot) {
        Image *m = &images[t->depth_slot];
        m->last = G.frame;
        bool read = t->flags & TARGET_DEPTH_READ;
        z.imageView = m->targets[t->depth_layer * m->levels];
        z.imageLayout = read ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL : VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL;
        z.loadOp = read ? VK_ATTACHMENT_LOAD_OP_LOAD : load_op(t->depth_load);
        z.storeOp = read ? VK_ATTACHMENT_STORE_OP_NONE : VK_ATTACHMENT_STORE_OP_STORE;
        z.clearValue.depthStencil.depth = t->flags & TARGET_CLEAR_ONE ? 1.0f : 0.0f;
    }
    VkRenderingInfo r = {.sType = VK_STRUCTURE_TYPE_RENDERING_INFO, .renderArea = {{0, 0}, {t->width, t->height}}, .layerCount = 1, .colorAttachmentCount = n, .pColorAttachments = c, .pDepthAttachment = t->depth_slot ? &z : NULL};
    vkCmdBeginRendering(cb, &r);
    set_view(cb, true, 0, 0, t->width, t->height);
}

static void do_builds(VkCommandBuffer cb, const uint8_t *at, uint32_t n) {
    static VkAccelerationStructureGeometryKHR g[MAX_BUILDS];
    static VkAccelerationStructureBuildGeometryInfoKHR b[MAX_BUILDS];
    static VkAccelerationStructureBuildRangeInfoKHR r[MAX_BUILDS];
    static const VkAccelerationStructureBuildRangeInfoKHR *rp[MAX_BUILDS];
    static uint32_t ask[MAX_BUILDS];
    uint32_t k = 0, asks = 0;
    for (uint32_t i = 0; i < n; i++) {
        AccelBuild a;
        memcpy(&a, at + i * sizeof a, sizeof a);
        Accel *x = &accels[a.slot];
        x->last = G.frame;
        if (a.kind == ACCEL_COMPACT) {
            accels[a.count].last = G.frame;
            VkCopyAccelerationStructureInfoKHR ci = {.sType = VK_STRUCTURE_TYPE_COPY_ACCELERATION_STRUCTURE_INFO_KHR, .src = accels[a.count].h, .dst = x->h, .mode = VK_COPY_ACCELERATION_STRUCTURE_MODE_COMPACT_KHR};
            vkCmdCopyAccelerationStructureKHR(cb, &ci);
            continue;
        }
        bool top = a.kind == ACCEL_TLAS, update = a.flags & BUILD_UPDATE;
        g[k] = geometry(x->kind, a.vertices, a.indices, a.instances, a.stride, a.max_vertex);
        b[k] = (VkAccelerationStructureBuildGeometryInfoKHR){
            .sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_GEOMETRY_INFO_KHR, .type = top ? VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR : VK_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL_KHR,
            .flags = build_flags(x->kind), .mode = update ? VK_BUILD_ACCELERATION_STRUCTURE_MODE_UPDATE_KHR : VK_BUILD_ACCELERATION_STRUCTURE_MODE_BUILD_KHR,
            .srcAccelerationStructure = update ? x->h : VK_NULL_HANDLE, .dstAccelerationStructure = x->h, .geometryCount = 1, .pGeometries = &g[k], .scratchData.deviceAddress = a.scratch,
        };
        r[k] = (VkAccelerationStructureBuildRangeInfoKHR){.primitiveCount = a.count};
        rp[k] = &r[k];
        k++;
        if (x->kind & ACCEL_ALLOW_COMPACT) ask[asks++] = a.slot;
    }
    if (k) vkCmdBuildAccelerationStructuresKHR(cb, k, b, rp);
    if (!asks) return;
    VkMemoryBarrier2 m = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER_2, .srcStageMask = ST2(ACCELERATION_STRUCTURE_BUILD_BIT_KHR), .srcAccessMask = AC2(ACCELERATION_STRUCTURE_WRITE_BIT_KHR),
        .dstStageMask = ST2(ACCELERATION_STRUCTURE_BUILD_BIT_KHR), .dstAccessMask = AC2(ACCELERATION_STRUCTURE_READ_BIT_KHR),
    };
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .memoryBarrierCount = 1, .pMemoryBarriers = &m};
    vkCmdPipelineBarrier2(cb, &d);
    for (uint32_t i = 0; i < asks; i++) {
        /* On the GPU's time line: an earlier frame may still write this query. */
        vkCmdResetQueryPool(cb, G.compact, ask[i], 1);
        vkCmdWriteAccelerationStructuresPropertiesKHR(cb, 1, &accels[ask[i]].h, VK_QUERY_TYPE_ACCELERATION_STRUCTURE_COMPACTED_SIZE_KHR, G.compact, ask[i]);
        accels[ask[i]].compact_asked = G.frame;
    }
}

static void swap_layout(VkCommandBuffer cb, VkPipelineStageFlags2 ss, VkAccessFlags2 sa, VkPipelineStageFlags2 ds, VkAccessFlags2 da, VkImageLayout from, VkImageLayout to) {
    VkImageMemoryBarrier2 b = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2, .srcStageMask = ss, .srcAccessMask = sa, .dstStageMask = ds, .dstAccessMask = da, .oldLayout = from, .newLayout = to,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = G.swap_images[G.swap_index], .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
    };
    VkDependencyInfo d = {.sType = VK_STRUCTURE_TYPE_DEPENDENCY_INFO, .imageMemoryBarrierCount = 1, .pImageMemoryBarriers = &b};
    vkCmdPipelineBarrier2(cb, &d);
}

/* image 0 clears the window: a frame without PRESENT still owes the swapchain something. */
static void do_present(Batch *b, uint32_t image) {
    b->presents = true;
    if (image) images[image].last = G.frame;
    if (!G.surface) return;
    swap_layout(b->cb, ST2(ALL_TRANSFER_BIT), 0, ST2(ALL_TRANSFER_BIT), AC2(TRANSFER_WRITE_BIT), LAY(UNDEFINED), LAY(TRANSFER_DST_OPTIMAL));
    if (image) {
        const Image *m = &images[image];
        VkImageBlit2 r = {
            .sType = VK_STRUCTURE_TYPE_IMAGE_BLIT_2, .srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, .srcOffsets = {{0, 0, 0}, {(int32_t)m->w, (int32_t)m->h_, 1}},
            .dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, .dstOffsets = {{0, 0, 0}, {(int32_t)G.swap_w, (int32_t)G.swap_h, 1}},
        };
        VkBlitImageInfo2 i = {
            .sType = VK_STRUCTURE_TYPE_BLIT_IMAGE_INFO_2, .srcImage = m->h, .srcImageLayout = LAY(TRANSFER_SRC_OPTIMAL), .dstImage = G.swap_images[G.swap_index], .dstImageLayout = LAY(TRANSFER_DST_OPTIMAL),
            .regionCount = 1, .pRegions = &r, .filter = m->w == G.swap_w && m->h_ == G.swap_h ? VK_FILTER_NEAREST : VK_FILTER_LINEAR,
        };
        vkCmdBlitImage2(b->cb, &i);
    } else {
        VkClearColorValue black = {.float32 = {0, 0, 0, 1}};
        VkImageSubresourceRange all = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
        vkCmdClearColorImage(b->cb, G.swap_images[G.swap_index], LAY(TRANSFER_DST_OPTIMAL), &black, 1, &all);
    }
    swap_layout(b->cb, ST2(ALL_TRANSFER_BIT), AC2(TRANSFER_WRITE_BIT), 0, 0, LAY(TRANSFER_DST_OPTIMAL), LAY(PRESENT_SRC_KHR));
}

static uint64_t ring_at(uint64_t slot, uint64_t offset) { return slot ? offset : offset + G.frame % SLOTS * G.ring_bytes; }

static VkBuffer use_buffer(uint64_t slot) {
    buffers[slot].last = G.frame;
    return buffers[slot].h;
}

static int32_t batch_open(Batch *b, Slot *s, uint32_t used[2], uint32_t queue) {
    b->queue = G.async ? queue : 0;
    b->cb = s->cb[b->queue][used[b->queue]++];
    VkCommandBufferBeginInfo bi = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    TRY(vkBeginCommandBuffer(b->cb, &bi));
    vkCmdBindDescriptorSets(b->cb, VK_PIPELINE_BIND_POINT_COMPUTE, G.layout, 0, 1, &G.set, 0, NULL);
    if (!b->queue) vkCmdBindDescriptorSets(b->cb, VK_PIPELINE_BIND_POINT_GRAPHICS, G.layout, 0, 1, &G.set, 0, NULL);
    b->frame_scope = UINT32_MAX;
    if (!b->queue || G.stamps_async) {
        b->frame_scope = s->scope_count++;
        s->scopes[b->frame_scope].scope = SCOPE_FRAME;
        s->scopes[b->frame_scope].queue = b->queue;
        s->scopes[b->frame_scope].begin = s->queries++;
        s->scopes[b->frame_scope].end = s->queries++;
        stamp(b->cb, s, b->queue, s->scopes[b->frame_scope].begin);
    }
    return ST_OK;
}

static int32_t batch_close(Batch *b, Slot *s) {
    if (b->frame_scope != UINT32_MAX) stamp(b->cb, s, b->queue, s->scopes[b->frame_scope].end);
    TRY(vkEndCommandBuffer(b->cb));
    return ST_OK;
}

static int32_t replay(const Stream *s, Slot *slot, Batch *batches, uint32_t *count) {
    uint32_t used[2] = {0}, open[16], depth = 0, bound = 0;
    Batch *b = NULL;
    uint64_t next[2] = {G.submitted[0], G.submitted[1]}; /* the first batch of a queue also waits for the other queue's last frame */
    bool seen[2] = {false, false};
    *count = 0;
    for (size_t i = 0; i < s->n; i++) {
        const GpuCmd *c = &s->cmds[i];
        if (op_fields[c->op] & P) {
            Pipeline *p = &pipelines[c->pipeline];
            p->last = G.frame;
            if (bound != c->pipeline) vkCmdBindPipeline(b->cb, p->kind == TS_PIPE_COMPUTE ? VK_PIPELINE_BIND_POINT_COMPUTE : VK_PIPELINE_BIND_POINT_GRAPHICS, p->h);
            bound = c->pipeline;
            if (c->push_len) vkCmdPushConstants(b->cb, G.layout, VK_SHADER_STAGE_ALL, 0, c->push_len, s->data + c->push_at);
        }
        switch (c->op) {
        case TS_OP_BATCH: {
            if (b) {
                int32_t r = batch_close(b, slot);
                if (r) return r;
            }
            b = &batches[(*count)++];
            *b = (Batch){0};
            bound = 0;
            int32_t r = batch_open(b, slot, used, c->x);
            if (r) return r;
            if (!seen[b->queue] && G.async) b->wait_other = G.submitted[!b->queue];
            seen[b->queue] = true;
            uint32_t deps[2] = {c->y, c->z};
            bool same = false;
            for (int k = 0; k < 2; k++) {
                if (!deps[k]) continue;
                const Batch *o = &batches[deps[k] - 1];
                if (o->queue == b->queue) same = true;
                else if (o->value > b->wait_other) b->wait_other = o->value;
            }
            /* What a semaphore would have ordered, had the batches been on two queues. */
            if (same) full_barrier(b->cb);
            b->value = ++next[b->queue];
            break;
        }
        case TS_OP_BARRIERS: do_barriers(b, s->data + c->a, c->x); break;
        case TS_OP_RASTER_BEGIN: {
            PassTargets t;
            memcpy(&t, s->data + c->a, sizeof t);
            do_raster(b->cb, &t);
            break;
        }
        case TS_OP_RASTER_END: vkCmdEndRendering(b->cb); break;
        case TS_OP_VIEWPORT: set_view(b->cb, !c->a, (float)c->x, (float)c->y, c->z, c->w); break;
        case TS_OP_DISPATCH: vkCmdDispatch(b->cb, c->x, c->y, c->z); break;
        case TS_OP_DISPATCH_INDIRECT: vkCmdDispatchIndirect(b->cb, use_buffer(c->a), ring_at(c->a, c->b)); break;
        case TS_OP_DRAW: vkCmdDraw(b->cb, c->x, c->y, c->z, c->w); break;
        case TS_OP_DRAW_MESH_INDIRECT_COUNT: {
            VkBuffer args = use_buffer(c->a);
            if (c->c) vkCmdDrawMeshTasksIndirectCountEXT(b->cb, args, ring_at(c->a, c->b), use_buffer(c->c), ring_at(c->c, c->d), c->x, c->y ? c->y : 12);
            else if (c->x) vkCmdDrawMeshTasksIndirectEXT(b->cb, args, ring_at(c->a, c->b), c->x, c->y ? c->y : 12);
            break;
        }
        case TS_OP_COPY_BUFFER: {
            VkBufferCopy2 r = {.sType = VK_STRUCTURE_TYPE_BUFFER_COPY_2, .srcOffset = ring_at(c->a, c->b), .dstOffset = c->d, .size = c->x};
            VkCopyBufferInfo2 ci = {.sType = VK_STRUCTURE_TYPE_COPY_BUFFER_INFO_2, .srcBuffer = use_buffer(c->a), .dstBuffer = use_buffer(c->c), .regionCount = 1, .pRegions = &r};
            vkCmdCopyBuffer2(b->cb, &ci);
            break;
        }
        case TS_OP_COPY_TO_IMAGE:
        case TS_OP_COPY_FROM_IMAGE: {
            VkBufferImageCopy2 r;
            uint64_t bytes;
            image_region(c, &r, &bytes);
            r.bufferOffset = ring_at(c->a, c->b);
            images[c->c].last = G.frame;
            if (c->op == TS_OP_COPY_TO_IMAGE) {
                VkCopyBufferToImageInfo2 ci = {.sType = VK_STRUCTURE_TYPE_COPY_BUFFER_TO_IMAGE_INFO_2, .srcBuffer = use_buffer(c->a), .dstImage = images[c->c].h, .dstImageLayout = LAY(TRANSFER_DST_OPTIMAL), .regionCount = 1, .pRegions = &r};
                vkCmdCopyBufferToImage2(b->cb, &ci);
            } else {
                VkCopyImageToBufferInfo2 ci = {.sType = VK_STRUCTURE_TYPE_COPY_IMAGE_TO_BUFFER_INFO_2, .srcImage = images[c->c].h, .srcImageLayout = LAY(TRANSFER_SRC_OPTIMAL), .dstBuffer = use_buffer(c->a), .regionCount = 1, .pRegions = &r};
                vkCmdCopyImageToBuffer2(b->cb, &ci);
            }
            break;
        }
        case TS_OP_FILL: vkCmdFillBuffer(b->cb, use_buffer(c->a), c->b, c->x, c->y); break;
        case TS_OP_ACCEL_BUILD: do_builds(b->cb, s->data + c->a, c->x); break;
        case TS_OP_SCOPE_BEGIN: {
            open[depth] = UINT32_MAX;
            if (!b->queue || G.stamps_async) {
                uint32_t k = open[depth] = slot->scope_count++;
                slot->scopes[k].scope = c->x;
                slot->scopes[k].queue = b->queue;
                slot->scopes[k].begin = slot->queries++;
                slot->scopes[k].end = slot->queries++;
                stamp(b->cb, slot, b->queue, slot->scopes[k].begin);
            }
            depth++;
            if (G.debug_names) {
                char name[32];
                snprintf(name, sizeof name, "scope %u", c->x);
                VkDebugUtilsLabelEXT l = {.sType = VK_STRUCTURE_TYPE_DEBUG_UTILS_LABEL_EXT, .pLabelName = name};
                vkCmdBeginDebugUtilsLabelEXT(b->cb, &l);
            }
            break;
        }
        case TS_OP_SCOPE_END:
            if (G.debug_names) vkCmdEndDebugUtilsLabelEXT(b->cb);
            if (open[--depth] != UINT32_MAX) stamp(b->cb, slot, b->queue, slot->scopes[open[depth]].end);
            break;
        case TS_OP_PRESENT: do_present(b, (uint32_t)c->a); break;
        default: break;
        }
    }
    bool presented = !G.surface;
    for (uint32_t i = 0; i < *count; i++) presented |= batches[i].presents;
    if (b) {
        int32_t r = batch_close(b, slot);
        if (r) return r;
    }
    if (!presented) {
        b = &batches[(*count)++];
        *b = (Batch){0};
        int32_t r = batch_open(b, slot, used, 0);
        if (r) return r;
        b->value = ++next[0];
        do_present(b, 0);
        r = batch_close(b, slot);
        if (r) return r;
    }
    return ST_OK;
}

static VkSemaphoreSubmitInfo sem(VkSemaphore s, uint64_t v, VkPipelineStageFlags2 stage) {
    return (VkSemaphoreSubmitInfo){.sType = VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO, .semaphore = s, .value = v, .stageMask = stage};
}

/* A stream that fails the check is replaced by an empty frame, so the frame cycle stays whole. */
int32_t ts_submit(const GpuCmd *cmds, size_t n, const uint8_t *data, size_t bytes) {
    if (!G.device) return ts_fail(ERR_ARG, "the bridge is not open");
    if (!G.open_frame) return ts_fail(ERR_ARG, "submit without begin_frame");
    G.open_frame = false;
    if (G.lost) return ST_LOST;
    Slot *slot = &G.slot[G.frame % SLOTS];
    tp_crash_stream(G.frame, cmds, n, data, bytes);
    Stream s = {cmds, n, data, bytes};
    int32_t verdict = check(&s);
    if (verdict) s.n = 0;

    Batch b[MAX_BATCHES];
    uint32_t count;
    int32_t r = replay(&s, slot, b, &count);
    if (r) {
        /* Recording only fails when memory or the device is gone. */
        device_lost("recording");
        return ST_LOST;
    }
    uint64_t last[2] = {G.submitted[0], G.submitted[1]};
    for (uint32_t i = 0; i < count; i++) {
        VkSemaphoreSubmitInfo w[2], g[2];
        uint32_t wn = 0, gn = 0;
        bool shows = b[i].presents && G.surface;
        if (b[i].wait_other) w[wn++] = sem(G.timeline[!b[i].queue], b[i].wait_other, ST2(ALL_COMMANDS_BIT));
        if (shows) w[wn++] = sem(slot->acquired, 0, ST2(ALL_TRANSFER_BIT));
        g[gn++] = sem(G.timeline[b[i].queue], b[i].value, ST2(ALL_COMMANDS_BIT));
        if (shows) g[gn++] = sem(G.swap_done[G.swap_index], 0, ST2(ALL_COMMANDS_BIT));
        VkCommandBufferSubmitInfo ci = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO, .commandBuffer = b[i].cb};
        VkSubmitInfo2 si = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO_2, .waitSemaphoreInfoCount = wn, .pWaitSemaphoreInfos = w, .commandBufferInfoCount = 1, .pCommandBufferInfos = &ci, .signalSemaphoreInfoCount = gn, .pSignalSemaphoreInfos = g};
        VkResult e = vkQueueSubmit2(G.queue[b[i].queue], 1, &si, VK_NULL_HANDLE);
        if (e != VK_SUCCESS) {
            vk_fail(e, "vkQueueSubmit2");
            device_lost("submit");
            return ST_LOST;
        }
        last[b[i].queue] = b[i].value;
    }
    memcpy(G.submitted, last, sizeof last);
    memcpy(slot->value, last, sizeof last);
    slot->frame = G.frame;
    slot->harvested = false;
    G.history[G.frame % HISTORY].frame = G.frame;
    G.history[G.frame % HISTORY].input = tp_last_input();
    memcpy(G.history[G.frame % HISTORY].value, last, sizeof last);
    if (!G.surface) return verdict;

    VkPresentIdKHR i1 = {.sType = VK_STRUCTURE_TYPE_PRESENT_ID_KHR, .swapchainCount = 1, .pPresentIds = &G.frame};
    VkPresentId2KHR i2 = {.sType = VK_STRUCTURE_TYPE_PRESENT_ID_2_KHR, .swapchainCount = 1, .pPresentIds = &G.frame};
    VkPresentInfoKHR pi = {
        .sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR, .pNext = G.present_wait == 2 ? (void *)&i2 : G.present_wait == 1 ? (void *)&i1 : NULL,
        .waitSemaphoreCount = 1, .pWaitSemaphores = &G.swap_done[G.swap_index], .swapchainCount = 1, .pSwapchains = &G.swap, .pImageIndices = &G.swap_index,
    };
    VkResult e = vkQueuePresentKHR(G.queue[0], &pi);
    if (e == VK_SUBOPTIMAL_KHR || e == VK_ERROR_OUT_OF_DATE_KHR) G.swap_dirty = true;
    else if (e != VK_SUCCESS) return vk_fail(e, "vkQueuePresentKHR");
    if (G.pacer) {
        SDL_LockMutex(G.pace_lock);
        G.pace_asked = G.frame;
        SDL_BroadcastCondition(G.pace_cond);
        SDL_UnlockMutex(G.pace_lock);
    }
    return verdict;
}
