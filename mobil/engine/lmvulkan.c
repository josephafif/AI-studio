/* Lennarts motor på grafikkortet (Vulkan) för LFM2/LFM3 i kvantläge 2 (int8 med en skala per 64 vikter).
 *
 * Inkluderas i slutet av lmengine.c när LM_VULKAN är definierat. Vulkan laddas när programmet körs
 * (vulkan-1.dll på Windows, libvulkan.so på Android och Linux), så motorn fungerar som förut på datorer
 * och telefoner utan Vulkan: lm_gpu_start svarar då 0 och allt räknas på processorn.
 *
 * Upplägg: alla vikter laddas upp en gång (int8 som de är). Ett pass – ett token när svaret skrivs, upp
 * till 32 när en prompt läses in – spelas in som ett kommandobuffert med alla lagren och körs i sin helhet
 * på grafikkortet; bara logits läses tillbaka. Programmen (mobil/engine/shaders) adresserar minnet direkt
 * med buffer device address (Vulkan 1.2), så det behövs inga deskriptorer. När svaret skrivs är det
 * minnets bandbredd som räknas: ett RX 6700 XT läser 384 GB/s mot 40–80 GB/s för en dators vanliga RAM.
 *
 * Tillståndet är detsamma som på processorn (positionen och cacharna, indexerade med position), så
 * lm_reset och lm_rewind fungerar oförändrat. */
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif
#include <stdarg.h>
#include "lmvulkan_spv.h"

#define VKFUNCS(X) \
    X(vkCreateInstance) X(vkDestroyInstance) X(vkEnumeratePhysicalDevices) X(vkGetPhysicalDeviceProperties) \
    X(vkGetPhysicalDeviceFeatures2) X(vkGetPhysicalDeviceProperties2) X(vkGetPhysicalDeviceQueueFamilyProperties) \
    X(vkGetPhysicalDeviceMemoryProperties) X(vkCreateDevice) X(vkGetDeviceProcAddr)
#define VKDEVFUNCS(X) \
    X(vkDestroyDevice) X(vkGetDeviceQueue) X(vkCreateBuffer) X(vkDestroyBuffer) X(vkGetBufferMemoryRequirements) \
    X(vkAllocateMemory) X(vkFreeMemory) X(vkBindBufferMemory) X(vkMapMemory) X(vkUnmapMemory) \
    X(vkFlushMappedMemoryRanges) X(vkInvalidateMappedMemoryRanges) X(vkGetBufferDeviceAddress) \
    X(vkCreateShaderModule) X(vkDestroyShaderModule) X(vkCreatePipelineLayout) X(vkDestroyPipelineLayout) \
    X(vkCreateComputePipelines) X(vkDestroyPipeline) X(vkCreateCommandPool) X(vkDestroyCommandPool) \
    X(vkAllocateCommandBuffers) X(vkBeginCommandBuffer) X(vkEndCommandBuffer) X(vkResetCommandBuffer) \
    X(vkCmdBindPipeline) X(vkCmdPushConstants) X(vkCmdDispatch) X(vkCmdPipelineBarrier) X(vkCmdCopyBuffer) \
    X(vkQueueSubmit) X(vkCreateFence) X(vkDestroyFence) X(vkWaitForFences) X(vkResetFences) X(vkDeviceWaitIdle)

#define GPU_CH LFM_CHUNK   /* tokens per pass, samma som på processorn */
#define GPU_MAXBLOCK 64
enum { P_MATMUL, P_RMS, P_ROPE, P_ATT, P_ELEM, P_ANTAL };

typedef struct { VkBuffer buf; VkDeviceMemory mem; VkDeviceAddress addr; VkDeviceSize size, used; void *map; int coherent; } GBlock;
typedef struct { VkBuffer buf; VkDeviceSize off; VkDeviceAddress addr; void *map; } GRef;
typedef struct { GRef q, s; uint32_t rows, cols, gs; } GMat;
typedef struct {
    GRef norm1, norm2, post1, post2, qn, kn, gate, convw;
    GMat q, k, v, o, in, out, w1, w3, w2;
} GLayer;

typedef struct Gpu {
    void *lib;
    PFN_vkGetInstanceProcAddr gipa;
#define X(f) PFN_##f f;
    VKFUNCS(X) VKDEVFUNCS(X)
#undef X
    VkInstance inst;
    VkPhysicalDevice pd;
    VkDevice dev;
    VkQueue queue;
    uint32_t qfam;
    VkPhysicalDeviceMemoryProperties memp;
    VkDeviceSize maxAlloc;
    int direkt;                     /* delat minne (telefon, integrerad grafik): vikterna skrivs direkt */
    GBlock block[GPU_MAXBLOCK];
    int nblock;
    GBlock stage, tok, back;        /* uppladdning, tokens, logits tillbaka */
    VkShaderModule sm[P_ANTAL];
    VkPipelineLayout pl[P_ANTAL];
    VkPipeline pipe[P_ANTAL];
    VkCommandPool pool;
    VkCommandBuffer cb;
    VkFence fence;
    int bunden;                     /* pipeline som är bunden just nu i kommandobufferten */
    GLayer *L;
    GMat wte;
    GRef lnf, cosg, sing, cosl, sinl;
    GRef x, h, qkv, att, ff, ff2, sc, kc, vc, cc, logits;
    char namn[256];
} Gpu;

/* ---------------------------------------------------------------- steg till en loggfil
 * Appen pekar ut en fil (lm_gpu_logg) innan grafikkortet provas, och varje steg skrivs dit direkt. Om en
 * drivrutin får appen att krascha finns filen kvar vid nästa start: appen stänger då av grafikkortet och
 * kan visa i vilket steg det hände. */
static char gpu_loggvag[1024];
EXPORT void lm_gpu_logg(const char *vag) { snprintf(gpu_loggvag, sizeof gpu_loggvag, "%s", vag ? vag : ""); }
static void gpu_steg(const char *fmt, ...) {
    if (!gpu_loggvag[0]) return;
    FILE *f = fopen(gpu_loggvag, "a");
    if (!f) return;
    va_list ap;
    va_start(ap, fmt);
    vfprintf(f, fmt, ap);
    va_end(ap);
    fputc('\n', f);
    fclose(f);
}

/* ---------------------------------------------------------------- inläsning av Vulkan */
static void *gpu_bibliotek(void) {
#ifdef _WIN32
    return (void *)LoadLibraryA("vulkan-1.dll");
#else
    void *h = dlopen("libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
    return h ? h : dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
#endif
}
static void *gpu_symbol(void *lib, const char *namn) {
#ifdef _WIN32
    return (void *)GetProcAddress((HMODULE)lib, namn);
#else
    return dlsym(lib, namn);
#endif
}
static void gpu_stang_bibliotek(void *lib) {
#ifdef _WIN32
    FreeLibrary((HMODULE)lib);
#else
    dlclose(lib);
#endif
}

/* ---------------------------------------------------------------- minne */
static int gpu_minnestyp(Gpu *g, uint32_t bitar, VkMemoryPropertyFlags vill, VkMemoryPropertyFlags maste) {
    for (int pass = 0; pass < 2; pass++)
        for (uint32_t i = 0; i < g->memp.memoryTypeCount; i++) {
            const VkMemoryPropertyFlags f = g->memp.memoryTypes[i].propertyFlags;
            if (!(bitar & (1u << i)) || (f & maste) != maste) continue;
            if (pass == 0 && (f & vill) != vill) continue;
            return (int)i;
        }
    return -1;
}

/* Ett block: en buffert med eget minne. synlig = processorn kan skriva/läsa direkt (mappat). */
static int gpu_block(Gpu *g, GBlock *b, VkDeviceSize size, int synlig, int lasa) {
    memset(b, 0, sizeof(*b));
    VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    bi.size = size;
    bi.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT |
               VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
    bi.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    if (g->vkCreateBuffer(g->dev, &bi, NULL, &b->buf) != VK_SUCCESS) return -1;
    VkMemoryRequirements mr;
    g->vkGetBufferMemoryRequirements(g->dev, b->buf, &mr);
    int typ;
    if (synlig)
        typ = lasa ? gpu_minnestyp(g, mr.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_CACHED_BIT, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
                   : gpu_minnestyp(g, mr.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
    else if (g->direkt)
        typ = gpu_minnestyp(g, mr.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT | VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT,
                            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
    else
        typ = gpu_minnestyp(g, mr.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0);
    if (typ < 0) return -2;
    VkMemoryAllocateFlagsInfo fi = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO};
    fi.flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT;
    VkMemoryAllocateInfo ai = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, &fi};
    ai.allocationSize = mr.size;
    ai.memoryTypeIndex = (uint32_t)typ;
    if (g->vkAllocateMemory(g->dev, &ai, NULL, &b->mem) != VK_SUCCESS) return -3;
    if (g->vkBindBufferMemory(g->dev, b->buf, b->mem, 0) != VK_SUCCESS) return -4;
    VkBufferDeviceAddressInfo ad = {VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO};
    ad.buffer = b->buf;
    b->addr = g->vkGetBufferDeviceAddress(g->dev, &ad);
    b->size = size;
    b->coherent = (g->memp.memoryTypes[typ].propertyFlags & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0;
    if (g->memp.memoryTypes[typ].propertyFlags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) {
        if (g->vkMapMemory(g->dev, b->mem, 0, VK_WHOLE_SIZE, 0, &b->map) != VK_SUCCESS) return -5;
    } else if (synlig || g->direkt) {
        return -6;
    }
    return 0;
}

static void gpu_fri_block(Gpu *g, GBlock *b) {
    if (b->map) g->vkUnmapMemory(g->dev, b->mem);
    if (b->buf) g->vkDestroyBuffer(g->dev, b->buf, NULL);
    if (b->mem) g->vkFreeMemory(g->dev, b->mem, NULL);
    memset(b, 0, sizeof(*b));
}

/* Plats för en tensor i grafikkortets minne (block om minst 512 MB, en tensor delas aldrig mellan block). */
static int gpu_plats(Gpu *g, VkDeviceSize size, GRef *r) {
    size = (size + 255) & ~(VkDeviceSize)255;
    GBlock *b = g->nblock ? &g->block[g->nblock - 1] : NULL;
    if (!b || b->used + size > b->size) {
        if (g->nblock == GPU_MAXBLOCK) return -1;
        VkDeviceSize s = (VkDeviceSize)512 << 20;
        if (s < size) s = size;
        if (g->maxAlloc && s > g->maxAlloc) s = g->maxAlloc;
        if (s < size) return -2;
        b = &g->block[g->nblock];
        if (gpu_block(g, b, s, 0, 0) != 0) { gpu_fri_block(g, b); return -3; }
        g->nblock++;
    }
    r->buf = b->buf;
    r->off = b->used;
    r->addr = b->addr + b->used;
    r->map = b->map ? (char *)b->map + b->used : NULL;
    b->used += size;
    return 0;
}

static void gpu_flush(Gpu *g, GBlock *b, VkDeviceSize off, VkDeviceSize n) {
    if (b->coherent) return;
    VkMappedMemoryRange mr = {VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE};
    mr.memory = b->mem;
    mr.offset = 0;
    mr.size = VK_WHOLE_SIZE;
    (void)off; (void)n;
    g->vkFlushMappedMemoryRanges(g->dev, 1, &mr);
}

static int gpu_kor(Gpu *g) {
    VkSubmitInfo si = {VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.commandBufferCount = 1;
    si.pCommandBuffers = &g->cb;
    if (g->vkResetFences(g->dev, 1, &g->fence) != VK_SUCCESS) return -1;
    if (g->vkQueueSubmit(g->queue, 1, &si, g->fence) != VK_SUCCESS) return -2;
    if (g->vkWaitForFences(g->dev, 1, &g->fence, VK_TRUE, UINT64_MAX) != VK_SUCCESS) return -3;
    return 0;
}

static void gpu_borja(Gpu *g) {
    g->vkResetCommandBuffer(g->cb, 0);
    VkCommandBufferBeginInfo bi = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    g->vkBeginCommandBuffer(g->cb, &bi);
    g->bunden = -1;
}

/* Laddar upp n byte till r: direkt i delat minne, annars via uppladdningsbufferten. */
static int gpu_ladda_upp(Gpu *g, GRef *r, const void *src, size_t n) {
    if (r->map) { memcpy(r->map, src, n); return 0; }
    for (size_t off = 0; off < n;) {
        const size_t bit = n - off < g->stage.size ? n - off : (size_t)g->stage.size;
        memcpy(g->stage.map, (const char *)src + off, bit);
        gpu_flush(g, &g->stage, 0, bit);
        gpu_borja(g);
        VkBufferCopy kc = {0, r->off + off, bit};
        g->vkCmdCopyBuffer(g->cb, g->stage.buf, r->buf, 1, &kc);
        g->vkEndCommandBuffer(g->cb);
        if (gpu_kor(g) != 0) return -1;
        off += bit;
    }
    return 0;
}

static int gpu_tensor(Gpu *g, GRef *r, const void *src, size_t n) {
    if (gpu_plats(g, n, r) != 0) return -1;
    return src ? gpu_ladda_upp(g, r, src, n) : 0;
}

static int gpu_mat(Gpu *g, GMat *gm, const Mat *m) {
    if (!m->quant || !m->gs || m->gs % 16 || m->cols % m->gs || m->cols % 16) return -1;
    gm->rows = (uint32_t)m->rows;
    gm->cols = (uint32_t)m->cols;
    gm->gs = (uint32_t)m->gs;
    if (gpu_tensor(g, &gm->q, m->q, (size_t)m->rows * m->cols) != 0) return -2;
    return gpu_tensor(g, &gm->s, m->scale, (size_t)m->rows * (m->cols / m->gs) * sizeof(float));
}

/* ---------------------------------------------------------------- inspelning */
static void gpu_barriar(Gpu *g) {
    VkMemoryBarrier mb = {VK_STRUCTURE_TYPE_MEMORY_BARRIER};
    mb.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_TRANSFER_WRITE_BIT;
    mb.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_TRANSFER_WRITE_BIT;
    const VkPipelineStageFlags st = VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT;
    g->vkCmdPipelineBarrier(g->cb, st, st, 0, 1, &mb, 0, NULL, 0, NULL);
}

static void gpu_kalla(Gpu *g, int p, const void *pc, uint32_t storlek, uint32_t gx, uint32_t gy) {
    if (g->bunden != p) { g->vkCmdBindPipeline(g->cb, VK_PIPELINE_BIND_POINT_COMPUTE, g->pipe[p]); g->bunden = p; }
    g->vkCmdPushConstants(g->cb, g->pl[p], VK_SHADER_STAGE_COMPUTE_BIT, 0, storlek, pc);
    g->vkCmdDispatch(g->cb, gx, gy, 1);
    gpu_barriar(g);
}

static void gpu_kopiera(Gpu *g, VkBuffer fran, VkDeviceSize foff, VkBuffer till, VkDeviceSize toff, VkDeviceSize n) {
    VkBufferCopy kc = {foff, toff, n};
    g->vkCmdCopyBuffer(g->cb, fran, till, 1, &kc);
    gpu_barriar(g);
}

typedef struct { uint64_t w, s, x, o; uint32_t rows, cols, n, gs, ostride, wgx; } PcMat;
typedef struct { uint64_t x, w, o; uint32_t dim, rows; float eps; } PcRms;
typedef struct { uint64_t src, dst, nw, cs, sn; uint32_t heads, hd, sstride, dstride, p0, dpos0, rows; float eps; } PcRope;
typedef struct { uint64_t q, k, v, o, gate, h, sc; uint32_t H, KV, hd, d, kvd, p0, window, T, n, hasGate; float scale; } PcAtt;
typedef struct { uint64_t a, b, c, e; uint32_t op, count, d, p0, L, gs, wgx; } PcElem;

/* out[i][r] = W[r] · x[i] för n tokens (åtta åt gången; varje viktrad läses en gång per åtta tokens). */
static void gpu_matmul(Gpu *g, const GMat *w, uint64_t x, uint64_t o, uint32_t n) {
    const uint32_t wgx = w->rows < 65535 ? w->rows : 65535, gy = (w->rows + wgx - 1) / wgx;
    for (uint32_t i0 = 0; i0 < n; i0 += 8) {
        PcMat pc = {w->q.addr, w->s.addr, x + (uint64_t)i0 * w->cols * 4, o + (uint64_t)i0 * w->rows * 4,
                    w->rows, w->cols, n - i0 < 8 ? n - i0 : 8, w->gs, w->rows, wgx};
        gpu_kalla(g, P_MATMUL, &pc, sizeof pc, wgx, gy);
    }
}

static void gpu_rms(Gpu *g, uint64_t x, uint64_t w, uint64_t o, uint32_t dim, uint32_t rows, float eps) {
    PcRms pc = {x, w, o, dim, rows, eps};
    gpu_kalla(g, P_RMS, &pc, sizeof pc, rows, 1);
}

static void gpu_elem(Gpu *g, uint32_t op, uint32_t count, uint64_t a, uint64_t b, uint64_t c, uint64_t e, uint32_t d, uint32_t p0,
                     uint32_t L, uint32_t gs) {
    const uint32_t grupper = (count + 255) / 256, wgx = grupper < 65535 ? grupper : 65535;
    PcElem pc = {a, b, c, e, op, count, d, p0, L, gs, wgx};
    gpu_kalla(g, P_ELEM, &pc, sizeof pc, wgx, (grupper + wgx - 1) / wgx);
}

/* ---------------------------------------------------------------- ett pass */
static int gpu_eval_lfm(LM *m, const int32_t *toks, int n, float *all) {
    Gpu *g = (Gpu *)m->gpu;
    const uint32_t d = m->d, H = m->heads, KV = m->kv_heads, hd = d / H, kvd = KV * hd, T = m->ctx, F = m->ffdim, V = m->vocab;
    if (n <= 0 || m->pos + n > (int)T) return -1;
    for (int i = 0; i < n; i++) if (toks[i] < 0 || toks[i] >= (int)V) return -2;
    const float skala = 1.0f / sqrtf((float)hd);
    for (int start = 0; start < n; start += GPU_CH) {
        const uint32_t c = n - start < GPU_CH ? n - start : GPU_CH, p0 = m->pos;
        const int sista = start + (int)c >= n;
        memcpy(g->tok.map, toks + start, c * sizeof(int32_t));
        gpu_flush(g, &g->tok, 0, c * sizeof(int32_t));
        gpu_borja(g);
        gpu_elem(g, 2, c * d, g->x.addr, g->tok.addr, g->wte.q.addr, g->wte.s.addr, d, 0, 0, g->wte.gs);
        for (int l = 0; l < m->layers; l++) {
            const LfmLayer *y = &m->F[l];
            const GLayer *gl = &g->L[l];
            gpu_rms(g, g->x.addr, gl->norm1.addr, g->h.addr, d, c, m->eps);
            if (y->attn) {
                const uint64_t q = g->qkv.addr, kb = q + (uint64_t)c * d * 4, vb = kb + (uint64_t)c * kvd * 4;
                const VkDeviceSize slot = (VkDeviceSize)y->slot * T * kvd * 4;
                gpu_matmul(g, &gl->q, g->h.addr, q, c);
                gpu_matmul(g, &gl->k, g->h.addr, kb, c);
                gpu_matmul(g, &gl->v, g->h.addr, vb, c);
                const GRef *cs = y->slide ? &g->cosl : &g->cosg, *sn = y->slide ? &g->sinl : &g->sing;
                PcRope rq = {q, q, gl->qn.addr, cs->addr, sn->addr, H, hd, d, d, p0, 0, c * H, m->eps};
                gpu_kalla(g, P_ROPE, &rq, sizeof rq, c * H, 1);
                PcRope rk = {kb, g->kc.addr + slot, gl->kn.addr, cs->addr, sn->addr, KV, hd, kvd, kvd, p0, p0, c * KV, m->eps};
                gpu_kalla(g, P_ROPE, &rk, sizeof rk, c * KV, 1);
                gpu_kopiera(g, g->qkv.buf, g->qkv.off + (vb - q), g->vc.buf, g->vc.off + slot + (VkDeviceSize)p0 * kvd * 4,
                            (VkDeviceSize)c * kvd * 4);
                PcAtt pa = {q, g->kc.addr + slot, g->vc.addr + slot, g->att.addr, y->gate ? gl->gate.addr : 0, g->h.addr, g->sc.addr,
                            H, KV, hd, d, kvd, p0, y->slide ? (uint32_t)m->window : 0, T, c, y->gate ? 1u : 0u, skala};
                gpu_kalla(g, P_ATT, &pa, sizeof pa, c * H, 1);
                gpu_matmul(g, &gl->o, g->att.addr, g->h.addr, c);
            } else {
                const uint64_t slot = g->cc.addr + (uint64_t)y->slot * T * d * 4;
                gpu_matmul(g, &gl->in, g->h.addr, g->qkv.addr, c);
                gpu_elem(g, 3, c * d, slot, g->qkv.addr, 0, 0, d, p0, 0, 0);
                gpu_elem(g, 4, c * d, g->att.addr, g->qkv.addr, slot, gl->convw.addr, d, p0, (uint32_t)m->conv_L, 0);
                gpu_matmul(g, &gl->out, g->att.addr, g->h.addr, c);
            }
            if (y->post1) gpu_rms(g, g->h.addr, gl->post1.addr, g->h.addr, d, c, m->eps);
            gpu_elem(g, 0, c * d, g->x.addr, g->h.addr, 0, 0, d, 0, 0, 0);
            gpu_rms(g, g->x.addr, gl->norm2.addr, g->h.addr, d, c, m->eps);
            gpu_matmul(g, &gl->w1, g->h.addr, g->ff.addr, c);
            gpu_matmul(g, &gl->w3, g->h.addr, g->ff2.addr, c);
            gpu_elem(g, 1, c * F, g->ff.addr, g->ff2.addr, 0, 0, d, 0, 0, 0);
            gpu_matmul(g, &gl->w2, g->ff.addr, g->h.addr, c);
            if (y->post2) gpu_rms(g, g->h.addr, gl->post2.addr, g->h.addr, d, c, m->eps);
            gpu_elem(g, 0, c * d, g->x.addr, g->h.addr, 0, 0, d, 0, 0, 0);
        }
        uint32_t rader = 0;
        if (all) {
            gpu_rms(g, g->x.addr, g->lnf.addr, g->h.addr, d, c, m->eps);
            gpu_matmul(g, &g->wte, g->h.addr, g->logits.addr, c);
            rader = c;
        } else if (sista) {
            gpu_rms(g, g->x.addr + (uint64_t)(c - 1) * d * 4, g->lnf.addr, g->h.addr, d, 1, m->eps);
            gpu_matmul(g, &g->wte, g->h.addr, g->logits.addr, 1);
            rader = 1;
        }
        if (rader) gpu_kopiera(g, g->logits.buf, g->logits.off, g->back.buf, 0, (VkDeviceSize)rader * V * 4);
        g->vkEndCommandBuffer(g->cb);
        if (gpu_kor(g) != 0) return -3;
        if (rader) {
            if (!g->back.coherent) {
                VkMappedMemoryRange mr = {VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE};
                mr.memory = g->back.mem;
                mr.size = VK_WHOLE_SIZE;
                g->vkInvalidateMappedMemoryRanges(g->dev, 1, &mr);
            }
            memcpy(all ? all + (size_t)start * V : m->logits, g->back.map, (size_t)rader * V * sizeof(float));
        }
        m->pos = (int)(p0 + c);
    }
    if (all) memcpy(m->logits, all + (size_t)(n - 1) * V, (size_t)V * sizeof(float));
    return 0;
}

static double gpu_klocka(void) {
#ifdef _OPENMP
    return omp_get_wtime();
#else
    return (double)clock() / CLOCKS_PER_SEC;
#endif
}

/* ---------------------------------------------------------------- start och stopp */
static void gpu_fri(Gpu *g) {
    if (!g) return;
    if (g->dev) {
        g->vkDeviceWaitIdle(g->dev);
        for (int i = 0; i < g->nblock; i++) gpu_fri_block(g, &g->block[i]);
        gpu_fri_block(g, &g->stage);
        gpu_fri_block(g, &g->tok);
        gpu_fri_block(g, &g->back);
        for (int p = 0; p < P_ANTAL; p++) {
            if (g->pipe[p]) g->vkDestroyPipeline(g->dev, g->pipe[p], NULL);
            if (g->pl[p]) g->vkDestroyPipelineLayout(g->dev, g->pl[p], NULL);
            if (g->sm[p]) g->vkDestroyShaderModule(g->dev, g->sm[p], NULL);
        }
        if (g->fence) g->vkDestroyFence(g->dev, g->fence, NULL);
        if (g->pool) g->vkDestroyCommandPool(g->dev, g->pool, NULL);
        g->vkDestroyDevice(g->dev, NULL);
    }
    if (g->inst) g->vkDestroyInstance(g->inst, NULL);
    if (g->lib) gpu_stang_bibliotek(g->lib);
    free(g->L);
    free(g);
}

#define GPU_FEL(...) do { snprintf(info, infolen, __VA_ARGS__); gpu_fri(g); return NULL; } while (0)

static Gpu *gpu_skapa(LM *m, char *info, int infolen) {
    Gpu *g = calloc(1, sizeof(Gpu));
    if (!g) { snprintf(info, infolen, "inget minne"); return NULL; }
    gpu_steg("läser in Vulkan");
    g->lib = gpu_bibliotek();
    if (!g->lib) GPU_FEL("Vulkan finns inte på den här enheten");
    gpu_steg("skapar instans");
    g->gipa = (PFN_vkGetInstanceProcAddr)gpu_symbol(g->lib, "vkGetInstanceProcAddr");
    if (!g->gipa) GPU_FEL("Vulkan saknar vkGetInstanceProcAddr");
    g->vkCreateInstance = (PFN_vkCreateInstance)g->gipa(NULL, "vkCreateInstance");
    VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO};
    app.pApplicationName = "Lennart";
    app.pEngineName = "lmengine";
    app.apiVersion = VK_API_VERSION_1_2;
    VkInstanceCreateInfo ii = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    ii.pApplicationInfo = &app;
    if (!g->vkCreateInstance || g->vkCreateInstance(&ii, NULL, &g->inst) != VK_SUCCESS) GPU_FEL("Vulkan 1.2 saknas");
#define X(f) g->f = (PFN_##f)g->gipa(g->inst, #f); if (!g->f) GPU_FEL("Vulkan saknar %s", #f);
    VKFUNCS(X)
#undef X
    /* Välj grafikkort: separat före integrerat; processorbaserade (lavapipe) bara om LENNART_VULKAN_CPU är satt. */
    uint32_t antal = 0;
    g->vkEnumeratePhysicalDevices(g->inst, &antal, NULL);
    VkPhysicalDevice pds[16];
    if (antal > 16) antal = 16;
    if (!antal || g->vkEnumeratePhysicalDevices(g->inst, &antal, pds) < 0) GPU_FEL("Hittade inget grafikkort med Vulkan");
    int bast = -1, bastPoang = -1;
    const char *cpuOk = getenv("LENNART_VULKAN_CPU");
    for (uint32_t i = 0; i < antal; i++) {
        VkPhysicalDeviceProperties pr;
        g->vkGetPhysicalDeviceProperties(pds[i], &pr);
        if (VK_API_VERSION_MAJOR(pr.apiVersion) == 1 && VK_API_VERSION_MINOR(pr.apiVersion) < 2) continue;
        VkPhysicalDeviceVulkan12Features f12 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES};
        VkPhysicalDeviceFeatures2 f2 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, &f12};
        g->vkGetPhysicalDeviceFeatures2(pds[i], &f2);
        if (!f12.bufferDeviceAddress) continue;
        int poang = pr.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 4 : pr.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 3
                  : pr.deviceType == VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU ? 2 : (cpuOk && *cpuOk) ? 1 : -1;
        if (poang > bastPoang) { bast = (int)i; bastPoang = poang; }
    }
    if (bast < 0) GPU_FEL("Inget grafikkort med Vulkan 1.2 och buffer device address");
    g->pd = pds[bast];
    gpu_steg("valde grafikkort %d av %u", bast + 1, antal);
    VkPhysicalDeviceProperties pr;
    g->vkGetPhysicalDeviceProperties(g->pd, &pr);
    snprintf(g->namn, sizeof g->namn, "%s", pr.deviceName);
    g->direkt = pr.deviceType != VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU;
    VkPhysicalDeviceMaintenance3Properties m3 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_3_PROPERTIES};
    VkPhysicalDeviceProperties2 p2 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, &m3};
    g->vkGetPhysicalDeviceProperties2(g->pd, &p2);
    g->maxAlloc = m3.maxMemoryAllocationSize;
    if (pr.limits.maxComputeWorkGroupSize[0] < 256 || pr.limits.maxPushConstantsSize < 128) GPU_FEL("Grafikkortet har för små gränser");
    g->vkGetPhysicalDeviceMemoryProperties(g->pd, &g->memp);
    uint32_t nq = 0;
    g->vkGetPhysicalDeviceQueueFamilyProperties(g->pd, &nq, NULL);
    VkQueueFamilyProperties qf[32];
    if (nq > 32) nq = 32;
    g->vkGetPhysicalDeviceQueueFamilyProperties(g->pd, &nq, qf);
    int fam = -1;
    for (uint32_t i = 0; i < nq; i++) if (qf[i].queueFlags & VK_QUEUE_COMPUTE_BIT) { fam = (int)i; break; }
    if (fam < 0) GPU_FEL("Grafikkortet saknar beräkningskö");
    g->qfam = (uint32_t)fam;
    const float prio = 1.0f;
    VkDeviceQueueCreateInfo qi = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    qi.queueFamilyIndex = g->qfam;
    qi.queueCount = 1;
    qi.pQueuePriorities = &prio;
    VkPhysicalDeviceVulkan12Features slaPa = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES};
    slaPa.bufferDeviceAddress = VK_TRUE;
    VkDeviceCreateInfo di = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, &slaPa};
    di.queueCreateInfoCount = 1;
    di.pQueueCreateInfos = &qi;
    gpu_steg("öppnar %s (Vulkan %u.%u, drivrutin %u)", g->namn, VK_API_VERSION_MAJOR(pr.apiVersion), VK_API_VERSION_MINOR(pr.apiVersion), pr.driverVersion);
    if (g->vkCreateDevice(g->pd, &di, NULL, &g->dev) != VK_SUCCESS) GPU_FEL("Kunde inte öppna %s", g->namn);
#define X(f) g->f = (PFN_##f)g->vkGetDeviceProcAddr(g->dev, #f); if (!g->f) GPU_FEL("Vulkan saknar %s", #f);
    VKDEVFUNCS(X)
#undef X
    g->vkGetDeviceQueue(g->dev, g->qfam, 0, &g->queue);
    VkCommandPoolCreateInfo ci = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    ci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    ci.queueFamilyIndex = g->qfam;
    if (g->vkCreateCommandPool(g->dev, &ci, NULL, &g->pool) != VK_SUCCESS) GPU_FEL("Kunde inte skapa kommandopool");
    VkCommandBufferAllocateInfo ca = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ca.commandPool = g->pool;
    ca.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    ca.commandBufferCount = 1;
    if (g->vkAllocateCommandBuffers(g->dev, &ca, &g->cb) != VK_SUCCESS) GPU_FEL("Kunde inte skapa kommandobuffert");
    VkFenceCreateInfo fi = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    if (g->vkCreateFence(g->dev, &fi, NULL, &g->fence) != VK_SUCCESS) GPU_FEL("Kunde inte skapa staket");

    /* Programmen */
    const uint32_t *kod[P_ANTAL] = {spv_matmul_i8, spv_rmsnorm, spv_rope, spv_attention, spv_elementvis};
    const size_t kodlen[P_ANTAL] = {sizeof spv_matmul_i8, sizeof spv_rmsnorm, sizeof spv_rope, sizeof spv_attention, sizeof spv_elementvis};
    const uint32_t pcs[P_ANTAL] = {sizeof(PcMat), sizeof(PcRms), sizeof(PcRope), sizeof(PcAtt), sizeof(PcElem)};
    for (int p = 0; p < P_ANTAL; p++) {
        gpu_steg("bygger GPU-program %d av %d", p + 1, P_ANTAL);
        VkShaderModuleCreateInfo si = {VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
        si.codeSize = kodlen[p];
        si.pCode = kod[p];
        if (g->vkCreateShaderModule(g->dev, &si, NULL, &g->sm[p]) != VK_SUCCESS) GPU_FEL("Kunde inte läsa GPU-program %d", p);
        VkPushConstantRange pr2 = {VK_SHADER_STAGE_COMPUTE_BIT, 0, pcs[p]};
        VkPipelineLayoutCreateInfo li = {VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
        li.pushConstantRangeCount = 1;
        li.pPushConstantRanges = &pr2;
        if (g->vkCreatePipelineLayout(g->dev, &li, NULL, &g->pl[p]) != VK_SUCCESS) GPU_FEL("Kunde inte skapa layout %d", p);
        VkComputePipelineCreateInfo cp = {VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
        cp.stage.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        cp.stage.stage = VK_SHADER_STAGE_COMPUTE_BIT;
        cp.stage.module = g->sm[p];
        cp.stage.pName = "main";
        cp.layout = g->pl[p];
        if (g->vkCreateComputePipelines(g->dev, VK_NULL_HANDLE, 1, &cp, NULL, &g->pipe[p]) != VK_SUCCESS) GPU_FEL("Kunde inte bygga GPU-program %d", p);
    }

    /* Små buffertar som processorn ser: uppladdning, tokens och logits tillbaka. */
    const uint32_t d = m->d, H = m->heads, KV = m->kv_heads, hd = d / H, kvd = KV * hd, T = m->ctx, F = m->ffdim, V = m->vocab;
    if (!g->direkt && gpu_block(g, &g->stage, (VkDeviceSize)64 << 20, 1, 0) != 0) GPU_FEL("Kunde inte skapa uppladdningsbuffert");
    if (gpu_block(g, &g->tok, 4096, 1, 0) != 0) GPU_FEL("Kunde inte skapa tokenbuffert");
    if (gpu_block(g, &g->back, (VkDeviceSize)GPU_CH * V * 4, 1, 1) != 0) GPU_FEL("Kunde inte skapa buffert för logits");

    gpu_steg("laddar upp vikterna (%s)", g->direkt ? "delat minne" : "eget minne");
    /* Vikterna */
    g->L = calloc(m->layers, sizeof(GLayer));
    if (!g->L) GPU_FEL("inget minne");
    if (gpu_mat(g, &g->wte, &m->wte) != 0) GPU_FEL("Inbäddningen får inte plats på grafikkortet");
    if (gpu_tensor(g, &g->lnf, m->lnf_w, d * 4) != 0) GPU_FEL("Grafikkortets minne räckte inte");
    const size_t rt = (size_t)T * (hd / 2) * 4;
    if (gpu_tensor(g, &g->cosg, m->rope_cos, rt) || gpu_tensor(g, &g->sing, m->rope_sin, rt) ||
        gpu_tensor(g, &g->cosl, m->rope_cos2 ? m->rope_cos2 : m->rope_cos, rt) ||
        gpu_tensor(g, &g->sinl, m->rope_sin2 ? m->rope_sin2 : m->rope_sin, rt)) GPU_FEL("Grafikkortets minne räckte inte");
    int nattn = 0, nconv = 0;
    for (int l = 0; l < m->layers; l++) {
        const LfmLayer *y = &m->F[l];
        GLayer *gl = &g->L[l];
        int fel = gpu_tensor(g, &gl->norm1, y->norm1, d * 4) || gpu_tensor(g, &gl->norm2, y->norm2, d * 4);
        if (y->post1) fel = fel || gpu_tensor(g, &gl->post1, y->post1, d * 4);
        if (y->post2) fel = fel || gpu_tensor(g, &gl->post2, y->post2, d * 4);
        if (y->attn) {
            nattn = y->slot + 1 > nattn ? y->slot + 1 : nattn;
            fel = fel || gpu_mat(g, &gl->q, &y->q) || gpu_mat(g, &gl->k, &y->k) || gpu_mat(g, &gl->v, &y->v) || gpu_mat(g, &gl->o, &y->o) ||
                  gpu_tensor(g, &gl->qn, y->qn, hd * 4) || gpu_tensor(g, &gl->kn, y->kn, hd * 4);
            if (y->gate) fel = fel || gpu_tensor(g, &gl->gate, y->gate, (size_t)H * d * 4);
        } else {
            nconv = y->slot + 1 > nconv ? y->slot + 1 : nconv;
            fel = fel || gpu_mat(g, &gl->in, &y->in) || gpu_mat(g, &gl->out, &y->out) ||
                  gpu_tensor(g, &gl->convw, y->convw, (size_t)d * m->conv_L * 4);
        }
        fel = fel || gpu_mat(g, &gl->w1, &y->w1) || gpu_mat(g, &gl->w3, &y->w3) || gpu_mat(g, &gl->w2, &y->w2);
        if (fel) GPU_FEL("Lager %d fick inte plats på grafikkortet (eller har ett format som grafikkortet inte kan)", l);
    }
    gpu_steg("arbetsminne och cachar");
    /* Arbetsminne och cachar */
    const size_t qkvn = (size_t)(3 * d > d + 2 * kvd ? 3 * d : d + 2 * kvd);
    if (gpu_tensor(g, &g->x, NULL, (size_t)GPU_CH * d * 4) || gpu_tensor(g, &g->h, NULL, (size_t)GPU_CH * d * 4) ||
        gpu_tensor(g, &g->att, NULL, (size_t)GPU_CH * d * 4) || gpu_tensor(g, &g->qkv, NULL, (size_t)GPU_CH * qkvn * 4) ||
        gpu_tensor(g, &g->ff, NULL, (size_t)GPU_CH * F * 4) || gpu_tensor(g, &g->ff2, NULL, (size_t)GPU_CH * F * 4) ||
        gpu_tensor(g, &g->sc, NULL, (size_t)GPU_CH * H * T * 4) || gpu_tensor(g, &g->logits, NULL, (size_t)GPU_CH * V * 4) ||
        gpu_tensor(g, &g->kc, NULL, (size_t)(nattn ? nattn : 1) * T * kvd * 4) ||
        gpu_tensor(g, &g->vc, NULL, (size_t)(nattn ? nattn : 1) * T * kvd * 4) ||
        gpu_tensor(g, &g->cc, NULL, (size_t)(nconv ? nconv : 1) * T * d * 4)) GPU_FEL("Grafikkortets minne räckte inte till cacharna");
    /* Delat minne som inte är koherent: se till att grafikkortet ser det som skrivits. */
    for (int i = 0; i < g->nblock; i++)
        if (g->block[i].map && !g->block[i].coherent) gpu_flush(g, &g->block[i], 0, VK_WHOLE_SIZE);
    return g;
}

EXPORT void lm_gpu_stop(LM *m);

/* Startar grafikkortet för en inläst LFM-modell och kontrollerar att det räknar som processorn.
 * Svarar 1 (info = grafikkortets namn) eller 0 (info = varför inte; modellen körs då på processorn). */
EXPORT int lm_gpu_start(LM *m, char *info, int infolen) {
    if (m->gpu) { snprintf(info, infolen, "%s", ((Gpu *)m->gpu)->namn); return 1; }
    if (m->arch < 1 || !m->wte.quant || !m->wte.gs) { snprintf(info, infolen, "Bara LFM-modeller i int8 med gruppskalor körs på grafikkortet"); return 0; }
    if (m->d / m->heads > 256 || m->heads % m->kv_heads) { snprintf(info, infolen, "Modellens huvuden passar inte grafikkortsprogrammen"); return 0; }
    /* Facit från processorn: fyra tokens. */
    const int32_t prov[4] = {1 % m->vocab, 1000 % m->vocab, 7777 % m->vocab, 42 % m->vocab};
    const int pos0 = m->pos;
    m->pos = 0;
    float *facit = malloc((size_t)m->vocab * sizeof(float));
    const int snabb = lm_snabb;
    lm_snabb = 0; /* flyttalsvägen på processorn räknar som grafikkortet */
    const int rc = facit ? eval_lfm(m, prov, 4, NULL) : -1;
    lm_snabb = snabb;
    if (rc != 0) { free(facit); m->pos = pos0; snprintf(info, infolen, "Kontrollen på processorn misslyckades"); return 0; }
    memcpy(facit, m->logits, (size_t)m->vocab * sizeof(float));
    Gpu *g = gpu_skapa(m, info, infolen);
    if (!g) { free(facit); m->pos = 0; return 0; }
    m->gpu = g;
    m->pos = 0;
    gpu_steg("första passet på grafikkortet");
    if (gpu_eval_lfm(m, prov, 4, NULL) != 0) {
        free(facit); lm_gpu_stop(m); m->pos = 0;
        snprintf(info, infolen, "Grafikkortet kunde inte räkna");
        return 0;
    }
    /* Jämför: samma toppval och nästan samma fördelning (korrelation mellan logits). */
    double sa = 0, sb = 0, saa = 0, sbb = 0, sab = 0;
    int ta = 0, tb = 0;
    for (int i = 0; i < m->vocab; i++) {
        const double a = facit[i], b = m->logits[i];
        sa += a; sb += b; saa += a * a; sbb += b * b; sab += a * b;
        if (facit[i] > facit[ta]) ta = i;
        if (m->logits[i] > m->logits[tb]) tb = i;
    }
    const double nv = m->vocab, kov = sab / nv - sa / nv * sb / nv;
    const double korr = kov / sqrt((saa / nv - sa / nv * sa / nv) * (sbb / nv - sb / nv * sb / nv) + 1e-30);
    free(facit);
    if (getenv("LENNART_VULKAN_VISA")) fprintf(stderr, "gpu-kontroll: korrelation %.6f, toppval %d/%d\n", korr, ta, tb);
    if (!(korr > 0.999) || ta != tb) {
        lm_gpu_stop(m);
        m->pos = 0;
        snprintf(info, infolen, "Grafikkortet räknade fel (korrelation %.4f), modellen körs på processorn", korr);
        return 0;
    }
    gpu_steg("kontroll: korrelation %.5f, toppval %d/%d", korr, ta, tb);
    /* Fartprov: ett token i taget, som när svaret skrivs. Grafikkortet efter en uppvärmning; processorn
     * fortsätter från samma fyra tokens (cachen är fylld av facit-körningen). Det snabbaste vinner. */
    const int32_t nasta[4] = {500 % m->vocab, 600 % m->vocab, 700 % m->vocab, 800 % m->vocab};
    gpu_eval_lfm(m, nasta, 1, NULL);
    double t0 = gpu_klocka();
    for (int i = 1; i < 4; i++) gpu_eval_lfm(m, nasta + i, 1, NULL);
    const double gtok = 3.0 / (gpu_klocka() - t0 + 1e-9);
    m->gpu = NULL;
    m->pos = 4;
    eval_lfm(m, nasta, 1, NULL); /* uppvärmning (trådarna) */
    t0 = gpu_klocka();
    for (int i = 1; i < 3; i++) eval_lfm(m, nasta + i, 1, NULL);
    const double ctok = 2.0 / (gpu_klocka() - t0 + 1e-9);
    m->gpu = g;
    m->pos = 0;
    const char *tvinga = getenv("LENNART_VULKAN_TVINGA");
    if (gtok < ctok * 1.05 && !(tvinga && *tvinga)) {
        snprintf(info, infolen, "Processorn är snabbare här (%.1f mot %.1f tokens/s på %s)", ctok, gtok, g->namn);
        lm_gpu_stop(m);
        return 0;
    }
    gpu_steg("klar: %.1f tokens/s (processorn %.1f)", gtok, ctok);
    snprintf(info, infolen, "%s · %.0f tokens/s (processorn %.0f)", g->namn, gtok, ctok);
    return 1;
}

EXPORT void lm_gpu_stop(LM *m) {
    if (!m->gpu) return;
    gpu_fri((Gpu *)m->gpu);
    m->gpu = NULL;
}
