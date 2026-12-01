/*
 * Lakeport CLI native C11 FFI (host compiler/bundler/dev-server).
 *
 * Self-contained C11 + POSIX + zlib (<zlib.h>):
 *   1. FIPS 180-4 SHA-256 (zero OpenSSL dependency): lp_sha256_bytes, lp_sha256_file
 *   2. Exact IEEE-754 little-endian f32 operations: lp_f32_round, lp_f32_to_bits, lp_bits_to_f32
 *   3. Filesystem & clock helpers: lp_file_mtime_ns, lp_is_symlink, lp_readlink, lp_disk_free_bytes, lp_utc_iso8601
 *   4. ZIP / APK reader, verifier & builder via zlib (-lz): lp_zip_read_entries, lp_zip_extract_entry, lp_zip_build_apk
 *   5. POSIX TCP IPv4 HTTP/1.1 static + SPA server with SSE HMR (/ __lakeport_hmr) & 250ms Lean poll loop
 */
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE
#else
#define _POSIX_C_SOURCE 200809L
#define _DEFAULT_SOURCE
#endif

#include <lean/lean.h>
#include <zlib.h>

#ifdef _WIN32
/* <lean/lean.h> includes <stdnoreturn.h> which defines `noreturn` as `_Noreturn`,
 * breaking Windows SDK `__declspec(noreturn)` in <winnt.h> and <stdlib.h>. */
#ifdef noreturn
#undef noreturn
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0600
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#define strncasecmp _strnicmp
#define strcasecmp _stricmp
#define strtok_r strtok_s
#define strdup _strdup
#else
#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#if defined(__linux__)
#include <sys/prctl.h>
#include <sys/sysmacros.h>
#elif defined(__APPLE__)
#include <libproc.h>
#endif
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
#include <cpuid.h>
#include <immintrin.h>
#endif
#endif

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif

static lean_obj_res mk_io_err(const char *msg) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

static lean_obj_res mk_io_err_fmt(const char *prefix, const char *detail) {
    char buf[1024];
    snprintf(buf, sizeof(buf), "%s: %s", prefix, detail);
    return mk_io_err(buf);
}

/* POSIX paths and HTTP control fields cannot represent embedded NUL. Lean
 * strings can; reject them rather than operating on a shortened C prefix.
 * Bodies and byte spans deliberately retain their length-aware paths. */
static bool text_has_nul(b_lean_obj_arg text) {
    size_t n = lean_string_size(text);
    return n > 0 && memchr(lean_string_cstr(text), 0, n - 1) != NULL;
}

/* =========================================================================
 * 1. Self-contained FIPS 180-4 SHA-256
 * ========================================================================= */

typedef struct {
    uint32_t state[8];
    uint64_t bitlen;
    uint8_t data[64];
    size_t datalen;
} lp_sha256_ctx;

static const uint32_t LP_SHA256_K[64] = {
    0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u, 0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
    0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u, 0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
    0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu, 0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
    0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u, 0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
    0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u, 0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
    0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u, 0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
    0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u, 0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
    0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u, 0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
};

static inline uint32_t rotr32(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32u - n));
}

static void lp_sha256_transform(lp_sha256_ctx *ctx, const uint8_t data[64]) {
    uint32_t m[64];
    for (int i = 0; i < 16; i++) {
        m[i] = ((uint32_t)data[i * 4] << 24) | ((uint32_t)data[i * 4 + 1] << 16) |
               ((uint32_t)data[i * 4 + 2] << 8) | ((uint32_t)data[i * 4 + 3]);
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(m[i - 15], 7) ^ rotr32(m[i - 15], 18) ^ (m[i - 15] >> 3);
        uint32_t s1 = rotr32(m[i - 2], 17) ^ rotr32(m[i - 2], 19) ^ (m[i - 2] >> 10);
        m[i] = m[i - 16] + s0 + m[i - 7] + s1;
    }
    uint32_t a = ctx->state[0], b = ctx->state[1], c = ctx->state[2], d = ctx->state[3];
    uint32_t e = ctx->state[4], f = ctx->state[5], g = ctx->state[6], h = ctx->state[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t temp1 = h + S1 + ch + LP_SHA256_K[i] + m[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t temp2 = S0 + maj;
        h = g; g = f; f = e; e = d + temp1;
        d = c; c = b; b = a; a = temp1 + temp2;
    }
    ctx->state[0] += a; ctx->state[1] += b; ctx->state[2] += c; ctx->state[3] += d;
    ctx->state[4] += e; ctx->state[5] += f; ctx->state[6] += g; ctx->state[7] += h;
}

static void lp_sha256_init(lp_sha256_ctx *ctx) {
    ctx->datalen = 0;
    ctx->bitlen = 0;
    ctx->state[0] = 0x6a09e667u; ctx->state[1] = 0xbb67ae85u;
    ctx->state[2] = 0x3c6ef372u; ctx->state[3] = 0xa54ff53au;
    ctx->state[4] = 0x510e527fu; ctx->state[5] = 0x9b05688cu;
    ctx->state[6] = 0x1f83d9abu; ctx->state[7] = 0x5be0cd19u;
}

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__)) && !defined(_WIN32)
static int g_lp_has_shani = -1;

static bool lp_cpu_has_shani(void) {
    int v = __atomic_load_n(&g_lp_has_shani, __ATOMIC_RELAXED);
    if (v >= 0) return v == 1;
    unsigned int eax = 0, ebx = 0, ecx = 0, edx = 0;
    bool ok = false;
    if (__get_cpuid_max(0, NULL) >= 7) {
        __cpuid_count(1, 0, eax, ebx, ecx, edx);
        bool has_ssse3 = (ecx & (1u << 9)) != 0;
        bool has_sse41 = (ecx & (1u << 19)) != 0;
        __cpuid_count(7, 0, eax, ebx, ecx, edx);
        bool has_sha = (ebx & (1u << 29)) != 0;
        ok = has_ssse3 && has_sse41 && has_sha;
    }
    __atomic_store_n(&g_lp_has_shani, ok ? 1 : 0, __ATOMIC_RELAXED);
    return ok;
}

__attribute__((target("sha,sse4.1")))
static void lp_sha256_transform_shani_blocks(lp_sha256_ctx *ctx, const uint8_t *data, size_t blocks) {
    __m128i tmp = _mm_loadu_si128((const __m128i *)&ctx->state[0]);
    __m128i state1 = _mm_loadu_si128((const __m128i *)&ctx->state[4]);
    tmp = _mm_shuffle_epi32(tmp, 0xB1);
    state1 = _mm_shuffle_epi32(state1, 0x1B);
    __m128i state0 = _mm_alignr_epi8(tmp, state1, 8);
    state1 = _mm_blend_epi16(state1, tmp, 0xF0);
    const __m128i shuf_mask = _mm_set_epi64x(0x0c0d0e0f08090a0bLL, 0x0405060700010203LL);

    while (blocks > 0) {
        __m128i abef_save = state0;
        __m128i cdgh_save = state1;

        __m128i msg0 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(data + 0)), shuf_mask);
        __m128i msg = _mm_add_epi32(msg0, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[0]));
        state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
        msg = _mm_shuffle_epi32(msg, 0x0E);
        state0 = _mm_sha256rnds2_epu32(state0, state1, msg);

        __m128i msg1 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(data + 16)), shuf_mask);
        msg = _mm_add_epi32(msg1, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[4]));
        state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
        msg = _mm_shuffle_epi32(msg, 0x0E);
        state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
        msg0 = _mm_sha256msg1_epu32(msg0, msg1);

        __m128i msg2 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(data + 32)), shuf_mask);
        msg = _mm_add_epi32(msg2, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[8]));
        state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
        msg = _mm_shuffle_epi32(msg, 0x0E);
        state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
        msg1 = _mm_sha256msg1_epu32(msg1, msg2);

        __m128i msg3 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(data + 48)), shuf_mask);
        msg = _mm_add_epi32(msg3, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[12]));
        state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
        tmp = _mm_alignr_epi8(msg3, msg2, 4);
        msg0 = _mm_add_epi32(msg0, tmp);
        msg0 = _mm_sha256msg2_epu32(msg0, msg3);
        msg = _mm_shuffle_epi32(msg, 0x0E);
        state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
        msg2 = _mm_sha256msg1_epu32(msg2, msg3);

        for (int r = 16; r < 64; r += 16) {
            msg = _mm_add_epi32(msg0, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[r]));
            state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
            tmp = _mm_alignr_epi8(msg0, msg3, 4);
            msg1 = _mm_add_epi32(msg1, tmp);
            msg1 = _mm_sha256msg2_epu32(msg1, msg0);
            msg = _mm_shuffle_epi32(msg, 0x0E);
            state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
            msg3 = _mm_sha256msg1_epu32(msg3, msg0);

            msg = _mm_add_epi32(msg1, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[r + 4]));
            state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
            tmp = _mm_alignr_epi8(msg1, msg0, 4);
            msg2 = _mm_add_epi32(msg2, tmp);
            msg2 = _mm_sha256msg2_epu32(msg2, msg1);
            msg = _mm_shuffle_epi32(msg, 0x0E);
            state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
            msg0 = _mm_sha256msg1_epu32(msg0, msg1);

            msg = _mm_add_epi32(msg2, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[r + 8]));
            state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
            tmp = _mm_alignr_epi8(msg2, msg1, 4);
            msg3 = _mm_add_epi32(msg3, tmp);
            msg3 = _mm_sha256msg2_epu32(msg3, msg2);
            msg = _mm_shuffle_epi32(msg, 0x0E);
            state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
            if (r + 16 < 64) {
                msg1 = _mm_sha256msg1_epu32(msg1, msg2);
            }

            msg = _mm_add_epi32(msg3, _mm_loadu_si128((const __m128i *)&LP_SHA256_K[r + 12]));
            state1 = _mm_sha256rnds2_epu32(state1, state0, msg);
            if (r + 16 < 64) {
                tmp = _mm_alignr_epi8(msg3, msg2, 4);
                msg0 = _mm_add_epi32(msg0, tmp);
                msg0 = _mm_sha256msg2_epu32(msg0, msg3);
            }
            msg = _mm_shuffle_epi32(msg, 0x0E);
            state0 = _mm_sha256rnds2_epu32(state0, state1, msg);
            if (r + 16 < 64) {
                msg2 = _mm_sha256msg1_epu32(msg2, msg3);
            }
        }

        state0 = _mm_add_epi32(state0, abef_save);
        state1 = _mm_add_epi32(state1, cdgh_save);
        data += 64;
        blocks--;
    }

    tmp = _mm_shuffle_epi32(state0, 0x1B);
    state1 = _mm_shuffle_epi32(state1, 0xB1);
    state0 = _mm_blend_epi16(tmp, state1, 0xF0);
    state1 = _mm_alignr_epi8(state1, tmp, 8);
    _mm_storeu_si128((__m128i *)&ctx->state[0], state0);
    _mm_storeu_si128((__m128i *)&ctx->state[4], state1);
}
#endif

static void lp_sha256_update(lp_sha256_ctx *ctx, const uint8_t *data, size_t len) {
    size_t i = 0;
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__)) && !defined(_WIN32)
    bool use_shani = lp_cpu_has_shani();
#endif
    if (ctx->datalen > 0) {
        while (i < len && ctx->datalen < 64) {
            ctx->data[ctx->datalen++] = data[i++];
        }
        if (ctx->datalen == 64) {
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__)) && !defined(_WIN32)
            if (use_shani) lp_sha256_transform_shani_blocks(ctx, ctx->data, 1);
            else lp_sha256_transform(ctx, ctx->data);
#else
            lp_sha256_transform(ctx, ctx->data);
#endif
            ctx->bitlen += 512;
            ctx->datalen = 0;
        }
    }
    if (i + 64 <= len) {
        size_t blocks = (len - i) / 64;
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__)) && !defined(_WIN32)
        if (use_shani) {
            lp_sha256_transform_shani_blocks(ctx, data + i, blocks);
            ctx->bitlen += (uint64_t)blocks * 512u;
            i += blocks * 64;
        } else
#endif
        {
            while (i + 64 <= len) {
                lp_sha256_transform(ctx, data + i);
                ctx->bitlen += 512;
                i += 64;
            }
        }
    }
    while (i < len) {
        ctx->data[ctx->datalen++] = data[i++];
    }
}

static void lp_sha256_final_hex(lp_sha256_ctx *ctx, char hex_out[65]) {
    size_t i = ctx->datalen;
    ctx->bitlen += (uint64_t)ctx->datalen * 8u;
    if (ctx->datalen < 56) {
        ctx->data[i++] = 0x80u;
        while (i < 56) ctx->data[i++] = 0x00u;
    } else {
        ctx->data[i++] = 0x80u;
        while (i < 64) ctx->data[i++] = 0x00u;
        lp_sha256_transform(ctx, ctx->data);
        memset(ctx->data, 0, 56);
    }
    for (int k = 0; k < 8; k++) {
        ctx->data[63 - k] = (uint8_t)((ctx->bitlen >> (k * 8)) & 0xffu);
    }
    lp_sha256_transform(ctx, ctx->data);
    static const char HEX[] = "0123456789abcdef";
    for (int w = 0; w < 8; w++) {
        uint32_t v = ctx->state[w];
        for (int b = 0; b < 4; b++) {
            uint8_t byte = (uint8_t)((v >> (24 - b * 8)) & 0xffu);
            hex_out[w * 8 + b * 2] = HEX[byte >> 4];
            hex_out[w * 8 + b * 2 + 1] = HEX[byte & 0x0fu];
        }
    }
    hex_out[64] = '\0';
}

#ifndef O_CLOEXEC
#define O_CLOEXEC 0
#endif

#define LP_SHA256_CACHE_SETS 2048u
#define LP_SHA256_CACHE_WAYS 4u
#define LP_SHA256_CACHE_PATH_MAX 512u
/* 20 ms safety margin above coarse kernel filesystem timestamp ticks (e.g. Linux HZ=250 4 ms tick) */
#define LP_SHA256_SETTLE_NS 20000000LL
/* 1.1 s safety margin when filesystem timestamps have zero sub-second part (1s-granularity FS) */
#define LP_SHA256_SETTLE_COARSE_SEC_NS 1100000000LL

typedef struct {
    uint64_t dev;
    uint64_t ino;
    uint64_t size;
    uint64_t nlink;
    uint32_t mode;
    uint32_t uid;
    uint32_t gid;
    int64_t mtime_sec;
    int64_t mtime_nsec;
    int64_t ctime_sec;
    int64_t ctime_nsec;
} lp_file_stat_sig;

typedef struct {
    bool valid;
    uint64_t path_hash;
    size_t path_len;
    uint64_t last_use;
    lp_file_stat_sig sig;
    char path[LP_SHA256_CACHE_PATH_MAX];
    char hex[65];
} lp_sha256_cache_slot;

#ifdef _WIN32
static SRWLOCK g_sha256_cache_mu = SRWLOCK_INIT;
static inline void lp_sha256_cache_lock(void) { AcquireSRWLockExclusive(&g_sha256_cache_mu); }
static inline void lp_sha256_cache_unlock(void) { ReleaseSRWLockExclusive(&g_sha256_cache_mu); }
#else
static pthread_mutex_t g_sha256_cache_mu = PTHREAD_MUTEX_INITIALIZER;
static inline void lp_sha256_cache_lock(void) { pthread_mutex_lock(&g_sha256_cache_mu); }
static inline void lp_sha256_cache_unlock(void) { pthread_mutex_unlock(&g_sha256_cache_mu); }
#endif

static lp_sha256_cache_slot g_sha256_cache[LP_SHA256_CACHE_SETS][LP_SHA256_CACHE_WAYS];
static uint64_t g_sha256_cache_clock = 0;
static uint64_t g_sha256_cache_hits = 0;
static uint64_t g_sha256_cache_misses = 0;
static int g_sha256_cache_disabled = -1;
static int g_sha256_disk_loaded = 0;
static int g_sha256_disk_dirty = 0;
static int g_sha256_atexit_registered = 0;

#define LP_SHA256_DISK_MIN_SIZE 65536ULL

#ifndef _WIN32
static bool lp_sha256_disk_cache_path(char out[1024]) {
    const char *xdg = getenv("XDG_CACHE_HOME");
    const char *home = getenv("HOME");
    char base[768];
    if (xdg && xdg[0] != '\0') {
        if (strcmp(xdg, "/dev/shm") == 0 || strncmp(xdg, "/dev/shm/", 9) == 0) return false;
        int n = snprintf(base, sizeof(base), "%s/lakeport/cache", xdg);
        if (n <= 0 || (size_t)n >= sizeof(base)) return false;
    } else if (home && home[0] != '\0') {
        if (strcmp(home, "/dev/shm") == 0 || strncmp(home, "/dev/shm/", 9) == 0) return false;
        int n = snprintf(base, sizeof(base), "%s/.cache/lakeport/cache", home);
        if (n <= 0 || (size_t)n >= sizeof(base)) return false;
    } else {
        return false;
    }
    int m = snprintf(out, 1024, "%s/stat-sha256-v1.tsv", base);
    return m > 0 && m < 1024;
}

static bool lp_sha256_mkdirs_for_file(const char *filepath) {
    char buf[1024];
    size_t len = strlen(filepath);
    if (len == 0 || len >= sizeof(buf)) return false;
    memcpy(buf, filepath, len + 1);
    char *slash = strrchr(buf, '/');
    if (!slash || slash == buf) return true;
    *slash = '\0';
    for (char *p = buf + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            mkdir(buf, 0755);
            *p = '/';
        }
    }
    mkdir(buf, 0755);
    struct stat st;
    return stat(buf, &st) == 0 && S_ISDIR(st.st_mode);
}

static bool lp_is_hex64(const char *s) {
    for (int i = 0; i < 64; i++) {
        char c = s[i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
    }
    return s[64] == '\0';
}

static void lp_sha256_cache_store_locked(const char *path, size_t path_len,
                                         const lp_file_stat_sig *sig, const char hex[65]);

static void lp_sha256_disk_flush(void) {
    lp_sha256_cache_lock();
    if (!g_sha256_disk_dirty) {
        lp_sha256_cache_unlock();
        return;
    }
    g_sha256_disk_dirty = 0;
    char path[1024];
    if (!lp_sha256_disk_cache_path(path)) {
        lp_sha256_cache_unlock();
        return;
    }
    if (!lp_sha256_mkdirs_for_file(path)) {
        lp_sha256_cache_unlock();
        return;
    }
    char tmp_path[1100];
    snprintf(tmp_path, sizeof(tmp_path), "%s.%ld.tmp", path, (long)getpid());
    FILE *fp = fopen(tmp_path, "wb");
    if (!fp) {
        lp_sha256_cache_unlock();
        return;
    }
    for (size_t s = 0; s < LP_SHA256_CACHE_SETS; s++) {
        for (size_t w = 0; w < LP_SHA256_CACHE_WAYS; w++) {
            const lp_sha256_cache_slot *slot = &g_sha256_cache[s][w];
            if (!slot->valid || slot->sig.size < LP_SHA256_DISK_MIN_SIZE) continue;
            if (strpbrk(slot->path, "\t\r\n") != NULL) continue;
            fprintf(fp, "%llu\t%llu\t%llu\t%llu\t%u\t%u\t%u\t%lld\t%lld\t%lld\t%lld\t%s\t%s\n",
                    (unsigned long long)slot->sig.dev,
                    (unsigned long long)slot->sig.ino,
                    (unsigned long long)slot->sig.size,
                    (unsigned long long)slot->sig.nlink,
                    (unsigned)slot->sig.mode,
                    (unsigned)slot->sig.uid,
                    (unsigned)slot->sig.gid,
                    (long long)slot->sig.mtime_sec,
                    (long long)slot->sig.mtime_nsec,
                    (long long)slot->sig.ctime_sec,
                    (long long)slot->sig.ctime_nsec,
                    slot->hex,
                    slot->path);
        }
    }
    int ok = (ferror(fp) == 0);
    if (fclose(fp) != 0) ok = 0;
    if (ok) {
        if (rename(tmp_path, path) != 0) unlink(tmp_path);
    } else {
        unlink(tmp_path);
    }
    lp_sha256_cache_unlock();
}

static void lp_sha256_disk_load_locked(void) {
    if (g_sha256_disk_loaded) return;
    g_sha256_disk_loaded = 1;
    char path[1024];
    if (!lp_sha256_disk_cache_path(path)) return;
    FILE *fp = fopen(path, "rb");
    if (!fp) return;
    char line[1024];
    while (fgets(line, sizeof(line), fp) != NULL) {
        size_t len = strlen(line);
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) {
            line[--len] = '\0';
        }
        unsigned long long dev = 0, ino = 0, sz = 0, nlink = 0;
        unsigned mode = 0, uid = 0, gid = 0;
        long long msec = 0, mnsec = 0, csec = 0, cnsec = 0;
        char hex[65];
        int consumed = 0;
        if (sscanf(line, "%llu\t%llu\t%llu\t%llu\t%u\t%u\t%u\t%lld\t%lld\t%lld\t%lld\t%64s\t%n",
                   &dev, &ino, &sz, &nlink, &mode, &uid, &gid,
                   &msec, &mnsec, &csec, &cnsec, hex, &consumed) != 12) {
            continue;
        }
        if (consumed <= 0 || (size_t)consumed >= len) continue;
        if (!lp_is_hex64(hex) || sz < LP_SHA256_DISK_MIN_SIZE) continue;
        const char *entry_path = line + consumed;
        size_t entry_len = len - (size_t)consumed;
        if (entry_len == 0 || entry_len >= LP_SHA256_CACHE_PATH_MAX) continue;
        lp_file_stat_sig sig;
        sig.dev = (uint64_t)dev;
        sig.ino = (uint64_t)ino;
        sig.size = (uint64_t)sz;
        sig.nlink = (uint64_t)nlink;
        sig.mode = (uint32_t)mode;
        sig.uid = (uint32_t)uid;
        sig.gid = (uint32_t)gid;
        sig.mtime_sec = (int64_t)msec;
        sig.mtime_nsec = (int64_t)mnsec;
        sig.ctime_sec = (int64_t)csec;
        sig.ctime_nsec = (int64_t)cnsec;
        lp_sha256_cache_store_locked(entry_path, entry_len, &sig, hex);
    }
    fclose(fp);
}
#endif

static uint64_t lp_fnv1a64(const char *s, size_t len) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint8_t)s[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static bool lp_stat_sig_eq(const lp_file_stat_sig *a, const lp_file_stat_sig *b) {
    return a->dev == b->dev &&
           a->ino == b->ino &&
           a->size == b->size &&
           a->nlink == b->nlink &&
           a->mode == b->mode &&
           a->uid == b->uid &&
           a->gid == b->gid &&
           a->mtime_sec == b->mtime_sec &&
           a->mtime_nsec == b->mtime_nsec &&
           a->ctime_sec == b->ctime_sec &&
           a->ctime_nsec == b->ctime_nsec;
}

static bool lp_realtime_ns(int64_t *out_ns) {
#ifdef _WIN32
    FILETIME ft;
    GetSystemTimeAsFileTime(&ft);
    uint64_t ticks100 = ((uint64_t)ft.dwHighDateTime << 32) | (uint64_t)ft.dwLowDateTime;
    const uint64_t EPOCH_DIFF_100NS = 116444736000000000ULL;
    if (ticks100 <= EPOCH_DIFF_100NS) return false;
    uint64_t unix100 = ticks100 - EPOCH_DIFF_100NS;
    uint64_t sec = unix100 / 10000000ULL;
    uint64_t nsec = (unix100 % 10000000ULL) * 100ULL;
    if (sec > 4000000000ULL) return false;
    *out_ns = (int64_t)sec * 1000000000LL + (int64_t)nsec;
    return true;
#else
    struct timespec ts;
    if (clock_gettime(CLOCK_REALTIME, &ts) != 0) return false;
    if (ts.tv_sec < 0 || (int64_t)ts.tv_sec > 4000000000LL ||
        ts.tv_nsec < 0 || ts.tv_nsec >= 1000000000L) {
        return false;
    }
    *out_ns = (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
    return true;
#endif
}

static bool lp_stat_sig_is_settled(const lp_file_stat_sig *sig, int64_t ref_realtime_ns) {
    if (sig->mtime_sec < 0 || sig->mtime_sec > 4000000000LL ||
        sig->mtime_nsec < 0 || sig->mtime_nsec >= 1000000000LL ||
        sig->ctime_sec < 0 || sig->ctime_sec > 4000000000LL ||
        sig->ctime_nsec < 0 || sig->ctime_nsec >= 1000000000LL) {
        return false;
    }
    int64_t mtime_ns = sig->mtime_sec * 1000000000LL + sig->mtime_nsec;
    int64_t ctime_ns = sig->ctime_sec * 1000000000LL + sig->ctime_nsec;
    int64_t margin = (sig->mtime_nsec == 0 && sig->ctime_nsec == 0)
        ? LP_SHA256_SETTLE_COARSE_SEC_NS
        : LP_SHA256_SETTLE_NS;
    if (ref_realtime_ns <= mtime_ns || (ref_realtime_ns - mtime_ns) < margin) return false;
    if (ref_realtime_ns <= ctime_ns || (ref_realtime_ns - ctime_ns) < margin) return false;
    return true;
}

#ifdef _WIN32
static bool lp_win32_handle_stat_sig(HANDLE h, lp_file_stat_sig *out) {
    BY_HANDLE_FILE_INFORMATION bhfi;
    FILE_BASIC_INFO fbi;
    if (!GetFileInformationByHandle(h, &bhfi)) return false;
    if (bhfi.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_DEVICE)) return false;
    if (!GetFileInformationByHandleEx(h, FileBasicInfo, &fbi, sizeof(fbi))) return false;
    uint64_t ino = ((uint64_t)bhfi.nFileIndexHigh << 32) | (uint64_t)bhfi.nFileIndexLow;
    if (ino == 0) return false;
    const int64_t EPOCH_DIFF_100NS = 116444736000000000LL;
    if (fbi.LastWriteTime.QuadPart <= EPOCH_DIFF_100NS ||
        fbi.ChangeTime.QuadPart <= EPOCH_DIFF_100NS) {
        return false;
    }
    int64_t mw = fbi.LastWriteTime.QuadPart - EPOCH_DIFF_100NS;
    int64_t cw = fbi.ChangeTime.QuadPart - EPOCH_DIFF_100NS;
    out->dev = (uint64_t)bhfi.dwVolumeSerialNumber;
    out->ino = ino;
    out->size = ((uint64_t)bhfi.nFileSizeHigh << 32) | (uint64_t)bhfi.nFileSizeLow;
    out->nlink = (uint64_t)bhfi.nNumberOfLinks;
    out->mode = (uint32_t)bhfi.dwFileAttributes;
    out->uid = 0;
    out->gid = 0;
    out->mtime_sec = mw / 10000000LL;
    out->mtime_nsec = (mw % 10000000LL) * 100LL;
    out->ctime_sec = cw / 10000000LL;
    out->ctime_nsec = (cw % 10000000LL) * 100LL;
    return true;
}
#else
static void lp_posix_fill_stat_sig(const struct stat *st, lp_file_stat_sig *out) {
    out->dev = (uint64_t)st->st_dev;
    out->ino = (uint64_t)st->st_ino;
    out->size = (uint64_t)st->st_size;
    out->nlink = (uint64_t)st->st_nlink;
    out->mode = (uint32_t)st->st_mode;
    out->uid = (uint32_t)st->st_uid;
    out->gid = (uint32_t)st->st_gid;
#ifdef __APPLE__
    out->mtime_sec = (int64_t)st->st_mtimespec.tv_sec;
    out->mtime_nsec = (int64_t)st->st_mtimespec.tv_nsec;
    out->ctime_sec = (int64_t)st->st_ctimespec.tv_sec;
    out->ctime_nsec = (int64_t)st->st_ctimespec.tv_nsec;
#else
    out->mtime_sec = (int64_t)st->st_mtim.tv_sec;
    out->mtime_nsec = (int64_t)st->st_mtim.tv_nsec;
    out->ctime_sec = (int64_t)st->st_ctim.tv_sec;
    out->ctime_nsec = (int64_t)st->st_ctim.tv_nsec;
#endif
}
#endif

static bool lp_sha256_cache_is_enabled_locked(void) {
    if (g_sha256_cache_disabled < 0) {
        const char *env = getenv("LAKEPORT_DISABLE_SHA256_CACHE");
        g_sha256_cache_disabled = (env && env[0] != '\0' && strcmp(env, "0") != 0) ? 1 : 0;
    }
    return g_sha256_cache_disabled == 0;
}

static void lp_sha256_cache_invalidate_path(const char *path, size_t path_len) {
    if (path_len == 0 || path_len >= LP_SHA256_CACHE_PATH_MAX) return;
    uint64_t h = lp_fnv1a64(path, path_len);
    size_t set_idx = (size_t)(h & (LP_SHA256_CACHE_SETS - 1u));
    lp_sha256_cache_lock();
    for (size_t w = 0; w < LP_SHA256_CACHE_WAYS; w++) {
        lp_sha256_cache_slot *slot = &g_sha256_cache[set_idx][w];
        if (slot->valid && slot->path_hash == h && slot->path_len == path_len &&
            memcmp(slot->path, path, path_len) == 0) {
            slot->valid = false;
        }
    }
    lp_sha256_cache_unlock();
}

static bool lp_sha256_cache_lookup(const char *path, size_t path_len,
                                   const lp_file_stat_sig *sig, char out_hex[65]) {
    if (path_len == 0 || path_len >= LP_SHA256_CACHE_PATH_MAX) return false;
    uint64_t h = lp_fnv1a64(path, path_len);
    size_t set_idx = (size_t)(h & (LP_SHA256_CACHE_SETS - 1u));
    lp_sha256_cache_lock();
    if (!lp_sha256_cache_is_enabled_locked()) {
        lp_sha256_cache_unlock();
        return false;
    }
#ifndef _WIN32
    if (!g_sha256_disk_loaded) {
        lp_sha256_disk_load_locked();
    }
#endif
    for (size_t w = 0; w < LP_SHA256_CACHE_WAYS; w++) {
        lp_sha256_cache_slot *slot = &g_sha256_cache[set_idx][w];
        if (slot->valid && slot->path_hash == h && slot->path_len == path_len &&
            memcmp(slot->path, path, path_len) == 0) {
            if (lp_stat_sig_eq(&slot->sig, sig)) {
                slot->last_use = ++g_sha256_cache_clock;
                g_sha256_cache_hits++;
                memcpy(out_hex, slot->hex, 65);
                lp_sha256_cache_unlock();
                return true;
            }
            /* Stat metadata changed: immediately evict stale entry. */
            slot->valid = false;
            break;
        }
    }
    lp_sha256_cache_unlock();
    return false;
}

static void lp_sha256_cache_store_locked(const char *path, size_t path_len,
                                         const lp_file_stat_sig *sig, const char hex[65]) {
    if (path_len == 0 || path_len >= LP_SHA256_CACHE_PATH_MAX) return;
    uint64_t h = lp_fnv1a64(path, path_len);
    size_t set_idx = (size_t)(h & (LP_SHA256_CACHE_SETS - 1u));
    lp_sha256_cache_slot *victim = NULL;
    for (size_t w = 0; w < LP_SHA256_CACHE_WAYS; w++) {
        lp_sha256_cache_slot *slot = &g_sha256_cache[set_idx][w];
        if (slot->valid && slot->path_hash == h && slot->path_len == path_len &&
            memcmp(slot->path, path, path_len) == 0) {
            victim = slot;
            break;
        }
    }
    if (!victim) {
        for (size_t w = 0; w < LP_SHA256_CACHE_WAYS; w++) {
            lp_sha256_cache_slot *slot = &g_sha256_cache[set_idx][w];
            if (!slot->valid) {
                victim = slot;
                break;
            }
        }
    }
    if (!victim) {
        victim = &g_sha256_cache[set_idx][0];
        for (size_t w = 1; w < LP_SHA256_CACHE_WAYS; w++) {
            if (g_sha256_cache[set_idx][w].last_use < victim->last_use) {
                victim = &g_sha256_cache[set_idx][w];
            }
        }
    }
    victim->valid = true;
    victim->path_hash = h;
    victim->path_len = path_len;
    victim->last_use = ++g_sha256_cache_clock;
    victim->sig = *sig;
    memcpy(victim->path, path, path_len);
    victim->path[path_len] = '\0';
    memcpy(victim->hex, hex, 65);
}

static void lp_sha256_cache_store(const char *path, size_t path_len,
                                  const lp_file_stat_sig *sig, const char hex[65]) {
    if (path_len == 0 || path_len >= LP_SHA256_CACHE_PATH_MAX) return;
    lp_sha256_cache_lock();
    if (!lp_sha256_cache_is_enabled_locked()) {
        lp_sha256_cache_unlock();
        return;
    }
    lp_sha256_cache_store_locked(path, path_len, sig, hex);
#ifndef _WIN32
    if (sig->size >= LP_SHA256_DISK_MIN_SIZE) {
        g_sha256_disk_dirty = 1;
        if (!g_sha256_atexit_registered) {
            g_sha256_atexit_registered = 1;
            atexit(lp_sha256_disk_flush);
        }
    }
#endif
    lp_sha256_cache_unlock();
}

LEAN_EXPORT lean_obj_res lp_sha256_cache_hits(lean_obj_arg world) {
    (void)world;
    lp_sha256_cache_lock();
    uint64_t hits = g_sha256_cache_hits;
    lp_sha256_cache_unlock();
    return lean_io_result_mk_ok(lean_box_uint64(hits));
}

LEAN_EXPORT lean_obj_res lp_sha256_cache_misses(lean_obj_arg world) {
    (void)world;
    lp_sha256_cache_lock();
    uint64_t misses = g_sha256_cache_misses;
    lp_sha256_cache_unlock();
    return lean_io_result_mk_ok(lean_box_uint64(misses));
}

LEAN_EXPORT lean_obj_res lp_sha256_cache_clear(lean_obj_arg world) {
    (void)world;
    lp_sha256_cache_lock();
    memset(g_sha256_cache, 0, sizeof(g_sha256_cache));
    g_sha256_cache_clock = 0;
    g_sha256_cache_hits = 0;
    g_sha256_cache_misses = 0;
    g_sha256_cache_disabled = -1;
    g_sha256_disk_loaded = 1;
    g_sha256_disk_dirty = 0;
    lp_sha256_cache_unlock();
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_file_stat_sig_str(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_file_stat_sig_str: embedded NUL in path/control text");
    }
    const char *path = lean_string_cstr(path_obj);
    lp_file_stat_sig sig;
#ifdef _WIN32
    HANDLE h = CreateFileA(path, GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        return lean_io_result_mk_ok(lean_mk_string(""));
    }
    bool ok = lp_win32_handle_stat_sig(h, &sig);
    CloseHandle(h);
    if (!ok) {
        return lean_io_result_mk_ok(lean_mk_string(""));
    }
#else
    struct stat st;
    if (stat(path, &st) != 0 || !S_ISREG(st.st_mode)) {
        return lean_io_result_mk_ok(lean_mk_string(""));
    }
    lp_posix_fill_stat_sig(&st, &sig);
#endif
    char buf[256];
    snprintf(buf, sizeof(buf), "%llu:%llu:%llu:%llu:%u:%u:%u:%lld:%lld:%lld:%lld",
             (unsigned long long)sig.dev,
             (unsigned long long)sig.ino,
             (unsigned long long)sig.size,
             (unsigned long long)sig.nlink,
             (unsigned)sig.mode,
             (unsigned)sig.uid,
             (unsigned)sig.gid,
             (long long)sig.mtime_sec,
             (long long)sig.mtime_nsec,
             (long long)sig.ctime_sec,
             (long long)sig.ctime_nsec);
    return lean_io_result_mk_ok(lean_mk_string(buf));
}

LEAN_EXPORT lean_obj_res lp_sha256_bytes(b_lean_obj_arg ba) {
    lp_sha256_ctx ctx;
    lp_sha256_init(&ctx);
    lp_sha256_update(&ctx, lean_sarray_cptr((lean_object *)ba), lean_sarray_size(ba));
    char hex[65];
    lp_sha256_final_hex(&ctx, hex);
    return lean_mk_string_unchecked(hex, 64, 64);
}

LEAN_EXPORT lean_obj_res lp_sha256_file(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_sha256_file: embedded NUL in path/control text");
    }
    const char *path = lean_string_cstr(path_obj);
    size_t path_len = lean_string_size(path_obj) > 0 ? (lean_string_size(path_obj) - 1u) : 0u;
    int64_t ref_ns = 0;
    bool have_ref_ns = lp_realtime_ns(&ref_ns);

#ifdef _WIN32
    HANDLE h = CreateFileA(path, GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        lp_sha256_cache_invalidate_path(path, path_len);
        return mk_io_err_fmt("sha256File open failed", path);
    }
    lp_file_stat_sig sig_open;
    bool can_stat = lp_win32_handle_stat_sig(h, &sig_open);
    if (can_stat) {
        char cached_hex[65];
        if (lp_sha256_cache_lookup(path, path_len, &sig_open, cached_hex)) {
            CloseHandle(h);
            return lean_io_result_mk_ok(lean_mk_string_unchecked(cached_hex, 64, 64));
        }
    }
    lp_sha256_cache_lock();
    g_sha256_cache_misses++;
    lp_sha256_cache_unlock();

    lp_sha256_ctx ctx;
    lp_sha256_init(&ctx);
    const DWORD BUF_SZ = 131072u;
    uint8_t *buf = (uint8_t *)malloc(BUF_SZ);
    if (!buf) {
        CloseHandle(h);
        return mk_io_err("sha256File out of memory");
    }
    for (;;) {
        DWORD n = 0;
        if (!ReadFile(h, buf, BUF_SZ, &n, NULL)) {
            free(buf);
            CloseHandle(h);
            lp_sha256_cache_invalidate_path(path, path_len);
            return mk_io_err_fmt("sha256File read failed", path);
        }
        if (n == 0) break;
        lp_sha256_update(&ctx, buf, (size_t)n);
    }
    free(buf);
    char hex[65];
    lp_sha256_final_hex(&ctx, hex);

    lp_file_stat_sig sig_after;
    bool after_ok = can_stat && have_ref_ns && lp_win32_handle_stat_sig(h, &sig_after);
    CloseHandle(h);
    if (after_ok && lp_stat_sig_eq(&sig_open, &sig_after) && lp_stat_sig_is_settled(&sig_open, ref_ns)) {
        HANDLE h_check = CreateFileA(path, GENERIC_READ,
                                     FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                     NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h_check != INVALID_HANDLE_VALUE) {
            lp_file_stat_sig sig_path_after;
            bool path_ok = lp_win32_handle_stat_sig(h_check, &sig_path_after);
            CloseHandle(h_check);
            if (path_ok && lp_stat_sig_eq(&sig_open, &sig_path_after)) {
                lp_sha256_cache_store(path, path_len, &sig_open, hex);
            } else {
                lp_sha256_cache_invalidate_path(path, path_len);
            }
        } else {
            lp_sha256_cache_invalidate_path(path, path_len);
        }
    } else {
        lp_sha256_cache_invalidate_path(path, path_len);
    }
    return lean_io_result_mk_ok(lean_mk_string_unchecked(hex, 64, 64));
#else
    int fd;
    do {
        fd = open(path, O_RDONLY | O_CLOEXEC);
    } while (fd < 0 && errno == EINTR);
    if (fd < 0) {
        lp_sha256_cache_invalidate_path(path, path_len);
        return mk_io_err_fmt("sha256File open failed", path);
    }

    struct stat st_open;
    bool can_stat = (fstat(fd, &st_open) == 0) && S_ISREG(st_open.st_mode);
    lp_file_stat_sig sig_open;
    if (can_stat) {
        lp_posix_fill_stat_sig(&st_open, &sig_open);
        char cached_hex[65];
        if (lp_sha256_cache_lookup(path, path_len, &sig_open, cached_hex)) {
            close(fd);
            return lean_io_result_mk_ok(lean_mk_string_unchecked(cached_hex, 64, 64));
        }
    }

    lp_sha256_cache_lock();
    g_sha256_cache_misses++;
    lp_sha256_cache_unlock();

    lp_sha256_ctx ctx;
    lp_sha256_init(&ctx);
    const size_t BUF_SZ = 131072u;
    uint8_t *buf = (uint8_t *)malloc(BUF_SZ);
    if (!buf) {
        close(fd);
        return mk_io_err("sha256File out of memory");
    }
    for (;;) {
        ssize_t n = read(fd, buf, BUF_SZ);
        if (n > 0) {
            lp_sha256_update(&ctx, buf, (size_t)n);
        } else if (n == 0) {
            break;
        } else {
            if (errno == EINTR) continue;
            free(buf);
            close(fd);
            lp_sha256_cache_invalidate_path(path, path_len);
            return mk_io_err_fmt("sha256File read failed", path);
        }
    }
    free(buf);
    char hex[65];
    lp_sha256_final_hex(&ctx, hex);

    struct stat st_after, st_path_after;
    bool after_ok = can_stat && have_ref_ns &&
                    (fstat(fd, &st_after) == 0) && S_ISREG(st_after.st_mode);
    close(fd);
    if (after_ok && stat(path, &st_path_after) == 0 && S_ISREG(st_path_after.st_mode)) {
        lp_file_stat_sig sig_after, sig_path_after;
        lp_posix_fill_stat_sig(&st_after, &sig_after);
        lp_posix_fill_stat_sig(&st_path_after, &sig_path_after);
        if (lp_stat_sig_eq(&sig_open, &sig_after) &&
            lp_stat_sig_eq(&sig_open, &sig_path_after) &&
            lp_stat_sig_is_settled(&sig_open, ref_ns)) {
            lp_sha256_cache_store(path, path_len, &sig_open, hex);
        } else {
            lp_sha256_cache_invalidate_path(path, path_len);
        }
    } else {
        lp_sha256_cache_invalidate_path(path, path_len);
    }
    return lean_io_result_mk_ok(lean_mk_string_unchecked(hex, 64, 64));
#endif
}

/* =========================================================================
 * 2. IEEE-754 little-endian f32 operations
 * ========================================================================= */

LEAN_EXPORT double lp_f32_round(double x) {
    float fv = (float)x;
    return (double)fv;
}

LEAN_EXPORT uint32_t lp_f32_to_bits(double x) {
    float fv = (float)x;
    uint32_t bits = 0;
    memcpy(&bits, &fv, sizeof(uint32_t));
    return bits;
}

LEAN_EXPORT double lp_bits_to_f32(uint32_t bits) {
    float fv = 0.0f;
    memcpy(&fv, &bits, sizeof(float));
    return (double)fv;
}

/* =========================================================================
 * 3. Filesystem & UTC clock helpers
 * ========================================================================= */

LEAN_EXPORT lean_obj_res lp_file_mtime_ns(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_file_mtime_ns: embedded NUL in path/control text");
    }
#ifdef _WIN32
    struct _stat64 st;
    if (_stat64(lean_string_cstr(path_obj), &st) != 0) {
        return lean_io_result_mk_ok(lean_box_uint64(0));
    }
    uint64_t ns = (uint64_t)st.st_mtime * 1000000000ULL;
    return lean_io_result_mk_ok(lean_box_uint64(ns));
#else
    struct stat st;
    if (stat(lean_string_cstr(path_obj), &st) != 0) {
        return lean_io_result_mk_ok(lean_box_uint64(0));
    }
#ifdef __APPLE__
    uint64_t ns = (uint64_t)st.st_mtimespec.tv_sec * 1000000000ULL + (uint64_t)st.st_mtimespec.tv_nsec;
#else
    uint64_t ns = (uint64_t)st.st_mtim.tv_sec * 1000000000ULL + (uint64_t)st.st_mtim.tv_nsec;
#endif
    return lean_io_result_mk_ok(lean_box_uint64(ns));
#endif
}

LEAN_EXPORT lean_obj_res lp_is_symlink(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_is_symlink: embedded NUL in path/control text");
    }
#ifdef _WIN32
    DWORD attrs = GetFileAttributesA(lean_string_cstr(path_obj));
    if (attrs == INVALID_FILE_ATTRIBUTES) {
        return lean_io_result_mk_ok(lean_box(0));
    }
    return lean_io_result_mk_ok(lean_box((attrs & FILE_ATTRIBUTE_REPARSE_POINT) ? 1 : 0));
#else
    struct stat st;
    if (lstat(lean_string_cstr(path_obj), &st) != 0) {
        return lean_io_result_mk_ok(lean_box(0));
    }
    return lean_io_result_mk_ok(lean_box(S_ISLNK(st.st_mode) ? 1 : 0));
#endif
}

LEAN_EXPORT lean_obj_res lp_readlink(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_readlink: embedded NUL in path/control text");
    }
#ifdef _WIN32
    const char *path = lean_string_cstr(path_obj);
    HANDLE h = CreateFileA(path, 0,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        return mk_io_err_fmt("readlink failed", path);
    }
    char buf[4096];
    DWORD n = GetFinalPathNameByHandleA(h, buf, (DWORD)(sizeof(buf) - 1),
                                        FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
    CloseHandle(h);
    if (n == 0 || n >= sizeof(buf)) {
        return mk_io_err_fmt("readlink GetFinalPathNameByHandleA failed", path);
    }
    buf[n] = '\0';
    const char *out_s = buf;
    if (strncmp(buf, "\\\\?\\UNC\\", 8) == 0) {
        buf[6] = '\\';
        out_s = buf + 6;
    } else if (strncmp(buf, "\\\\?\\", 4) == 0) {
        out_s = buf + 4;
    }
    return lean_io_result_mk_ok(lean_mk_string(out_s));
#else
    size_t cap = 256;
    for (;;) {
        char *buf = malloc(cap + 1);
        if (!buf) return mk_io_err("readlink out of memory");
        ssize_t n = readlink(lean_string_cstr(path_obj), buf, cap);
        if (n < 0) { free(buf); return mk_io_err("readlink failed"); }
        if ((size_t)n < cap) {
            buf[n] = 0;
            lean_object *res = lean_io_result_mk_ok(lean_mk_string(buf));
            free(buf); return res;
        }
        free(buf);
        if (cap > (SIZE_MAX - 1) / 2 || cap > (size_t)SSIZE_MAX / 2)
            return mk_io_err("readlink target too large");
        cap *= 2;
    }
#endif
}

LEAN_EXPORT lean_obj_res lp_disk_free_bytes(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_disk_free_bytes: embedded NUL in path/control text");
    }
#ifdef _WIN32
    ULARGE_INTEGER avail;
    if (!GetDiskFreeSpaceExA(lean_string_cstr(path_obj), &avail, NULL, NULL)) {
        return mk_io_err_fmt("GetDiskFreeSpaceExA failed", lean_string_cstr(path_obj));
    }
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)avail.QuadPart));
#else
    struct statvfs vfs;
    if (statvfs(lean_string_cstr(path_obj), &vfs) != 0) {
        return mk_io_err_fmt("statvfs failed", lean_string_cstr(path_obj));
    }
    uint64_t free_b = (uint64_t)vfs.f_bavail * (uint64_t)vfs.f_frsize;
    return lean_io_result_mk_ok(lean_box_uint64(free_b));
#endif
}

LEAN_EXPORT lean_obj_res lp_utc_iso8601(lean_obj_arg world) {
    (void)world;
#ifdef _WIN32
    SYSTEMTIME st;
    GetSystemTime(&st);
    char buf[64];
    snprintf(buf, sizeof(buf), "%04u-%02u-%02uT%02u:%02u:%02u.%03u000+00:00",
             st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
    return lean_io_result_mk_ok(lean_mk_string(buf));
#else
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    struct tm gmt;
    gmtime_r(&ts.tv_sec, &gmt);
    char buf[64];
    snprintf(buf, sizeof(buf), "%04d-%02d-%02dT%02d:%02d:%02d.%06ld+00:00",
             gmt.tm_year + 1900, gmt.tm_mon + 1, gmt.tm_mday,
             gmt.tm_hour, gmt.tm_min, gmt.tm_sec, ts.tv_nsec / 1000L);
    return lean_io_result_mk_ok(lean_mk_string(buf));
#endif
}

LEAN_EXPORT lean_obj_res lp_now_ms(lean_obj_arg world) {
    (void)world;
#ifdef _WIN32
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)GetTickCount64()));
#else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    uint64_t ms = (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
    return lean_io_result_mk_ok(lean_box_uint64(ms));
#endif
}

/* =========================================================================
 * 4. ZIP / APK inspection, extraction & building via zlib (-lz)
 * ========================================================================= */

static inline uint16_t rd16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static inline uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline void wr16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
}

static inline void wr32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
    p[2] = (uint8_t)((v >> 16) & 0xffu);
    p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static uint8_t *slurp_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0 || (uintmax_t)sz >= SIZE_MAX) { fclose(f); return NULL; }
    if (fseek(f, 0, SEEK_SET) != 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    if (sz > 0 && fread(buf, 1, (size_t)sz, f) != (size_t)sz) {
        free(buf);
        fclose(f);
        return NULL;
    }
    fclose(f);
    buf[sz] = 0;
    *out_len = (size_t)sz;
    return buf;
}

static bool find_eocd(const uint8_t *buf, size_t len, uint16_t *out_count, uint32_t *out_cd_off, uint32_t *out_cd_sz) {
    if (len < 22) return false;
    size_t min_pos = len > 65557 ? (len - 65557) : 0;
    for (size_t pos = len - 22; ; pos--) {
        if (rd32(buf + pos) == 0x06054b50u) {
            uint16_t comm_len = rd16(buf + pos + 20);
            if (pos + 22 + comm_len == len) {
                *out_count = rd16(buf + pos + 10);
                *out_cd_sz = rd32(buf + pos + 12);
                *out_cd_off = rd32(buf + pos + 16);
                if (rd16(buf + pos + 4) || rd16(buf + pos + 6) ||
                    rd16(buf + pos + 8) != *out_count || *out_count == UINT16_MAX ||
                    *out_cd_sz == UINT32_MAX || *out_cd_off == UINT32_MAX) return false;
                size_t p = *out_cd_off, end = p + (size_t)*out_cd_sz;
                if (end < p || end > pos) return false;
                for (size_t i = 0; i < *out_count; i++) {
                    if (p > end || end - p < 46 || rd32(buf + p) != 0x02014b50u) return false;
                    size_t nl = rd16(buf + p + 28), el = rd16(buf + p + 30), cl = rd16(buf + p + 32);
                    size_t off = rd32(buf + p + 42), cs = rd32(buf + p + 20);
                    if (46 + nl + el + cl > end - p || rd16(buf + p + 34) ||
                        cs == UINT32_MAX || rd32(buf + p + 24) == UINT32_MAX ||
                        off > *out_cd_off || *out_cd_off - off < 30 ||
                        rd32(buf + off) != 0x04034b50u) return false;
                    size_t ln = rd16(buf + off + 26), le = rd16(buf + off + 28);
                    size_t head = 30 + ln + le;
                    if (head > *out_cd_off - off || cs > *out_cd_off - off - head ||
                        ln != nl || memcmp(buf + off + 30, buf + p + 46, nl) ||
                        rd16(buf + off + 8) != rd16(buf + p + 10) ||
                        rd16(buf + off + 6) != rd16(buf + p + 8) ||
                        (rd16(buf + p + 8) & 1) || memchr(buf + p + 46, 0, nl)) return false;
                    p += 46 + nl + el + cl;
                }
                return p == end;
            }
        }
        if (pos == min_pos) break;
    }
    return false;
}

typedef struct {
    char *data;
    size_t len;
    size_t cap;
    bool failed;
} str_buf;

static void sb_append(str_buf *sb, const char *s, size_t n) {
    if (sb->failed) return;
    if (n > SIZE_MAX - sb->len - 1) { sb->failed = true; return; }
    size_t need = sb->len + n + 1;
    if (need > sb->cap) {
        size_t nc = sb->cap ? sb->cap : 4096;
        while (nc < need) { if (nc > SIZE_MAX / 2) { nc = need; break; } nc *= 2; }
        char *p = realloc(sb->data, nc);
        if (!p) { sb->failed = true; return; }
        sb->data = p; sb->cap = nc;
    }
    if (n) memcpy(sb->data + sb->len, s, n);
    sb->len += n;
    sb->data[sb->len] = 0;
}

static void sb_append_json_str(str_buf *sb, const char *s, size_t n) {
    sb_append(sb, "\"", 1);
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c == '"') sb_append(sb, "\\\"", 2);
        else if (c == '\\') sb_append(sb, "\\\\", 2);
        else if (c < 0x20) {
            char esc[8];
            snprintf(esc, sizeof(esc), "\\u%04x", c);
            sb_append(sb, esc, 6);
        } else {
            sb_append(sb, (const char *)&c, 1);
        }
    }
    sb_append(sb, "\"", 1);
}

LEAN_EXPORT lean_obj_res lp_zip_read_entries(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) {
        return mk_io_err("lp_zip_read_entries: embedded NUL in path/control text");
    }
    const char *path = lean_string_cstr(path_obj);
    size_t len = 0;
    uint8_t *buf = slurp_file(path, &len);
    if (!buf) return mk_io_err_fmt("zipReadEntries cannot read", path);
    uint16_t count = 0;
    uint32_t cd_off = 0, cd_sz = 0;
    if (!find_eocd(buf, len, &count, &cd_off, &cd_sz)) {
        free(buf);
        return mk_io_err_fmt("zipReadEntries bad EOCD", path);
    }
    str_buf sb = {0};
    sb_append(&sb, "[", 1);
    size_t p = cd_off;
    for (uint16_t i = 0; i < count; i++) {
        if (p + 46 > (size_t)cd_off + cd_sz || rd32(buf + p) != 0x02014b50u) {
            free(sb.data);
            free(buf);
            return mk_io_err("zipReadEntries corrupt central directory");
        }
        uint16_t method = rd16(buf + p + 10);
        uint32_t crc = rd32(buf + p + 16);
        uint32_t comp_sz = rd32(buf + p + 20);
        uint32_t uncomp_sz = rd32(buf + p + 24);
        uint16_t name_len = rd16(buf + p + 28);
        uint16_t extra_len = rd16(buf + p + 30);
        uint16_t comm_len = rd16(buf + p + 32);
        uint32_t lh_off = rd32(buf + p + 42);
        if (p + 46 + name_len + extra_len + comm_len > (size_t)cd_off + cd_sz ||
            (size_t)lh_off + 30 > len || rd32(buf + lh_off) != 0x04034b50u) {
            free(sb.data);
            free(buf);
            return mk_io_err("zipReadEntries corrupt local file header");
        }
        uint16_t lh_name_len = rd16(buf + lh_off + 26);
        uint16_t lh_extra_len = rd16(buf + lh_off + 28);
        size_t data_off = (size_t)lh_off + 30u + (uint32_t)lh_name_len + (uint32_t)lh_extra_len;
        if (i > 0) sb_append(&sb, ",", 1);
        sb_append(&sb, "{\"name\":", 8);
        sb_append_json_str(&sb, (const char *)(buf + p + 46), name_len);
        char meta[256];
        int mn = snprintf(meta, sizeof(meta),
                          ",\"compressType\":%u,\"compSize\":%u,\"uncompSize\":%u,\"crc32\":%u,\"headerOffset\":%u,\"dataOffset\":%zu}",
                          method, comp_sz, uncomp_sz, crc, lh_off, data_off);
        sb_append(&sb, meta, (size_t)mn);
        p += 46u + name_len + extra_len + comm_len;
    }
    sb_append(&sb, "]", 1);
    free(buf);
    if (sb.failed) { free(sb.data); return mk_io_err("ZIP JSON allocation failed"); }
    lean_obj_res s = lean_mk_string(sb.data ? sb.data : "[]");
    free(sb.data);
    return lean_io_result_mk_ok(s);
}

LEAN_EXPORT lean_obj_res lp_zip_extract_entry(b_lean_obj_arg path_obj, b_lean_obj_arg entry_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj) || text_has_nul(entry_obj)) {
        return mk_io_err("lp_zip_extract_entry: embedded NUL in path/control text");
    }
    const char *path = lean_string_cstr(path_obj);
    const char *want = lean_string_cstr(entry_obj);
    size_t want_len = strlen(want);
    size_t len = 0;
    uint8_t *buf = slurp_file(path, &len);
    if (!buf) return mk_io_err_fmt("zipExtractEntry cannot read", path);
    uint16_t count = 0;
    uint32_t cd_off = 0, cd_sz = 0;
    if (!find_eocd(buf, len, &count, &cd_off, &cd_sz)) {
        free(buf);
        return mk_io_err_fmt("zipExtractEntry bad EOCD", path);
    }
    size_t p = cd_off;
    for (uint16_t i = 0; i < count; i++) {
        if (p + 46 > (size_t)cd_off + cd_sz || rd32(buf + p) != 0x02014b50u) break;
        uint16_t method = rd16(buf + p + 10);
        uint32_t crc = rd32(buf + p + 16);
        uint32_t comp_sz = rd32(buf + p + 20);
        uint32_t uncomp_sz = rd32(buf + p + 24);
        uint16_t name_len = rd16(buf + p + 28);
        uint16_t extra_len = rd16(buf + p + 30);
        uint16_t comm_len = rd16(buf + p + 32);
        uint32_t lh_off = rd32(buf + p + 42);
        if (name_len == want_len && memcmp(buf + p + 46, want, want_len) == 0) {
            if ((size_t)lh_off + 30 > len || rd32(buf + lh_off) != 0x04034b50u) {
                free(buf);
                return mk_io_err("zipExtractEntry bad local header");
            }
            size_t data_off = (size_t)lh_off + 30u + rd16(buf + lh_off + 26) + rd16(buf + lh_off + 28);
            if ((size_t)data_off + (size_t)comp_sz > len) {
                free(buf);
                return mk_io_err("zipExtractEntry truncated entry data");
            }
            lean_obj_res out_arr = lean_alloc_sarray(1, uncomp_sz, uncomp_sz);
            uint8_t *dst = lean_sarray_cptr(out_arr);
            if (method == 0) {
                if (comp_sz != uncomp_sz) {
                    lean_dec_ref(out_arr);
                    free(buf);
                    return mk_io_err("zipExtractEntry STORED size mismatch");
                }
                if (uncomp_sz > 0) memcpy(dst, buf + data_off, uncomp_sz);
            } else if (method == 8) {
                {
                    uint8_t empty_sink;
                    z_stream zs;
                    memset(&zs, 0, sizeof(zs));
                    if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) {
                        lean_dec_ref(out_arr);
                        free(buf);
                        return mk_io_err("zipExtractEntry inflateInit2 failed");
                    }
                    zs.next_in = buf + data_off;
                    zs.avail_in = comp_sz;
                    zs.next_out = uncomp_sz ? dst : &empty_sink;
                    zs.avail_out = uncomp_sz ? uncomp_sz : 1;
                    int zr = inflate(&zs, Z_FINISH);
                    inflateEnd(&zs);
                    if (zr != Z_STREAM_END || zs.total_out != uncomp_sz || zs.total_in != comp_sz) {
                        lean_dec_ref(out_arr);
                        free(buf);
                        return mk_io_err("zipExtractEntry inflate failed");
                    }
                }
            } else {
                lean_dec_ref(out_arr);
                free(buf);
                return mk_io_err("zipExtractEntry unsupported compression method");
            }
            uint32_t got_crc = (uint32_t)crc32(0L, dst, uncomp_sz);
            free(buf);
            if (got_crc != crc) {
                lean_dec_ref(out_arr);
                return mk_io_err_fmt("zipExtractEntry CRC32 mismatch", want);
            }
            return lean_io_result_mk_ok(out_arr);
        }
        p += 46u + name_len + extra_len + comm_len;
    }
    free(buf);
    return mk_io_err_fmt("zipExtractEntry entry not found", want);
}

typedef struct {
    char *name;
    uint16_t ver_made;
    uint16_t ver_need;
    uint16_t gp_flags;
    uint16_t method;
    uint16_t mod_time;
    uint16_t mod_date;
    uint32_t crc;
    uint32_t comp_sz;
    uint32_t uncomp_sz;
    uint32_t ext_attr;
    uint32_t lh_off;
} zip_cd_rec;

typedef struct {
    char *mode;
    char *entry_name;
    char *disk_path;
} extra_spec_item;

/* extra_spec: newline-separated "<STORE|DEFLATE>\t<entry_name>\t<disk_path>" */
LEAN_EXPORT lean_obj_res lp_zip_build_apk(b_lean_obj_arg base_path_obj, b_lean_obj_arg out_path_obj,
                                          b_lean_obj_arg extra_spec_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(base_path_obj) || text_has_nul(out_path_obj) || text_has_nul(extra_spec_obj)) {
        return mk_io_err("lp_zip_build_apk: embedded NUL in path/control text");
    }
    const char *base_path = lean_string_cstr(base_path_obj);
    const char *out_path = lean_string_cstr(out_path_obj);
    const char *spec_str = lean_string_cstr(extra_spec_obj);

    /* Parse extra_spec */
    char *spec_copy = strdup(spec_str);
    if (!spec_copy) return mk_io_err("ZIP allocation failed");
    extra_spec_item *extras = NULL;
    size_t n_extras = 0;
    char *saveptr = NULL;
    for (char *line = strtok_r(spec_copy, "\n", &saveptr); line != NULL; line = strtok_r(NULL, "\n", &saveptr)) {
        if (*line == '\0') continue;
        char *t1 = strchr(line, '\t');
        if (!t1) { free(extras); free(spec_copy); return mk_io_err("Malformed ZIP extra spec"); }
        *t1 = '\0';
        char *t2 = strchr(t1 + 1, '\t');
        if (!t2) { free(extras); free(spec_copy); return mk_io_err("Malformed ZIP extra spec"); }
        *t2 = '\0';
        if (n_extras >= UINT16_MAX - 1 || strlen(t1 + 1) > UINT16_MAX || !*(t1 + 1) ||
            (strcmp(line, "STORE") && strcmp(line, "DEFLATE"))) {
            free(extras); free(spec_copy); return mk_io_err("ZIP extra exceeds classic ZIP bounds or invalid mode");
        }
        extra_spec_item *next = realloc(extras, (n_extras + 1) * sizeof(extra_spec_item));
        if (!next) { free(extras); free(spec_copy); return mk_io_err("ZIP allocation failed"); }
        extras = next;
        extras[n_extras].mode = line;
        extras[n_extras].entry_name = t1 + 1;
        extras[n_extras].disk_path = t2 + 1;
        n_extras++;
    }

    size_t base_len = 0;
    uint8_t *base_buf = slurp_file(base_path, &base_len);
    if (!base_buf) {
        free(extras);
        free(spec_copy);
        return mk_io_err_fmt("zipBuildApk cannot read base APK", base_path);
    }
    uint16_t base_count = 0;
    uint32_t cd_off = 0, cd_sz = 0;
    if (!find_eocd(base_buf, base_len, &base_count, &cd_off, &cd_sz)) {
        free(base_buf);
        free(extras);
        free(spec_copy);
        return mk_io_err_fmt("zipBuildApk bad EOCD in base APK", base_path);
    }

    if ((size_t)base_count + n_extras >= UINT16_MAX || !strcmp(base_path, out_path)) {
        free(base_buf); free(extras); free(spec_copy); return mk_io_err("ZIP count bounds or output aliases base");
    }
    FILE *out = fopen(out_path, "wb");
    if (!out) {
        free(base_buf);
        free(extras);
        free(spec_copy);
        return mk_io_err_fmt("zipBuildApk cannot open output", out_path);
    }

    zip_cd_rec *recs = (zip_cd_rec *)calloc((size_t)base_count + n_extras + 1, sizeof(zip_cd_rec));
    size_t n_recs = 0;
    uint64_t cur_off = 0;
    if (!recs) goto zip_fail;

    /* 1. Copy non-overridden entries from base.apk */
    size_t p = cd_off;
    for (uint16_t i = 0; i < base_count; i++) {
        if (p + 46 > (size_t)cd_off + cd_sz || rd32(base_buf + p) != 0x02014b50u) {
            fclose(out); free(base_buf); free(extras); free(spec_copy); free(recs);
            return mk_io_err("zipBuildApk corrupt base CD");
        }
        uint16_t ver_made = rd16(base_buf + p + 4);
        uint16_t ver_need = rd16(base_buf + p + 6);
        uint16_t gp_flags = (uint16_t)(rd16(base_buf + p + 8) & ~0x0008u);
        uint16_t method = rd16(base_buf + p + 10);
        uint16_t mod_time = rd16(base_buf + p + 12);
        uint16_t mod_date = rd16(base_buf + p + 14);
        uint32_t crc = rd32(base_buf + p + 16);
        uint32_t comp_sz = rd32(base_buf + p + 20);
        uint32_t uncomp_sz = rd32(base_buf + p + 24);
        uint16_t name_len = rd16(base_buf + p + 28);
        uint16_t extra_len = rd16(base_buf + p + 30);
        uint16_t comm_len = rd16(base_buf + p + 32);
        uint32_t ext_attr = rd32(base_buf + p + 38);
        uint32_t lh_off = rd32(base_buf + p + 42);
        const char *ename = (const char *)(base_buf + p + 46);
        p += 46u + name_len + extra_len + comm_len;

        /* Normalize any Windows backslash separators emitted by aapt2.exe into ZIP-spec '/' */
        char *ncopy = (char *)malloc((size_t)name_len + 1);
        if (!ncopy) goto zip_fail;
        for (uint16_t j = 0; j < name_len; j++) {
            ncopy[j] = (ename[j] == '\\') ? '/' : ename[j];
        }
        ncopy[name_len] = '\0';

        bool overridden = false;
        for (size_t k = 0; k < n_extras; k++) {
            if (strlen(extras[k].entry_name) == name_len && memcmp(extras[k].entry_name, ncopy, name_len) == 0) {
                overridden = true;
                break;
            }
        }
        if (overridden) {
            free(ncopy);
            continue;
        }

        size_t data_off = (size_t)lh_off + 30u + rd16(base_buf + lh_off + 26) + rd16(base_buf + lh_off + 28);
        uint8_t lh[30];
        wr32(lh + 0, 0x04034b50u);
        wr16(lh + 4, ver_need);
        wr16(lh + 6, gp_flags);
        wr16(lh + 8, method);
        wr16(lh + 10, mod_time);
        wr16(lh + 12, mod_date);
        wr32(lh + 14, crc);
        wr32(lh + 18, comp_sz);
        wr32(lh + 22, uncomp_sz);
        wr16(lh + 26, name_len);
        wr16(lh + 28, 0);

        if (cur_off + 30u + name_len + (uint64_t)comp_sz >= UINT32_MAX) { free(ncopy); goto zip_fail; }
        uint32_t new_lh = (uint32_t)cur_off;
        if (fwrite(lh, 1, 30, out) != 30) { free(ncopy); goto zip_fail; }
        if (fwrite(ncopy, 1, name_len, out) != name_len) { free(ncopy); goto zip_fail; }
        if (comp_sz > 0) if (fwrite(base_buf + data_off, 1, comp_sz, out) != comp_sz) { free(ncopy); goto zip_fail; }
        cur_off += 30u + name_len + (uint64_t)comp_sz;
        recs[n_recs++] = (zip_cd_rec){
            .name = ncopy, .ver_made = ver_made, .ver_need = ver_need, .gp_flags = gp_flags,
            .method = method, .mod_time = mod_time, .mod_date = mod_date, .crc = crc,
            .comp_sz = comp_sz, .uncomp_sz = uncomp_sz, .ext_attr = ext_attr, .lh_off = new_lh
        };
    }

    /* 2. Add extra entries (classes.dex DEFLATE, lib/<abi>/liblakeport_lp2.so STORE, etc.) */
    for (size_t k = 0; k < n_extras; k++) {
        size_t raw_len = 0;
        uint8_t *raw = slurp_file(extras[k].disk_path, &raw_len);
        if (!raw) {
            for (size_t j = 0; j < n_recs; j++) free(recs[j].name);
            free(recs); fclose(out); free(base_buf);
            lean_obj_res err = mk_io_err_fmt("zipBuildApk cannot read input file", extras[k].disk_path);
            free(extras); free(spec_copy);
            return err;
        }
        if (raw_len >= UINT32_MAX) { free(raw); goto zip_fail; }
        uint32_t uncomp_sz = (uint32_t)raw_len;
        uint32_t crc = (uint32_t)crc32(0L, raw, uncomp_sz);
        uint16_t method = 0;
        uint8_t *comp_buf = raw;
        uint32_t comp_sz = uncomp_sz;
        bool free_comp = false;
        if (strcmp(extras[k].mode, "DEFLATE") == 0) {
            method = 8;
            z_stream zs;
            memset(&zs, 0, sizeof(zs));
            if (deflateInit2(&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
                free(raw);
                for (size_t j = 0; j < n_recs; j++) free(recs[j].name);
                free(recs); fclose(out); free(base_buf); free(extras); free(spec_copy);
                return mk_io_err("zipBuildApk deflateInit2 failed");
            }
            uLong bound = deflateBound(&zs, uncomp_sz);
            if (bound > UINT_MAX) { deflateEnd(&zs); free(raw); goto zip_fail; }
            comp_buf = (uint8_t *)malloc(bound);
            if (!comp_buf) { deflateEnd(&zs); free(raw); goto zip_fail; }
            free_comp = true;
            zs.next_in = raw;
            zs.avail_in = uncomp_sz;
            zs.next_out = comp_buf;
            zs.avail_out = (uInt)bound;
            int zr = deflate(&zs, Z_FINISH);
            comp_sz = (uint32_t)zs.total_out;
            deflateEnd(&zs);
            if (zr != Z_STREAM_END) {
                free(comp_buf); free(raw);
                for (size_t j = 0; j < n_recs; j++) free(recs[j].name);
                free(recs); fclose(out); free(base_buf); free(extras); free(spec_copy);
                return mk_io_err("zipBuildApk deflate failed");
            }
        }
        uint16_t name_len = (uint16_t)strlen(extras[k].entry_name);
        uint8_t lh[30];
        wr32(lh + 0, 0x04034b50u);
        wr16(lh + 4, 20);
        wr16(lh + 6, 0);
        wr16(lh + 8, method);
        wr16(lh + 10, 0);
        wr16(lh + 12, 0x0021u);
        wr32(lh + 14, crc);
        wr32(lh + 18, comp_sz);
        wr32(lh + 22, uncomp_sz);
        wr16(lh + 26, name_len);
        wr16(lh + 28, 0);

        if (cur_off + 30u + name_len + (uint64_t)comp_sz >= UINT32_MAX) {
            if (free_comp) free(comp_buf);
            free(raw); goto zip_fail;
        }
        uint32_t new_lh = (uint32_t)cur_off;
        if (fwrite(lh, 1, 30, out) != 30) { if (free_comp) free(comp_buf); free(raw); goto zip_fail; }
        if (fwrite(extras[k].entry_name, 1, name_len, out) != name_len) { if (free_comp) free(comp_buf); free(raw); goto zip_fail; }
        if (comp_sz > 0) if (fwrite(comp_buf, 1, comp_sz, out) != comp_sz) { if (free_comp) free(comp_buf); free(raw); goto zip_fail; }
        cur_off += 30u + name_len + (uint64_t)comp_sz;

        if (free_comp) free(comp_buf);
        free(raw);

        recs[n_recs++] = (zip_cd_rec){
            .name = strdup(extras[k].entry_name), .ver_made = 0x0314u, .ver_need = 20, .gp_flags = 0,
            .method = method, .mod_time = 0, .mod_date = 0x0021u, .crc = crc,
            .comp_sz = comp_sz, .uncomp_sz = uncomp_sz, .ext_attr = (0100644u << 16), .lh_off = new_lh
        };
    }

    /* 3. Write Central Directory + EOCD */
    for (size_t i = 0; i < n_recs; i++) if (!recs[i].name) goto zip_fail;
    uint32_t new_cd_off = (uint32_t)cur_off;
    for (size_t i = 0; i < n_recs; i++) {
        uint16_t name_len = (uint16_t)strlen(recs[i].name);
        uint8_t cd[46];
        memset(cd, 0, sizeof(cd));
        wr32(cd + 0, 0x02014b50u);
        wr16(cd + 4, recs[i].ver_made);
        wr16(cd + 6, recs[i].ver_need);
        wr16(cd + 8, recs[i].gp_flags);
        wr16(cd + 10, recs[i].method);
        wr16(cd + 12, recs[i].mod_time);
        wr16(cd + 14, recs[i].mod_date);
        wr32(cd + 16, recs[i].crc);
        wr32(cd + 20, recs[i].comp_sz);
        wr32(cd + 24, recs[i].uncomp_sz);
        wr16(cd + 28, name_len);
        wr16(cd + 30, 0);
        wr16(cd + 32, 0);
        wr16(cd + 34, 0);
        wr16(cd + 36, 0);
        wr32(cd + 38, recs[i].ext_attr);
        wr32(cd + 42, recs[i].lh_off);
        if (fwrite(cd, 1, 46, out) != 46) goto zip_fail;
        if (fwrite(recs[i].name, 1, name_len, out) != name_len) goto zip_fail;
        cur_off += 46u + name_len;
        if (cur_off >= UINT32_MAX) goto zip_fail;
    }
    uint32_t new_cd_sz = (uint32_t)(cur_off - new_cd_off);
    uint8_t eocd[22];
    memset(eocd, 0, sizeof(eocd));
    wr32(eocd + 0, 0x06054b50u);
    wr16(eocd + 8, (uint16_t)n_recs);
    wr16(eocd + 10, (uint16_t)n_recs);
    wr32(eocd + 12, new_cd_sz);
    wr32(eocd + 16, new_cd_off);
    if (fwrite(eocd, 1, 22, out) != 22) goto zip_fail;

    bool write_failed = ferror(out) != 0;
    for (size_t i = 0; i < n_recs; i++) free(recs[i].name);
    free(recs);
    free(base_buf);
    free(extras);
    free(spec_copy);
    if (fclose(out) != 0 || write_failed) {
        return mk_io_err("zipBuildApk fclose failed");
    }
    return lean_io_result_mk_ok(lean_box(0));
zip_fail:
    if (recs) for (size_t i = 0; i < n_recs; i++) free(recs[i].name);
    free(recs); fclose(out); free(base_buf); free(extras); free(spec_copy);
    return mk_io_err("ZIP allocation or classic ZIP size bounds exceeded");
}

/* =========================================================================
 * 5. POSIX TCP IPv4 HTTP/1.1 Static + SPA + SSE HMR Server
 * ========================================================================= */

#ifndef _WIN32

static volatile sig_atomic_t g_lp_stop_server = 0;

static void lp_sig_handler(int sig) {
    (void)sig;
    g_lp_stop_server = 1;
}

static bool send_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, p + sent, len - sent, MSG_NOSIGNAL);
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        if (n == 0) return false;
        sent += (size_t)n;
    }
    return true;
}

static const char *mime_for_path(const char *path) {
    const char *dot = strrchr(path, '.');
    if (!dot) return "application/octet-stream";
    if (strcmp(dot, ".html") == 0 || strcmp(dot, ".htm") == 0) return "text/html; charset=utf-8";
    if (strcmp(dot, ".mjs") == 0 || strcmp(dot, ".js") == 0) return "text/javascript; charset=utf-8";
    if (strcmp(dot, ".wasm") == 0) return "application/wasm";
    if (strcmp(dot, ".css") == 0) return "text/css; charset=utf-8";
    if (strcmp(dot, ".lpcss") == 0) return "application/octet-stream";
    if (strcmp(dot, ".ttf") == 0) return "font/ttf";
    if (strcmp(dot, ".otf") == 0) return "font/otf";
    if (strcmp(dot, ".woff") == 0) return "font/woff";
    if (strcmp(dot, ".woff2") == 0) return "font/woff2";
    if (strcmp(dot, ".apk") == 0) return "application/vnd.android.package-archive";
    if (strcmp(dot, ".json") == 0 || strcmp(dot, ".map") == 0) return "application/json; charset=utf-8";
    if (strcmp(dot, ".toml") == 0) return "application/toml; charset=utf-8";
    if (strcmp(dot, ".xml") == 0) return "application/xml; charset=utf-8";
    if (strcmp(dot, ".png") == 0) return "image/png";
    if (strcmp(dot, ".jpg") == 0 || strcmp(dot, ".jpeg") == 0) return "image/jpeg";
    if (strcmp(dot, ".webp") == 0) return "image/webp";
    if (strcmp(dot, ".avif") == 0) return "image/avif";
    if (strcmp(dot, ".gif") == 0) return "image/gif";
    if (strcmp(dot, ".svg") == 0) return "image/svg+xml";
    if (strcmp(dot, ".ico") == 0) return "image/x-icon";
    if (strcmp(dot, ".txt") == 0) return "text/plain; charset=utf-8";
    return "application/octet-stream";
}

static int hex_val(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static bool sanitize_url_path(const char *raw, char *out, size_t out_cap) {
    size_t w = 0;
    for (size_t i = 0; raw[i] != '\0' && raw[i] != '?' && raw[i] != '#'; i++) {
        if (w + 2 >= out_cap) return false;
        if (raw[i] == '%' && raw[i + 1] && raw[i + 2]) {
            int hi = hex_val(raw[i + 1]), lo = hex_val(raw[i + 2]);
            if (hi >= 0 && lo >= 0) {
                char decoded = (char)((hi << 4) | lo);
                if (decoded == '\0') return false;
                out[w++] = decoded;
                i += 2;
                continue;
            }
        }
        out[w++] = raw[i];
    }
    out[w] = '\0';
    if (out[0] != '/') return false;
    if (strstr(out, "..") != NULL) return false;
    return true;
}

static void send_simple_resp(int fd, int status, const char *status_txt, const char *ctype, const char *body) {
    size_t blen = body ? strlen(body) : 0;
    char hdr[640];
    int hn = snprintf(hdr, sizeof(hdr),
                      "HTTP/1.1 %d %s\r\n"
                      "Content-Type: %s\r\n"
                      "Content-Length: %zu\r\n"
                      "Cache-Control: no-store\r\n"
                      "Access-Control-Allow-Origin: *\r\n"
                      "Access-Control-Allow-Methods: GET, POST, DELETE, HEAD, OPTIONS\r\n"
                      "Access-Control-Allow-Headers: *\r\n"
                      "Access-Control-Expose-Headers: Mcp-Session-Id\r\n"
                      "Connection: close\r\n\r\n",
                      status, status_txt, ctype, blen);
    send_all(fd, hdr, (size_t)hn);
    if (blen > 0) send_all(fd, body, blen);
}

static const char *http_reason_phrase(int status) {
    switch (status) {
        case 200: return "OK";
        case 201: return "Created";
        case 202: return "Accepted";
        case 204: return "No Content";
        case 400: return "Bad Request";
        case 403: return "Forbidden";
        case 404: return "Not Found";
        case 405: return "Method Not Allowed";
        case 406: return "Not Acceptable";
        case 413: return "Payload Too Large";
        case 415: return "Unsupported Media Type";
        case 500: return "Internal Server Error";
        case 502: return "Bad Gateway";
        case 503: return "Service Unavailable";
        case 504: return "Gateway Timeout";
        default: return "OK";
    }
}

/* This transport accepts Content-Length or close framing; transfer encodings
 * require a decoder and are explicitly refused. Duplicate lengths are ambiguous. */
static bool http_content_length(const char *buf, size_t n, size_t limit, bool *has, size_t *value) {
    *has = false; *value = 0;
    if (memchr(buf, 0, n)) return false;
    const char *p = strstr(buf, "\r\n"), *end = buf + n;
    if (!p || p > end) return false;
    p += 2;
    while (p < end) {
        const char *e = strstr(p, "\r\n");
        if (!e || e > end) e = end;
        const char *colon = memchr(p, ':', (size_t)(e - p));
        if (!colon || colon == p) return false;
        size_t key = (size_t)(colon - p);
        if (key == 17 && !strncasecmp(p, "Transfer-Encoding", key)) return false;
        if (key == 14 && !strncasecmp(p, "Content-Length", key)) {
            if (*has) return false;
            const char *v = colon + 1;
            while (v < e && (*v == ' ' || *v == '\t')) v++;
            if (v == e || !isdigit((unsigned char)*v)) return false;
            size_t x = 0;
            while (v < e && isdigit((unsigned char)*v)) {
                unsigned d = (unsigned)(*v++ - '0');
                if (x > limit / 10 || (x == limit / 10 && d > limit % 10)) return false;
                x = x * 10 + d;
            }
            while (v < e && (*v == ' ' || *v == '\t')) v++;
            if (v != e) return false;
            *has = true; *value = x;
        }
        p = e + 2;
    }
    return true;
}

/* Read full HTTP/1.1 request headers + Content-Length body (up to 4 MiB). */
static char *read_full_http_request(int cfd, size_t *out_total_len, size_t *out_hdr_end) {
    size_t cap = 16384;
    size_t len = 0;
    char *buf = (char *)malloc(cap);
    if (!buf) return NULL;

    size_t hdr_end = 0;
    bool found_hdr = false;
    while (!found_hdr && len < 65536) {
        if (len + 4096 + 1 > cap) {
            cap *= 2;
            char *nb = (char *)realloc(buf, cap);
            if (!nb) { free(buf); return NULL; }
            buf = nb;
        }
        ssize_t rn = recv(cfd, buf + len, cap - len - 1, 0);
        if (rn <= 0) {
            if (rn < 0 && errno == EINTR) continue;
            break;
        }
        len += (size_t)rn;
        buf[len] = '\0';
        char *sep = strstr(buf, "\r\n\r\n");
        if (sep) {
            found_hdr = true;
            hdr_end = (size_t)(sep - buf);
        }
    }
    if (!found_hdr) {
        free(buf);
        return NULL;
    }

    size_t content_len = 0;
    bool has_length;
    if (hdr_end > 65536 || !http_content_length(buf, hdr_end, 4u * 1024u * 1024u, &has_length, &content_len)) {
        free(buf); return NULL;
    }

    size_t body_start = hdr_end + 4;
    size_t want_total = body_start + content_len;
    if (want_total + 1 > cap) {
        cap = want_total + 1;
        char *nb = (char *)realloc(buf, cap);
        if (!nb) { free(buf); return NULL; }
        buf = nb;
    }
    while (len < want_total) {
        ssize_t rn = recv(cfd, buf + len, want_total - len, 0);
        if (rn <= 0) {
            if (rn < 0 && errno == EINTR) continue;
            break;
        }
        len += (size_t)rn;
    }
    if (len < want_total) { free(buf); return NULL; }
    /* One request per connection; pipelined trailing bytes are not this body. */
    len = want_total;
    buf[len] = '\0';
    *out_total_len = len;
    *out_hdr_end = hdr_end;
    return buf;
}

#define MAX_SSE_CLIENTS 64

static void push_sse_fd(int cfd, int *fds, size_t *n_fds) {
    int fl = fcntl(cfd, F_GETFL, 0);
    if (fl >= 0) fcntl(cfd, F_SETFL, fl | O_NONBLOCK);
    int one = 1;
    setsockopt(cfd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    if (*n_fds < MAX_SSE_CLIENTS) {
        fds[(*n_fds)++] = cfd;
    } else {
        close(fds[0]);
        memmove(&fds[0], &fds[1], (MAX_SSE_CLIENTS - 1) * sizeof(int));
        fds[MAX_SSE_CLIENTS - 1] = cfd;
    }
}

static void handle_http_client(int cfd, const char *root_dir, bool enable_hmr,
                               int *sse_fds, size_t *n_sse,
                               int *mcp_sse_fds, size_t *n_mcp_sse,
                               lean_object *on_http) {
    struct timeval tv = { .tv_sec = 5, .tv_usec = 0 };
    setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    size_t req_len = 0, hdr_end = 0;
    char *req = read_full_http_request(cfd, &req_len, &hdr_end);
    if (!req) {
        close(cfd);
        return;
    }
    char method[16] = {0}, raw_target[2048] = {0};
    const char *sp1 = strchr(req, ' ');
    const char *sp2 = sp1 ? strchr(sp1 + 1, ' ') : NULL;
    const char *rlend = strstr(req, "\r\n");
    if (!sp1 || !sp2 || !rlend || sp2 >= rlend ||
        sp1 == req || (size_t)(sp1 - req) >= sizeof(method) ||
        sp2 == sp1 + 1 || (size_t)(sp2 - sp1 - 1) >= sizeof(raw_target) ||
        !((rlend - sp2 == 9) && (memcmp(sp2 + 1, "HTTP/1.1", 8) == 0 || memcmp(sp2 + 1, "HTTP/1.0", 8) == 0))) {
        free(req);
        send_simple_resp(cfd, 400, "Bad Request", "text/plain; charset=utf-8", "Bad Request\n");
        close(cfd);
        return;
    }
    memcpy(method, req, (size_t)(sp1 - req));
    memcpy(raw_target, sp1 + 1, (size_t)(sp2 - sp1 - 1));
    if (strcmp(method, "OPTIONS") == 0) {
        free(req);
        send_simple_resp(cfd, 204, "No Content", "text/plain; charset=utf-8", "");
        close(cfd);
        return;
    }
    char clean_path[2048];
    if (!sanitize_url_path(raw_target, clean_path, sizeof(clean_path))) {
        free(req);
        send_simple_resp(cfd, 403, "Forbidden", "text/plain; charset=utf-8", "Forbidden\n");
        close(cfd);
        return;
    }

    /* Route Lakeport endpoints, plugin middleware, and dev.proxy requests to the Lean HTTP callback when present.
     * Returning sentinel status `000\n\n` falls through cleanly to static/SPA serving. */
    if (on_http != NULL && !(enable_hmr && strcmp(clean_path, "/__lakeport_hmr") == 0)) {
        const char *line_end = strstr(req, "\r\n");
        const char *hdr_start = (line_end && (size_t)(line_end - req) < hdr_end) ? (line_end + 2) : (req + hdr_end);
        size_t hdr_len = (hdr_start <= req + hdr_end) ? (size_t)((req + hdr_end) - hdr_start) : 0;
        const char *body_ptr = req + hdr_end + 4;
        size_t body_len = (req_len >= hdr_end + 4) ? (req_len - (hdr_end + 4)) : 0;

        str_buf jreq = {0};
        sb_append(&jreq, "{\"method\":", 10);
        sb_append_json_str(&jreq, method, strlen(method));
        sb_append(&jreq, ",\"target\":", 10);
        sb_append_json_str(&jreq, raw_target, strlen(raw_target));
        sb_append(&jreq, ",\"path\":", 8);
        sb_append_json_str(&jreq, clean_path, strlen(clean_path));
        sb_append(&jreq, ",\"headers\":", 11);
        sb_append_json_str(&jreq, hdr_start, hdr_len);
        sb_append(&jreq, ",\"body\":", 8);
        sb_append_json_str(&jreq, body_ptr, body_len);
        char sse_meta[64];
        int smn = snprintf(sse_meta, sizeof(sse_meta), ",\"sseClients\":%zu}", *n_sse);
        sb_append(&jreq, sse_meta, (size_t)smn);
        free(req);
        req = NULL;

        if (jreq.failed) { free(jreq.data); close(cfd); return; }
        lean_object *jreq_obj = lean_mk_string_from_bytes(jreq.data ? jreq.data : "{}", jreq.len);
        free(jreq.data);
        lean_inc(on_http);
        lean_object *hres = lean_apply_2(on_http, jreq_obj, lean_io_mk_world());
        if (!lean_io_result_is_ok(hres)) {
            lean_dec_ref(hres);
            send_simple_resp(cfd, 500, "Internal Server Error", "application/json; charset=utf-8",
                             "{\"error\":\"internal handler error\"}\n");
            close(cfd);
            return;
        }
        lean_object *val = lean_io_result_get_value(hres);
        const char *resp_cstr = lean_string_cstr(val);
        size_t resp_total_bytes = lean_string_size(val) > 0 ? (lean_string_size(val) - 1) : 0;
        const char *nl1 = strchr(resp_cstr, '\n');
        const char *nl2 = nl1 ? strchr(nl1 + 1, '\n') : NULL;
        if (!nl1 || !nl2) {
            lean_dec_ref(hres);
            send_simple_resp(cfd, 500, "Internal Server Error", "text/plain; charset=utf-8", "Malformed response\n");
            close(cfd);
            return;
        }
        int status_code = 0;
        if (nl1 - resp_cstr == 3 && isdigit((unsigned char)resp_cstr[0]) &&
            isdigit((unsigned char)resp_cstr[1]) && isdigit((unsigned char)resp_cstr[2]))
            status_code = (resp_cstr[0]-'0')*100 + (resp_cstr[1]-'0')*10 + resp_cstr[2]-'0';
        if (nl1 - resp_cstr == 3 && status_code == 0) {
            /* Middleware declined the request; fall through to static/SPA file serving. */
            lean_dec_ref(hres);
        } else {
            size_t ct_len = (size_t)(nl2 - (nl1 + 1));
            if (memchr(nl1 + 1, '\r', ct_len) ||
                nl1 - resp_cstr != 3 || status_code < 100 || status_code > 599) {
                lean_dec_ref(hres);
                send_simple_resp(cfd, 500, "Internal Server Error", "text/plain", "Invalid callback response\n");
                close(cfd); return;
            }
            char *ctype = strndup(nl1 + 1, ct_len);
            if (!ctype) { lean_dec_ref(hres); close(cfd); return; }
            const char *rbody = nl2 + 1;
            size_t rbody_off = (size_t)(rbody - resp_cstr);
            size_t rbody_len = resp_total_bytes >= rbody_off ? (resp_total_bytes - rbody_off) : 0;

            if (status_code == 299 && mcp_sse_fds != NULL && n_mcp_sse != NULL) {
                free(ctype);
                const char *sse_hdr =
                    "HTTP/1.1 200 OK\r\n"
                    "Content-Type: text/event-stream; charset=utf-8\r\n"
                    "Cache-Control: no-store\r\n"
                    "Connection: keep-alive\r\n"
                    "Access-Control-Allow-Origin: *\r\n\r\n";
                bool ok_hdr = send_all(cfd, sse_hdr, strlen(sse_hdr));
                bool ok_bdy = ok_hdr && (rbody_len == 0 || send_all(cfd, rbody, rbody_len));
                lean_dec_ref(hres);
                if (!ok_bdy) {
                    close(cfd);
                    return;
                }
                push_sse_fd(cfd, mcp_sse_fds, n_mcp_sse);
                return;
            }

            bool is_head_req = (strcmp(method, "HEAD") == 0);
            if (ct_len > INT_MAX - 640) { free(ctype); lean_dec_ref(hres); close(cfd); return; }
            size_t hdr_cap = ct_len + 640;
            char *hdr = malloc(hdr_cap);
            if (!hdr) { free(ctype); lean_dec_ref(hres); close(cfd); return; }
            int hn = snprintf(hdr, hdr_cap,
                              "HTTP/1.1 %d %s\r\n"
                              "Content-Type: %s\r\n"
                              "Content-Length: %zu\r\n"
                              "Cache-Control: no-store\r\n"
                              "Access-Control-Allow-Origin: *\r\n"
                              "Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS\r\n"
                              "Access-Control-Allow-Headers: *\r\n"
                              "Access-Control-Expose-Headers: Mcp-Session-Id\r\n"
                              "Connection: close\r\n\r\n",
                              status_code, http_reason_phrase(status_code), ctype, rbody_len);
            free(ctype);
            if (hn < 0 || (size_t)hn >= hdr_cap) { free(hdr); lean_dec_ref(hres); close(cfd); return; }
            send_all(cfd, hdr, (size_t)hn);
            free(hdr);
            if (!is_head_req && rbody_len > 0) send_all(cfd, rbody, rbody_len);
            lean_dec_ref(hres);
            close(cfd);
            return;
        }
    }

    bool is_head = (strcmp(method, "HEAD") == 0);
    bool is_get = (strcmp(method, "GET") == 0);
    free(req);
    if (!is_head && !is_get) {
        send_simple_resp(cfd, 405, "Method Not Allowed", "text/plain; charset=utf-8", "Method Not Allowed\n");
        close(cfd);
        return;
    }
    if (enable_hmr && strcmp(clean_path, "/__lakeport_hmr") == 0) {
        const char *sse_hdr =
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/event-stream; charset=utf-8\r\n"
            "Cache-Control: no-store\r\n"
            "Connection: keep-alive\r\n"
            "Access-Control-Allow-Origin: *\r\n\r\n"
            ": connected\n\n";
        if (!send_all(cfd, sse_hdr, strlen(sse_hdr))) {
            close(cfd);
            return;
        }
        push_sse_fd(cfd, sse_fds, n_sse);
        return;
    }

    char full_path[4096];
    if (strlen(root_dir) > sizeof(full_path) - 12 ||
        strlen(clean_path) > sizeof(full_path) - 1 - strlen(root_dir)) {
        send_simple_resp(cfd, 400, "Bad Request", "text/plain", "Path too long\n");
        close(cfd); return;
    }
    if (strcmp(clean_path, "/") == 0) {
        snprintf(full_path, sizeof(full_path), "%s/index.html", root_dir);
    } else {
        snprintf(full_path, sizeof(full_path), "%s%s", root_dir, clean_path);
    }
    struct stat st;
    if (stat(full_path, &st) == 0 && S_ISDIR(st.st_mode)) {
        size_t flen = strlen(full_path);
        if (flen + 12 >= sizeof(full_path)) { close(cfd); return; }
        {
            if (full_path[flen - 1] != '/') strcat(full_path, "/");
            strcat(full_path, "index.html");
        }
    }
    if (stat(full_path, &st) != 0 || !S_ISREG(st.st_mode)) {
        /* SPA fallback for extensionless routes */
        const char *slash = strrchr(clean_path, '/');
        const char *base = slash ? (slash + 1) : clean_path;
        if (strchr(base, '.') == NULL && strncmp(clean_path, "/_lakeport/", 11) != 0 &&
            strncmp(clean_path, "/__lakeport_", 12) != 0) {
            snprintf(full_path, sizeof(full_path), "%s/index.html", root_dir);
        }
    }
    if (stat(full_path, &st) != 0 || !S_ISREG(st.st_mode)) {
        send_simple_resp(cfd, 404, "Not Found", "text/plain; charset=utf-8", "Not Found\n");
        close(cfd);
        return;
    }

    size_t fsize = 0;
    uint8_t *fdata = slurp_file(full_path, &fsize);
    if (!fdata) {
        send_simple_resp(cfd, 500, "Internal Server Error", "text/plain; charset=utf-8", "Read Error\n");
        close(cfd);
        return;
    }
    const char *mime = mime_for_path(full_path);
    char hdr[512];
    int hn = snprintf(hdr, sizeof(hdr),
                      "HTTP/1.1 200 OK\r\n"
                      "Content-Type: %s\r\n"
                      "Content-Length: %zu\r\n"
                      "Cache-Control: no-store\r\n"
                      "Access-Control-Allow-Origin: *\r\n"
                      "Connection: close\r\n\r\n",
                      mime, fsize);
    send_all(cfd, hdr, (size_t)hn);
    if (!is_head && fsize > 0) send_all(cfd, fdata, fsize);
    free(fdata);
    close(cfd);
}

static uint64_t monotonic_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static void broadcast_sse_lines(int *sse_fds, size_t *n_sse, const char *payload_lines) {
    if (*n_sse == 0 || !payload_lines || !*payload_lines) return;
    char *copy = strdup(payload_lines);
    if (!copy) return;
    char *save = NULL;
    for (char *line = strtok_r(copy, "\n", &save); line != NULL; line = strtok_r(NULL, "\n", &save)) {
        if (*line == '\0') continue;
        size_t l = strlen(line);
        if (l > SIZE_MAX - 16 || l > INT_MAX - 16) break;
        char *frame = (char *)malloc(l + 16);
        if (!frame) break;
        int fn = snprintf(frame, l + 16, "data: %s\n\n", line);
        size_t write_idx = 0;
        for (size_t i = 0; i < *n_sse; i++) {
            ssize_t sn = send(sse_fds[i], frame, (size_t)fn, MSG_NOSIGNAL);
            if (sn == (ssize_t)fn) {
                sse_fds[write_idx++] = sse_fds[i];
            } else {
                close(sse_fds[i]);
            }
        }
        *n_sse = write_idx;
        free(frame);
    }
    free(copy);
}

static void prune_sse_array(struct pollfd *pfds_base, int *fds, size_t *n_fds) {
    size_t keep = 0;
    for (size_t i = 0; i < *n_fds; i++) {
        short rev = pfds_base[i].revents;
        bool dead = (rev & (POLLERR | POLLHUP | POLLNVAL)) != 0;
        if (!dead && (rev & POLLIN)) {
            char tmp[64];
            ssize_t rn = recv(fds[i], tmp, sizeof(tmp), 0);
            if (rn == 0 || (rn < 0 && errno != EAGAIN && errno != EWOULDBLOCK)) dead = true;
        }
        if (dead) close(fds[i]);
        else fds[keep++] = fds[i];
    }
    *n_fds = keep;
}

static lean_obj_res dev_serve_loop_impl(const char *root_dir, const char *host_str,
                                        uint32_t port, uint8_t enable_hmr, uint8_t mcp_banner,
                                        uint32_t poll_ms, const char *ready_file,
                                        lean_object *on_bound, lean_object *on_poll,
                                        bool poll_takes_str, lean_object *on_http) {
    if (port > 65535u) {
        if (on_bound) lean_dec(on_bound);
        if (on_poll) lean_dec(on_poll);
        if (on_http) lean_dec(on_http);
        return mk_io_err("devServe: port must be in 0..65535");
    }
    signal(SIGPIPE, SIG_IGN);
    g_lp_stop_server = 0;
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = lp_sig_handler;
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGTERM, &sa, NULL);

    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) {
        if (on_bound) lean_dec(on_bound);
        if (on_poll) lean_dec(on_poll);
        if (on_http) lean_dec(on_http);
        return mk_io_err("hmrDevServe socket() failed");
    }
    int one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    if (!host_str || !*host_str || strcmp(host_str, "0.0.0.0") == 0) {
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
    } else if (inet_pton(AF_INET, host_str, &addr.sin_addr) != 1) {
        close(lfd);
        if (on_bound) lean_dec(on_bound);
        if (on_poll) lean_dec(on_poll);
        if (on_http) lean_dec(on_http);
        return mk_io_err_fmt("hmrDevServe invalid IPv4 address", host_str);
    }

    if (bind(lfd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        char ebuf[256];
        snprintf(ebuf, sizeof(ebuf), "hmrDevServe bind(%s:%u) failed: %s", host_str, port, strerror(errno));
        close(lfd);
        if (on_bound) lean_dec(on_bound);
        if (on_poll) lean_dec(on_poll);
        if (on_http) lean_dec(on_http);
        return mk_io_err(ebuf);
    }
    if (listen(lfd, 64) != 0) {
        close(lfd);
        if (on_bound) lean_dec(on_bound);
        if (on_poll) lean_dec(on_poll);
        if (on_http) lean_dec(on_http);
        return mk_io_err("hmrDevServe listen() failed");
    }
    int fl = fcntl(lfd, F_GETFL, 0);
    if (fl >= 0) fcntl(lfd, F_SETFL, fl | O_NONBLOCK);

    struct sockaddr_in bound_addr;
    socklen_t blen = sizeof(bound_addr);
    uint16_t actual_port = (uint16_t)port;
    if (getsockname(lfd, (struct sockaddr *)&bound_addr, &blen) == 0) {
        actual_port = ntohs(bound_addr.sin_port);
    }
    if (on_bound != NULL) {
        char pbuf[32];
        snprintf(pbuf, sizeof(pbuf), "%u", (unsigned)actual_port);
        lean_object *bres = lean_apply_2(on_bound, lean_mk_string(pbuf), lean_io_mk_world());
        lean_dec_ref(bres);
    }
    if (ready_file && *ready_file) {
        FILE *rf = fopen(ready_file, "w");
        if (rf) {
            fprintf(rf, "%u\n", (unsigned)actual_port);
            fclose(rf);
        }
    }
    printf("lakeport %s: http://%s:%u/ -> %s%s%s\n",
           enable_hmr ? "dev" : "serve",
           (host_str && *host_str) ? host_str : "0.0.0.0",
           (unsigned)actual_port,
           root_dir,
           enable_hmr ? " (HMR active at /__lakeport_hmr)" : "",
           mcp_banner ? " [MCP /_lakeport/mcp]" : "");
    fflush(stdout);

    int sse_fds[MAX_SSE_CLIENTS];
    size_t n_sse = 0;
    int mcp_sse_fds[MAX_SSE_CLIENTS];
    size_t n_mcp_sse = 0;
    uint32_t interval = poll_ms > 0 ? poll_ms : 250;
    uint64_t next_poll = monotonic_ms() + interval;

    while (!g_lp_stop_server) {
        uint64_t now = monotonic_ms();
        int timeout = (now >= next_poll) ? 0 : (int)(next_poll - now);
        struct pollfd pfds[1 + 2 * MAX_SSE_CLIENTS];
        pfds[0].fd = lfd;
        pfds[0].events = POLLIN;
        pfds[0].revents = 0;
        for (size_t i = 0; i < n_sse; i++) {
            pfds[1 + i].fd = sse_fds[i];
            pfds[1 + i].events = POLLIN;
            pfds[1 + i].revents = 0;
        }
        for (size_t i = 0; i < n_mcp_sse; i++) {
            pfds[1 + n_sse + i].fd = mcp_sse_fds[i];
            pfds[1 + n_sse + i].events = POLLIN;
            pfds[1 + n_sse + i].revents = 0;
        }
        int pr = poll(pfds, (nfds_t)(1 + n_sse + n_mcp_sse), timeout);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }
        size_t prev_n_sse = n_sse;
        prune_sse_array(&pfds[1], sse_fds, &n_sse);
        prune_sse_array(&pfds[1 + prev_n_sse], mcp_sse_fds, &n_mcp_sse);

        if (pfds[0].revents & POLLIN) {
            while (1) {
                int cfd = accept(lfd, NULL, NULL);
                if (cfd < 0) break;
                handle_http_client(cfd, root_dir, enable_hmr != 0, sse_fds, &n_sse,
                                   mcp_sse_fds, &n_mcp_sse, on_http);
            }
        }

        now = monotonic_ms();
        if (now >= next_poll && on_poll != NULL) {
            next_poll = now + interval;
            lean_inc(on_poll);
            lean_object *arg = lean_box(0);
            if (poll_takes_str) {
                char cbuf[32];
                snprintf(cbuf, sizeof(cbuf), "%zu", n_sse);
                arg = lean_mk_string(cbuf);
            }
            lean_object *res = lean_apply_2(on_poll, arg, lean_io_mk_world());
            if (lean_io_result_is_ok(res)) {
                lean_object *val = lean_io_result_get_value(res);
                const char *msg = lean_string_cstr(val);
                if (strcmp(msg, "__STOP__") == 0) {
                    lean_dec_ref(res);
                    break;
                }
                if (enable_hmr && msg[0] != '\0') {
                    broadcast_sse_lines(sse_fds, &n_sse, msg);
                }
                lean_dec_ref(res);
            } else {
                lean_dec_ref(res);
            }
        }
    }

    for (size_t i = 0; i < n_sse; i++) close(sse_fds[i]);
    for (size_t i = 0; i < n_mcp_sse; i++) close(mcp_sse_fds[i]);
    close(lfd);
    if (on_poll) lean_dec(on_poll);
    if (on_http) lean_dec(on_http);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_hmr_dev_serve(b_lean_obj_arg root_dir_obj, b_lean_obj_arg host_obj,
                                          uint32_t port, uint8_t enable_hmr, uint32_t poll_ms,
                                          b_lean_obj_arg ready_port_file_obj,
                                          lean_obj_arg on_poll, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(root_dir_obj) || text_has_nul(host_obj) || text_has_nul(ready_port_file_obj)) {
        if (on_poll) lean_dec(on_poll);
        return mk_io_err("lp_hmr_dev_serve: embedded NUL in path/control text");
    }
    return dev_serve_loop_impl(lean_string_cstr(root_dir_obj), lean_string_cstr(host_obj),
                               port, enable_hmr, 0, poll_ms, lean_string_cstr(ready_port_file_obj),
                               NULL, on_poll, false, NULL);
}

LEAN_EXPORT lean_obj_res lp_dev_serve_ext(b_lean_obj_arg root_dir_obj, b_lean_obj_arg host_obj,
                                          uint32_t port, uint8_t enable_hmr, uint8_t enable_mcp,
                                          uint32_t poll_ms, b_lean_obj_arg ready_port_file_obj,
                                          lean_obj_arg on_bound, lean_obj_arg on_poll,
                                          lean_obj_arg on_http, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(root_dir_obj) || text_has_nul(host_obj) || text_has_nul(ready_port_file_obj)) {
        if (on_bound) lean_dec(on_bound);
        if (on_poll) lean_dec(on_poll);
        if (on_http) lean_dec(on_http);
        return mk_io_err("lp_dev_serve_ext: embedded NUL in path/control text");
    }
    return dev_serve_loop_impl(lean_string_cstr(root_dir_obj), lean_string_cstr(host_obj),
                               port, enable_hmr, enable_mcp, poll_ms,
                               lean_string_cstr(ready_port_file_obj),
                               on_bound, on_poll, true, on_http);
}

/* =========================================================================
 * 6. Process Liveness & Local HTTP/1.1 Client (for MCP Discovery & Gateway)
 * ========================================================================= */

LEAN_EXPORT lean_obj_res lp_pid_alive(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) {
        return lean_io_result_mk_ok(lean_box(0));
    }
    int r = kill((pid_t)pid, 0);
    bool alive = (r == 0) || (errno == EPERM);
    return lean_io_result_mk_ok(lean_box(alive ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_getpid(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box_uint32((uint32_t)getpid()));
}

/* Returns 0 = verified dead (ESRCH), 1 = alive (kill == 0), 2 = unknown/EPERM. */
LEAN_EXPORT lean_obj_res lp_pid_status(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) {
        return lean_io_result_mk_ok(lean_box(0));
    }
    int r = kill((pid_t)pid, 0);
    if (r == 0) return lean_io_result_mk_ok(lean_box(1));
    if (errno == ESRCH) return lean_io_result_mk_ok(lean_box(0));
    return lean_io_result_mk_ok(lean_box(2));
}

/* Returns "OK:<start_time>", "DEAD", or "UNKNOWN". Never treats permission errors as dead. */
LEAN_EXPORT lean_obj_res lp_proc_start_time(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) return lean_io_result_mk_ok(lean_mk_string("DEAD"));
#if defined(__linux__)
    char path[64];
    snprintf(path, sizeof(path), "/proc/%u/stat", (unsigned)pid);
    FILE *fp = fopen(path, "rb");
    if (!fp) {
        if (errno == ENOENT || errno == ESRCH) {
            return lean_io_result_mk_ok(lean_mk_string("DEAD"));
        }
        return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
    }
    char buf[4096];
    size_t n = fread(buf, 1, sizeof(buf) - 1, fp);
    fclose(fp);
    buf[n] = '\0';
    char *rparen = strrchr(buf, ')');
    if (!rparen || rparen[1] != ' ') {
        return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
    }
    /* Fields after ") ": field 3 is state (index 0); field 22 is starttime (index 19). */
    const char *p = rparen + 2;
    int field = 0;
    const char *tok_start = NULL;
    size_t tok_len = 0;
    while (*p) {
        while (*p == ' ') p++;
        if (!*p) break;
        const char *s = p;
        while (*p && *p != ' ' && *p != '\n' && *p != '\r') p++;
        if (field == 19) {
            tok_start = s;
            tok_len = (size_t)(p - s);
            break;
        }
        field++;
    }
    if (!tok_start || tok_len == 0 || tok_len > 64) {
        return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
    }
    char out[96];
    snprintf(out, sizeof(out), "OK:%.*s", (int)tok_len, tok_start);
    return lean_io_result_mk_ok(lean_mk_string(out));
#elif defined(__APPLE__)
    struct proc_bsdinfo bi;
    int ret = proc_pidinfo((int)pid, PROC_PIDTBSDINFO, 0, &bi, (int)sizeof(bi));
    if (ret <= 0) {
        if (errno == ESRCH) return lean_io_result_mk_ok(lean_mk_string("DEAD"));
        return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
    }
    char out[96];
    snprintf(out, sizeof(out), "OK:%llu.%llu",
             (unsigned long long)bi.pbi_start_tvsec,
             (unsigned long long)bi.pbi_start_tvusec);
    return lean_io_result_mk_ok(lean_mk_string(out));
#else
    return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
#endif
}

LEAN_EXPORT lean_obj_res lp_proc_cmdline(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) return lean_io_result_mk_ok(lean_mk_string(""));
#if defined(__linux__)
    char path[64];
    snprintf(path, sizeof(path), "/proc/%u/cmdline", (unsigned)pid);
    FILE *fp = fopen(path, "rb");
    if (!fp) return lean_io_result_mk_ok(lean_mk_string(""));
    char buf[512];
    size_t n = fread(buf, 1, sizeof(buf) - 1, fp);
    fclose(fp);
    if (n == 0) return lean_io_result_mk_ok(lean_mk_string(""));
    while (n > 0 && buf[n - 1] == '\0') n--;
    for (size_t i = 0; i < n; i++) {
        if (buf[i] == '\0' || buf[i] == '\n' || buf[i] == '\r') buf[i] = ' ';
    }
    buf[n] = '\0';
    return lean_io_result_mk_ok(lean_mk_string(buf));
#else
    return lean_io_result_mk_ok(lean_mk_string(""));
#endif
}

LEAN_EXPORT lean_obj_res lp_flock_holder_info(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(path_obj)) return lean_io_result_mk_ok(lean_mk_string(""));
#if defined(__linux__)
    const char *path = lean_string_cstr(path_obj);
    struct stat st;
    if (stat(path, &st) != 0) return lean_io_result_mk_ok(lean_mk_string(""));
    char target_key[96];
    snprintf(target_key, sizeof(target_key), "%02x:%02x:%llu",
             (unsigned)major(st.st_dev), (unsigned)minor(st.st_dev),
             (unsigned long long)st.st_ino);
    FILE *fp = fopen("/proc/locks", "rb");
    if (!fp) return lean_io_result_mk_ok(lean_mk_string(""));
    char line[512];
    unsigned long holder_pid = 0;
    while (fgets(line, sizeof(line), fp) != NULL) {
        if (!strstr(line, "FLOCK")) continue;
        if (!strstr(line, target_key)) continue;
        /* Format: "1: FLOCK  ADVISORY  WRITE <pid> <maj>:<min>:<ino> 0 EOF" */
        char *p = line;
        int col = 0;
        while (*p) {
            while (*p == ' ' || *p == '\t') p++;
            if (!*p) break;
            char *s = p;
            while (*p && *p != ' ' && *p != '\t' && *p != '\n') p++;
            if (col == 4) {
                holder_pid = strtoul(s, NULL, 10);
                break;
            }
            col++;
        }
        if (holder_pid > 0) break;
    }
    fclose(fp);
    if (holder_pid == 0) return lean_io_result_mk_ok(lean_mk_string(""));
    char cmd_path[64];
    snprintf(cmd_path, sizeof(cmd_path), "/proc/%lu/cmdline", holder_pid);
    char cmd[384];
    cmd[0] = '\0';
    FILE *cfp = fopen(cmd_path, "rb");
    if (cfp) {
        size_t n = fread(cmd, 1, sizeof(cmd) - 1, cfp);
        fclose(cfp);
        while (n > 0 && cmd[n - 1] == '\0') n--;
        for (size_t i = 0; i < n; i++) {
            if (cmd[i] == '\0' || cmd[i] == '\n' || cmd[i] == '\r') cmd[i] = ' ';
        }
        cmd[n] = '\0';
    }
    char out[448];
    if (cmd[0] != '\0') {
        snprintf(out, sizeof(out), "%lu %s", holder_pid, cmd);
    } else {
        snprintf(out, sizeof(out), "%lu", holder_pid);
    }
    return lean_io_result_mk_ok(lean_mk_string(out));
#else
    (void)path_obj;
    return lean_io_result_mk_ok(lean_mk_string(""));
#endif
}

LEAN_EXPORT lean_obj_res lp_dev_stop_requested(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box(g_lp_stop_server != 0 ? 1 : 0));
}

/* Global compile-cancel flag and per-call cancel tokens for owned compiler process groups. */
static int g_lp_compile_cancel = 0;

#define LP_CANCEL_TOKEN_MAX 64
typedef struct {
    bool in_use;
    int cancelled;
} lp_cancel_token_slot;

static pthread_mutex_t g_cancel_tokens_mu = PTHREAD_MUTEX_INITIALIZER;
static lp_cancel_token_slot g_cancel_tokens[LP_CANCEL_TOKEN_MAX];

static bool lp_is_cancelled_c(uint64_t token) {
    if (__atomic_load_n(&g_lp_compile_cancel, __ATOMIC_ACQUIRE) != 0) return true;
    if (g_lp_stop_server != 0) return true;
    if (token >= 1 && token <= LP_CANCEL_TOKEN_MAX) {
        if (__atomic_load_n(&g_cancel_tokens[token - 1].cancelled, __ATOMIC_ACQUIRE) != 0) return true;
    }
    return false;
}

LEAN_EXPORT lean_obj_res lp_compile_cancel_request(lean_obj_arg world) {
    (void)world;
    __atomic_store_n(&g_lp_compile_cancel, 1, __ATOMIC_RELEASE);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_compile_cancel_clear(lean_obj_arg world) {
    (void)world;
    __atomic_store_n(&g_lp_compile_cancel, 0, __ATOMIC_RELEASE);
    g_lp_stop_server = 0;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_compile_cancel_requested(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box(lp_is_cancelled_c(0) ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_new(lean_obj_arg world) {
    (void)world;
    pthread_mutex_lock(&g_cancel_tokens_mu);
    int slot = -1;
    for (int i = 0; i < LP_CANCEL_TOKEN_MAX; i++) {
        if (!g_cancel_tokens[i].in_use) {
            g_cancel_tokens[i].in_use = true;
            __atomic_store_n(&g_cancel_tokens[i].cancelled, 0, __ATOMIC_RELEASE);
            slot = i;
            break;
        }
    }
    pthread_mutex_unlock(&g_cancel_tokens_mu);
    if (slot < 0) return mk_io_err("lp_cancel_token_new: too many concurrent cancel tokens");
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(slot + 1)));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_cancel(uint64_t token, lean_obj_arg world) {
    (void)world;
    if (token >= 1 && token <= LP_CANCEL_TOKEN_MAX) {
        __atomic_store_n(&g_cancel_tokens[token - 1].cancelled, 1, __ATOMIC_RELEASE);
    }
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_is_cancelled(uint64_t token, lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box(lp_is_cancelled_c(token) ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_free(uint64_t token, lean_obj_arg world) {
    (void)world;
    pthread_mutex_lock(&g_cancel_tokens_mu);
    if (token >= 1 && token <= LP_CANCEL_TOKEN_MAX) {
        g_cancel_tokens[token - 1].in_use = false;
        __atomic_store_n(&g_cancel_tokens[token - 1].cancelled, 0, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&g_cancel_tokens_mu);
    return lean_io_result_mk_ok(lean_box(0));
}

extern char **environ;

static char *lp_resolve_exec_path(const char *cmd, char **envp) {
    if (!cmd || !*cmd) return NULL;
    if (strchr(cmd, '/') != NULL) {
        return strdup(cmd);
    }
    const char *path_val = NULL;
    if (envp) {
        for (size_t i = 0; envp[i] != NULL; i++) {
            if (strncmp(envp[i], "PATH=", 5) == 0) {
                path_val = envp[i] + 5;
                break;
            }
        }
    }
    if (!path_val) path_val = getenv("PATH");
    if (!path_val || !*path_val) path_val = "/usr/local/bin:/usr/bin:/bin";
    size_t cmd_len = strlen(cmd);
    const char *p = path_val;
    while (*p) {
        const char *colon = strchr(p, ':');
        size_t dir_len = colon ? (size_t)(colon - p) : strlen(p);
        const char *dir = (dir_len == 0) ? "." : p;
        size_t eff_len = (dir_len == 0) ? 1 : dir_len;
        char *cand = (char *)malloc(eff_len + 1 + cmd_len + 1);
        if (!cand) return NULL;
        memcpy(cand, dir, eff_len);
        cand[eff_len] = '/';
        memcpy(cand + eff_len + 1, cmd, cmd_len + 1);
        if (access(cand, X_OK) == 0) {
            struct stat st;
            if (stat(cand, &st) == 0 && !S_ISDIR(st.st_mode)) {
                return cand;
            }
        }
        free(cand);
        if (!colon) break;
        p = colon + 1;
    }
    return NULL;
}

static char **lp_build_envp(b_lean_obj_arg env_kv_obj, bool inherit_env) {
    size_t n_ov = lean_array_size(env_kv_obj);
    size_t cap = 64 + n_ov;
    size_t len = 0;
    char **out = (char **)calloc(cap, sizeof(char *));
    if (!out) return NULL;

    if (inherit_env && environ) {
        for (size_t i = 0; environ[i] != NULL; i++) {
            if (len + 2 >= cap) {
                cap *= 2;
                char **n = (char **)realloc(out, cap * sizeof(char *));
                if (!n) { for (size_t j = 0; j < len; j++) free(out[j]); free(out); return NULL; }
                out = n;
            }
            out[len] = strdup(environ[i]);
            if (!out[len]) { for (size_t j = 0; j < len; j++) free(out[j]); free(out); return NULL; }
            len++;
        }
    }

    for (size_t i = 0; i < n_ov; i++) {
        lean_object *item = lean_array_get_core(env_kv_obj, i);
        const char *entry = lean_string_cstr(item);
        const char *eq = strchr(entry, '=');
        size_t key_len = eq ? (size_t)(eq - entry) : strlen(entry);
        if (key_len == 0) continue;
        /* Remove any existing matching key. */
        for (size_t j = 0; j < len; ) {
            if (strncmp(out[j], entry, key_len) == 0 && out[j][key_len] == '=') {
                free(out[j]);
                out[j] = out[len - 1];
                out[len - 1] = NULL;
                len--;
            } else {
                j++;
            }
        }
        if (eq != NULL) {
            if (len + 2 >= cap) {
                cap *= 2;
                char **n = (char **)realloc(out, cap * sizeof(char *));
                if (!n) { for (size_t j = 0; j < len; j++) free(out[j]); free(out); return NULL; }
                out = n;
            }
            out[len] = strdup(entry);
            if (!out[len]) { for (size_t j = 0; j < len; j++) free(out[j]); free(out); return NULL; }
            len++;
        }
    }
    out[len] = NULL;
    return out;
}

static void lp_free_strv(char **v) {
    if (!v) return;
    for (size_t i = 0; v[i] != NULL; i++) free(v[i]);
    free(v);
}

static lean_obj_res lp_mk_clean_lean_string(const str_buf *sb) {
    if (!sb->data || sb->len == 0) return lean_mk_string("");
    /* Replace any embedded NUL byte so Lean string length matches C invariants cleanly. */
    bool has_nul = (memchr(sb->data, 0, sb->len) != NULL);
    if (!has_nul) {
        return lean_mk_string_from_bytes(sb->data, sb->len);
    }
    char *copy = (char *)malloc(sb->len);
    if (!copy) return lean_mk_string("");
    for (size_t i = 0; i < sb->len; i++) {
        copy[i] = (sb->data[i] == '\0') ? ' ' : sb->data[i];
    }
    lean_obj_res s = lean_mk_string_from_bytes(copy, sb->len);
    free(copy);
    return s;
}

static lean_obj_res lp_mk_pgroup_result(int exit_code, const str_buf *out_sb, const str_buf *err_sb,
                                        bool cancelled, bool timed_out) {
    char code_buf[32];
    snprintf(code_buf, sizeof(code_buf), "%d", exit_code);
    lean_obj_res arr = lean_mk_empty_array_with_capacity(lean_box(5));
    arr = lean_array_push(arr, lean_mk_string(code_buf));
    arr = lean_array_push(arr, lp_mk_clean_lean_string(out_sb));
    arr = lean_array_push(arr, lp_mk_clean_lean_string(err_sb));
    arr = lean_array_push(arr, lean_mk_string(cancelled ? "1" : "0"));
    arr = lean_array_push(arr, lean_mk_string(timed_out ? "1" : "0"));
    return lean_io_result_mk_ok(arr);
}

static void lp_drain_pipe_nonblock(int *fd_ptr, str_buf *buf, size_t max_bytes, bool *hit_limit) {
    if (hit_limit) *hit_limit = false;
    if (*fd_ptr < 0) return;
    char tmp[8192];
    size_t total = 0;
    while (total < max_bytes) {
        size_t want = sizeof(tmp);
        if (max_bytes - total < want) want = max_bytes - total;
        ssize_t n = read(*fd_ptr, tmp, want);
        if (n > 0) {
            total += (size_t)n;
            if (!buf->failed && buf->len < (64u * 1024u * 1024u)) {
                sb_append(buf, tmp, (size_t)n);
            }
        } else if (n == 0) {
            close(*fd_ptr);
            *fd_ptr = -1;
            return;
        } else {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) return;
            close(*fd_ptr);
            *fd_ptr = -1;
            return;
        }
    }
    if (hit_limit) *hit_limit = true;
}

/* Process-group liveness probe: 0 = verified empty (ESRCH), 1 = live member, 2 = unknown/EPERM. */
LEAN_EXPORT lean_obj_res lp_pgid_status(uint32_t pgid, lean_obj_arg world) {
    (void)world;
    if (pgid == 0) return lean_io_result_mk_ok(lean_box(0));
    if (kill(-(pid_t)pgid, 0) == 0) {
        return lean_io_result_mk_ok(lean_box(1));
    }
    if (errno == ESRCH) return lean_io_result_mk_ok(lean_box(0));
    return lean_io_result_mk_ok(lean_box(2));
}

/* In-process flock(2) holds (Linux-only in production so darwin stays on lockdir with build.sh).
 * Held lock FDs stay FD_CLOEXEC in the parent, and lp_run_cancellable_pgroup deliberately clears
 * FD_CLOEXEC on them in spawned compiler group leaders (e.g. timeout -> driver) so surviving
 * synchronous holders keep both flocks held under a CLI/dev-server SIGKILL. */
#define LP_FLOCK_HOLD_MAX 32
typedef struct {
    bool in_use;
    bool held;
    bool retained;
    int fd0;
    int fd1;
} lp_flock_hold_slot;

static pthread_mutex_t g_flock_holds_mu = PTHREAD_MUTEX_INITIALIZER;
static lp_flock_hold_slot g_flock_holds[LP_FLOCK_HOLD_MAX];

/* Deterministic fault-injection flags for tests (also controlled via env vars). */
static int g_lp_test_fail_owner_publish = 0;
static int g_lp_test_fail_group_drain = 0;

static bool lp_fault_owner_publish_enabled(void) {
    if (__atomic_load_n(&g_lp_test_fail_owner_publish, __ATOMIC_ACQUIRE) != 0) return true;
    const char *v = getenv("LAKEPORT_TEST_FAIL_OWNER_PUBLISH");
    return (v && strcmp(v, "1") == 0);
}

static bool lp_fault_group_drain_enabled(void) {
    if (__atomic_load_n(&g_lp_test_fail_group_drain, __ATOMIC_ACQUIRE) != 0) return true;
    const char *v = getenv("LAKEPORT_TEST_FAIL_GROUP_DRAIN");
    return (v && strcmp(v, "1") == 0);
}

LEAN_EXPORT lean_obj_res lp_test_set_lock_faults(uint8_t fail_publish, uint8_t fail_drain, lean_obj_arg world) {
    (void)world;
    __atomic_store_n(&g_lp_test_fail_owner_publish, fail_publish != 0 ? 1 : 0, __ATOMIC_RELEASE);
    __atomic_store_n(&g_lp_test_fail_group_drain, fail_drain != 0 ? 1 : 0, __ATOMIC_RELEASE);
    return lean_io_result_mk_ok(lean_box(0));
}

static int lp_open_lock_fd(const char *path) {
    int fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0644);
    if (fd < 0 && errno == EACCES) {
        fd = open(path, O_RDONLY | O_CLOEXEC);
    }
    if (fd >= 0 && fd < 3) {
        int nfd = fcntl(fd, F_DUPFD_CLOEXEC, 3);
        close(fd);
        fd = nfd;
    }
    return fd;
}

LEAN_EXPORT lean_obj_res lp_flock_open_pair(b_lean_obj_arg lock0_obj, b_lean_obj_arg lock1_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(lock0_obj) || text_has_nul(lock1_obj)) {
        return mk_io_err("lp_flock_open_pair: embedded NUL in lock path");
    }
    const char *l0 = lean_string_cstr(lock0_obj);
    const char *l1 = lean_string_cstr(lock1_obj);
    int fd0 = lp_open_lock_fd(l0);
    if (fd0 < 0) return mk_io_err_fmt("lp_flock_open_pair open(lock0)", strerror(errno));
    int fd1 = lp_open_lock_fd(l1);
    if (fd1 < 0) {
        int e = errno;
        close(fd0);
        return mk_io_err_fmt("lp_flock_open_pair open(lock1)", strerror(e));
    }
    pthread_mutex_lock(&g_flock_holds_mu);
    int slot = -1;
    for (int i = 0; i < LP_FLOCK_HOLD_MAX; i++) {
        if (!g_flock_holds[i].in_use) {
            g_flock_holds[i].in_use = true;
            g_flock_holds[i].held = false;
            g_flock_holds[i].retained = false;
            g_flock_holds[i].fd0 = fd0;
            g_flock_holds[i].fd1 = fd1;
            slot = i;
            break;
        }
    }
    pthread_mutex_unlock(&g_flock_holds_mu);
    if (slot < 0) {
        close(fd1);
        close(fd0);
        return mk_io_err("lp_flock_open_pair: too many concurrent flock holds");
    }
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(slot + 1)));
}

/* Try non-blocking LOCK_EX on lock `which` (0 or 1): 1 = acquired, 0 = busy (EWOULDBLOCK), 2 = error. */
LEAN_EXPORT lean_obj_res lp_flock_try_lock(uint64_t handle, uint8_t which, lean_obj_arg world) {
    (void)world;
    int fd = -1;
    pthread_mutex_lock(&g_flock_holds_mu);
    if (handle >= 1 && handle <= LP_FLOCK_HOLD_MAX && g_flock_holds[handle - 1].in_use) {
        fd = (which == 0) ? g_flock_holds[handle - 1].fd0 : g_flock_holds[handle - 1].fd1;
    }
    pthread_mutex_unlock(&g_flock_holds_mu);
    if (fd < 0) return lean_io_result_mk_ok(lean_box(2));

    int r;
    do {
        r = flock(fd, LOCK_EX | LOCK_NB);
    } while (r != 0 && errno == EINTR);

    if (r == 0) {
        if (which == 1) {
            pthread_mutex_lock(&g_flock_holds_mu);
            if (handle >= 1 && handle <= LP_FLOCK_HOLD_MAX && g_flock_holds[handle - 1].in_use) {
                g_flock_holds[handle - 1].held = true;
            }
            pthread_mutex_unlock(&g_flock_holds_mu);
        }
        return lean_io_result_mk_ok(lean_box(1));
    }
    if (errno == EWOULDBLOCK || errno == EAGAIN) {
        return lean_io_result_mk_ok(lean_box(0));
    }
    return lean_io_result_mk_ok(lean_box(2));
}

/* Close parent's lock FDs WITHOUT calling flock(LOCK_UN), so if any child inherited the FDs
 * the open file descriptions keep the flock held until the last descendant closes them.
 * If the hold was marked `retained` due to an undrained process group, deliberately keep the
 * FDs open (leaked for the life of the process) so contenders stay excluded. */
LEAN_EXPORT lean_obj_res lp_flock_close_pair(uint64_t handle, lean_obj_arg world) {
    (void)world;
    int fd0 = -1, fd1 = -1;
    bool retained = false;
    pthread_mutex_lock(&g_flock_holds_mu);
    if (handle >= 1 && handle <= LP_FLOCK_HOLD_MAX && g_flock_holds[handle - 1].in_use) {
        if (g_flock_holds[handle - 1].retained) {
            retained = true;
        } else {
            fd0 = g_flock_holds[handle - 1].fd0;
            fd1 = g_flock_holds[handle - 1].fd1;
            g_flock_holds[handle - 1].in_use = false;
            g_flock_holds[handle - 1].held = false;
            g_flock_holds[handle - 1].retained = false;
            g_flock_holds[handle - 1].fd0 = -1;
            g_flock_holds[handle - 1].fd1 = -1;
        }
    }
    pthread_mutex_unlock(&g_flock_holds_mu);
    if (retained) {
        fprintf(stderr, "lakeport: retaining flock FDs for life of process due to undrained compiler group\n");
        return lean_io_result_mk_ok(lean_box(0));
    }
    if (fd1 >= 0) close(fd1);
    if (fd0 >= 0) close(fd0);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_flock_hold_is_retained(uint64_t handle, lean_obj_arg world) {
    (void)world;
    bool retained = false;
    pthread_mutex_lock(&g_flock_holds_mu);
    if (handle >= 1 && handle <= LP_FLOCK_HOLD_MAX && g_flock_holds[handle - 1].in_use) {
        retained = g_flock_holds[handle - 1].retained;
    }
    pthread_mutex_unlock(&g_flock_holds_mu);
    return lean_io_result_mk_ok(lean_box(retained ? 1 : 0));
}

/* Active lockdir holds + active compiler PGIDs so lockdir hosts (darwin / forced-lockdir)
 * durably record compiler process groups in `owner` before compiler execve(). */
#define LP_LOCKDIR_HOLD_MAX 16
#define LP_ACTIVE_PGID_MAX 64
typedef struct {
    bool in_use;
    bool retained;
    char ld0[1024];
    char ld1[1024];
    uint32_t pid;
    char start_time[128];
    char token0[128];
    char token1[128];
    char cmd[256];
} lp_lockdir_hold_slot;

static pthread_mutex_t g_lockdir_holds_mu = PTHREAD_MUTEX_INITIALIZER;
static lp_lockdir_hold_slot g_lockdir_holds[LP_LOCKDIR_HOLD_MAX];
static pid_t g_active_compiler_pgids[LP_ACTIVE_PGID_MAX];
static size_t g_active_compiler_pgids_len = 0;

static void lp_mark_active_locks_retained(void) {
    pthread_mutex_lock(&g_flock_holds_mu);
    for (int i = 0; i < LP_FLOCK_HOLD_MAX; i++) {
        if (g_flock_holds[i].in_use && g_flock_holds[i].held) {
            g_flock_holds[i].retained = true;
        }
    }
    pthread_mutex_unlock(&g_flock_holds_mu);

    pthread_mutex_lock(&g_lockdir_holds_mu);
    for (int i = 0; i < LP_LOCKDIR_HOLD_MAX; i++) {
        if (g_lockdir_holds[i].in_use) {
            g_lockdir_holds[i].retained = true;
        }
    }
    pthread_mutex_unlock(&g_lockdir_holds_mu);
}

static bool lp_lockdir_rewrite_one_owner(const char *ld, uint32_t pid, const char *start_time,
                                         const char *token, const char *cmd, const char *pgids_csv) {
    if (lp_fault_owner_publish_enabled()) return false;
    char owner_path[1152];
    char tmp_path[1200];
    int on = snprintf(owner_path, sizeof(owner_path), "%s/owner", ld);
    if (on <= 0 || (size_t)on >= sizeof(owner_path)) return false;
    struct stat st;
    if (stat(owner_path, &st) != 0) return false;
    int tn = snprintf(tmp_path, sizeof(tmp_path), "%s/.owner.pg.%u.%llu.tmp", ld,
                      (unsigned)getpid(), (unsigned long long)monotonic_ms());
    if (tn <= 0 || (size_t)tn >= sizeof(tmp_path)) return false;
    FILE *fp = fopen(tmp_path, "wb");
    if (!fp) return false;
    int wn = fprintf(fp, "pid=%u\nstart_time=%s\ntoken=%s\ncmd=%s\npgids=%s\n",
                     (unsigned)pid, start_time, token, cmd, pgids_csv);
    int ok = (wn > 0 && ferror(fp) == 0 && fflush(fp) == 0);
    if (fclose(fp) != 0) ok = 0;
    if (ok) {
        if (rename(tmp_path, owner_path) == 0) {
            return true;
        }
    }
    unlink(tmp_path);
    return false;
}

static bool lp_lockdir_sync_owner_files_locked(void) {
    char pgids_csv[1024];
    pgids_csv[0] = '\0';
    size_t pos = 0;
    for (size_t i = 0; i < g_active_compiler_pgids_len; i++) {
        int n = snprintf(pgids_csv + pos, sizeof(pgids_csv) - pos, "%s%ld",
                         (i > 0) ? "," : "", (long)g_active_compiler_pgids[i]);
        if (n <= 0 || pos + (size_t)n >= sizeof(pgids_csv)) return false;
        pos += (size_t)n;
    }
    bool all_ok = true;
    for (int i = 0; i < LP_LOCKDIR_HOLD_MAX; i++) {
        if (!g_lockdir_holds[i].in_use) continue;
        if (!lp_lockdir_rewrite_one_owner(g_lockdir_holds[i].ld0, g_lockdir_holds[i].pid,
                                          g_lockdir_holds[i].start_time, g_lockdir_holds[i].token0,
                                          g_lockdir_holds[i].cmd, pgids_csv)) {
            all_ok = false;
        }
        if (!lp_lockdir_rewrite_one_owner(g_lockdir_holds[i].ld1, g_lockdir_holds[i].pid,
                                          g_lockdir_holds[i].start_time, g_lockdir_holds[i].token1,
                                          g_lockdir_holds[i].cmd, pgids_csv)) {
            all_ok = false;
        }
    }
    return all_ok;
}

static bool lp_active_pgid_add(pid_t pgid) {
    if (pgid <= 0) return false;
    pthread_mutex_lock(&g_lockdir_holds_mu);
    bool exists = false;
    for (size_t i = 0; i < g_active_compiler_pgids_len; i++) {
        if (g_active_compiler_pgids[i] == pgid) { exists = true; break; }
    }
    bool added = false;
    if (!exists) {
        if (g_active_compiler_pgids_len >= LP_ACTIVE_PGID_MAX) {
            pthread_mutex_unlock(&g_lockdir_holds_mu);
            return false;
        }
        g_active_compiler_pgids[g_active_compiler_pgids_len++] = pgid;
        added = true;
    }
    bool synced = lp_lockdir_sync_owner_files_locked();
    if (!synced && added) {
        for (size_t i = 0; i < g_active_compiler_pgids_len; i++) {
            if (g_active_compiler_pgids[i] == pgid) {
                g_active_compiler_pgids[i] = g_active_compiler_pgids[g_active_compiler_pgids_len - 1];
                g_active_compiler_pgids_len--;
                break;
            }
        }
    }
    pthread_mutex_unlock(&g_lockdir_holds_mu);
    return synced;
}

static bool lp_active_pgid_remove(pid_t pgid) {
    if (pgid <= 0) return false;
    pthread_mutex_lock(&g_lockdir_holds_mu);
    for (size_t i = 0; i < g_active_compiler_pgids_len; i++) {
        if (g_active_compiler_pgids[i] == pgid) {
            g_active_compiler_pgids[i] = g_active_compiler_pgids[g_active_compiler_pgids_len - 1];
            g_active_compiler_pgids_len--;
            break;
        }
    }
    bool synced = lp_lockdir_sync_owner_files_locked();
    pthread_mutex_unlock(&g_lockdir_holds_mu);
    return synced;
}

LEAN_EXPORT lean_obj_res lp_lockdir_hold_register(
    b_lean_obj_arg ld0_obj, b_lean_obj_arg ld1_obj, uint32_t pid,
    b_lean_obj_arg start_obj, b_lean_obj_arg tok0_obj, b_lean_obj_arg tok1_obj,
    b_lean_obj_arg cmd_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(ld0_obj) || text_has_nul(ld1_obj) || text_has_nul(start_obj) ||
        text_has_nul(tok0_obj) || text_has_nul(tok1_obj) || text_has_nul(cmd_obj)) {
        return mk_io_err("lp_lockdir_hold_register: embedded NUL");
    }
    const char *ld0 = lean_string_cstr(ld0_obj);
    const char *ld1 = lean_string_cstr(ld1_obj);
    const char *start_s = lean_string_cstr(start_obj);
    const char *tok0 = lean_string_cstr(tok0_obj);
    const char *tok1 = lean_string_cstr(tok1_obj);
    const char *cmd = lean_string_cstr(cmd_obj);
    if (strlen(ld0) >= 1024 || strlen(ld1) >= 1024 || strlen(start_s) >= 128 ||
        strlen(tok0) >= 128 || strlen(tok1) >= 128 || strlen(cmd) >= 256) {
        return mk_io_err("lp_lockdir_hold_register: field exceeds buffer bounds");
    }
    pthread_mutex_lock(&g_lockdir_holds_mu);
    int slot = -1;
    for (int i = 0; i < LP_LOCKDIR_HOLD_MAX; i++) {
        if (!g_lockdir_holds[i].in_use) {
            lp_lockdir_hold_slot *s = &g_lockdir_holds[i];
            s->in_use = true;
            s->retained = false;
            snprintf(s->ld0, sizeof(s->ld0), "%s", ld0);
            snprintf(s->ld1, sizeof(s->ld1), "%s", ld1);
            s->pid = pid;
            snprintf(s->start_time, sizeof(s->start_time), "%s", start_s);
            snprintf(s->token0, sizeof(s->token0), "%s", tok0);
            snprintf(s->token1, sizeof(s->token1), "%s", tok1);
            snprintf(s->cmd, sizeof(s->cmd), "%s", cmd);
            slot = i;
            break;
        }
    }
    bool synced = false;
    if (slot >= 0) {
        synced = lp_lockdir_sync_owner_files_locked();
        if (!synced) {
            g_lockdir_holds[slot].in_use = false;
            g_lockdir_holds[slot].retained = false;
        }
    }
    pthread_mutex_unlock(&g_lockdir_holds_mu);
    if (slot < 0) return mk_io_err("lp_lockdir_hold_register: too many lockdir holds");
    if (!synced) return mk_io_err("lp_lockdir_hold_register: failed to publish lockdir owner files");
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(slot + 1)));
}

LEAN_EXPORT lean_obj_res lp_lockdir_hold_is_retained(uint64_t handle, lean_obj_arg world) {
    (void)world;
    bool retained = false;
    pthread_mutex_lock(&g_lockdir_holds_mu);
    if (handle >= 1 && handle <= LP_LOCKDIR_HOLD_MAX && g_lockdir_holds[handle - 1].in_use) {
        retained = g_lockdir_holds[handle - 1].retained;
    }
    pthread_mutex_unlock(&g_lockdir_holds_mu);
    return lean_io_result_mk_ok(lean_box(retained ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_lockdir_hold_unregister(uint64_t handle, lean_obj_arg world) {
    (void)world;
    pthread_mutex_lock(&g_lockdir_holds_mu);
    if (handle >= 1 && handle <= LP_LOCKDIR_HOLD_MAX && g_lockdir_holds[handle - 1].in_use) {
        if (!g_lockdir_holds[handle - 1].retained) {
            g_lockdir_holds[handle - 1].in_use = false;
        }
    }
    pthread_mutex_unlock(&g_lockdir_holds_mu);
    return lean_io_result_mk_ok(lean_box(0));
}

static pthread_mutex_t g_spawn_fd_mu = PTHREAD_MUTEX_INITIALIZER;

/* Spawn a child in its own owned process group (setpgid(0, 0)), without PR_SET_PDEATHSIG so
 * a CLI/dev-server SIGKILL leaves synchronous holders (timeout -> driver) holding the inherited
 * Linux flock FDs until their children finish. Publish PGID into active lockdir owner files before
 * sending the explicit ACK byte, capture stdout/stderr with bounded per-tick draining, and on EVERY
 * leader exit path drain the entire owned process group (TERM -> grace -> KILL -> ESRCH). */
LEAN_EXPORT lean_obj_res lp_run_cancellable_pgroup(
    b_lean_obj_arg cmd_obj,
    b_lean_obj_arg args_obj,
    b_lean_obj_arg cwd_obj,
    b_lean_obj_arg env_kv_obj,
    uint8_t inherit_env,
    uint32_t timeout_ms,
    uint32_t grace_ms,
    uint64_t cancel_token,
    lean_obj_arg world) {
    (void)world;
    if (text_has_nul(cmd_obj) || text_has_nul(cwd_obj)) {
        return mk_io_err("lp_run_cancellable_pgroup: embedded NUL in cmd/cwd");
    }
    size_t argc = lean_array_size(args_obj);
    for (size_t i = 0; i < argc; i++) {
        if (text_has_nul(lean_array_get_core(args_obj, i))) {
            return mk_io_err("lp_run_cancellable_pgroup: embedded NUL in arg");
        }
    }
    size_t envc = lean_array_size(env_kv_obj);
    for (size_t i = 0; i < envc; i++) {
        if (text_has_nul(lean_array_get_core(env_kv_obj, i))) {
            return mk_io_err("lp_run_cancellable_pgroup: embedded NUL in env");
        }
    }

    if (lp_is_cancelled_c(cancel_token)) {
        str_buf empty_out = {0};
        str_buf cancel_err = {0};
        sb_append(&cancel_err, "compile cancelled", 17);
        lean_obj_res res = lp_mk_pgroup_result(143, &empty_out, &cancel_err, true, false);
        free(cancel_err.data);
        return res;
    }

    const char *cmd = lean_string_cstr(cmd_obj);
    const char *cwd = lean_string_cstr(cwd_obj);

    char **envp = lp_build_envp(env_kv_obj, inherit_env != 0);
    if (!envp) return mk_io_err("lp_run_cancellable_pgroup: OOM building envp");

    char *exec_path = lp_resolve_exec_path(cmd, envp);
    if (!exec_path) {
        lp_free_strv(envp);
        return mk_io_err_fmt("lp_run_cancellable_pgroup: executable not found", cmd);
    }

    char **argv = (char **)calloc(argc + 2, sizeof(char *));
    if (!argv) {
        free(exec_path);
        lp_free_strv(envp);
        return mk_io_err("lp_run_cancellable_pgroup: OOM building argv");
    }
    argv[0] = strdup(cmd);
    if (!argv[0]) {
        free(argv); free(exec_path); lp_free_strv(envp);
        return mk_io_err("lp_run_cancellable_pgroup: OOM building argv[0]");
    }
    for (size_t i = 0; i < argc; i++) {
        argv[i + 1] = strdup(lean_string_cstr(lean_array_get_core(args_obj, i)));
        if (!argv[i + 1]) {
            lp_free_strv(argv); free(exec_path); lp_free_strv(envp);
            return mk_io_err("lp_run_cancellable_pgroup: OOM building argv");
        }
    }
    argv[argc + 1] = NULL;

    int out_pipe[2] = {-1, -1};
    int err_pipe[2] = {-1, -1};
    int sync_pipe[2] = {-1, -1};
    int inherit_fds[LP_FLOCK_HOLD_MAX * 2];
    size_t n_inherit = 0;
    pid_t pid = -1;
    int fork_err = 0;

    /* Serialize pipe()+FD_CLOEXEC+lock-FD snapshot+fork() so concurrent worker threads never leak
     * each other's pipe FDs while deliberately inheriting active held flock FDs into the child. */
    pthread_mutex_lock(&g_spawn_fd_mu);
    pthread_mutex_lock(&g_flock_holds_mu);
    for (int i = 0; i < LP_FLOCK_HOLD_MAX; i++) {
        if (g_flock_holds[i].in_use && g_flock_holds[i].held) {
            if (g_flock_holds[i].fd0 >= 3 && n_inherit < (LP_FLOCK_HOLD_MAX * 2)) {
                inherit_fds[n_inherit++] = g_flock_holds[i].fd0;
            }
            if (g_flock_holds[i].fd1 >= 3 && n_inherit < (LP_FLOCK_HOLD_MAX * 2)) {
                inherit_fds[n_inherit++] = g_flock_holds[i].fd1;
            }
        }
    }
    pthread_mutex_unlock(&g_flock_holds_mu);

    if (pipe(out_pipe) != 0) {
        fork_err = errno;
        pthread_mutex_unlock(&g_spawn_fd_mu);
        lp_free_strv(argv); free(exec_path); lp_free_strv(envp);
        return mk_io_err_fmt("lp_run_cancellable_pgroup pipe(out)", strerror(fork_err));
    }
    if (pipe(err_pipe) != 0) {
        fork_err = errno;
        close(out_pipe[0]); close(out_pipe[1]);
        pthread_mutex_unlock(&g_spawn_fd_mu);
        lp_free_strv(argv); free(exec_path); lp_free_strv(envp);
        return mk_io_err_fmt("lp_run_cancellable_pgroup pipe(err)", strerror(fork_err));
    }
    if (pipe(sync_pipe) != 0) {
        fork_err = errno;
        close(out_pipe[0]); close(out_pipe[1]);
        close(err_pipe[0]); close(err_pipe[1]);
        pthread_mutex_unlock(&g_spawn_fd_mu);
        lp_free_strv(argv); free(exec_path); lp_free_strv(envp);
        return mk_io_err_fmt("lp_run_cancellable_pgroup pipe(sync)", strerror(fork_err));
    }
    fcntl(out_pipe[0], F_SETFD, FD_CLOEXEC);
    fcntl(out_pipe[1], F_SETFD, FD_CLOEXEC);
    fcntl(err_pipe[0], F_SETFD, FD_CLOEXEC);
    fcntl(err_pipe[1], F_SETFD, FD_CLOEXEC);
    fcntl(sync_pipe[0], F_SETFD, FD_CLOEXEC);
    fcntl(sync_pipe[1], F_SETFD, FD_CLOEXEC);

    pid = fork();
    if (pid < 0) fork_err = errno;
    if (pid != 0) {
        pthread_mutex_unlock(&g_spawn_fd_mu);
    }
    if (pid < 0) {
        close(out_pipe[0]); close(out_pipe[1]);
        close(err_pipe[0]); close(err_pipe[1]);
        close(sync_pipe[0]); close(sync_pipe[1]);
        lp_free_strv(argv); free(exec_path); lp_free_strv(envp);
        return mk_io_err_fmt("lp_run_cancellable_pgroup fork", strerror(fork_err));
    }
    if (pid == 0) {
        /* Child: strictly async-signal-safe calls only.
         * Deliberately do NOT set PR_SET_PDEATHSIG here: if the CLI/dev server receives SIGKILL,
         * sending SIGTERM to `timeout` would kill a Python driver (e.g. emcc with close_fds=True)
         * and let `timeout` exit and release flock FDs while a TERM-ignoring child writer is still
         * running. While the CLI is alive, cancel/stop uses explicit TERM -> grace -> KILL drain. */
        if (setpgid(0, 0) != 0) _exit(125);
        signal(SIGINT, SIG_DFL);
        signal(SIGTERM, SIG_DFL);
        signal(SIGPIPE, SIG_DFL);
        /* Wait for an explicit 'G' ACK byte from parent after verified setpgid + lockdir owner
         * publication. On EOF (parent died before ACK) or read error, exit without execve(). */
        close(sync_pipe[1]);
        char sync_byte = 0;
        ssize_t srn;
        do {
            srn = read(sync_pipe[0], &sync_byte, 1);
        } while (srn < 0 && errno == EINTR);
        close(sync_pipe[0]);
        if (srn != 1 || sync_byte != 'G') {
            _exit(125);
        }
        /* Deliberately clear FD_CLOEXEC on held flock FDs in the child's fd table so surviving
         * synchronous holders (timeout, then the driver) keep the open file descriptions locked. */
        for (size_t i = 0; i < n_inherit; i++) {
            int cur_fl = fcntl(inherit_fds[i], F_GETFD);
            if (cur_fl >= 0) {
                (void)fcntl(inherit_fds[i], F_SETFD, cur_fl & ~FD_CLOEXEC);
            }
        }
        int devnull = open("/dev/null", O_RDONLY);
        if (devnull >= 0) {
            (void)dup2(devnull, STDIN_FILENO);
            if (devnull > 2) close(devnull);
        }
        (void)dup2(out_pipe[1], STDOUT_FILENO);
        (void)dup2(err_pipe[1], STDERR_FILENO);
        if (out_pipe[0] > 2) close(out_pipe[0]);
        if (out_pipe[1] > 2) close(out_pipe[1]);
        if (err_pipe[0] > 2) close(err_pipe[0]);
        if (err_pipe[1] > 2) close(err_pipe[1]);
        if (cwd && cwd[0] != '\0') {
            if (chdir(cwd) != 0) _exit(126);
        }
        execve(exec_path, argv, envp);
        _exit(127);
    }

    /* Deterministic test hook: simulate parent SIGKILL after fork() and BEFORE owner publication / ACK. */
    const char *die_before_pub = getenv("LAKEPORT_TEST_DIE_BEFORE_PUBLISH");
    if (die_before_pub && strcmp(die_before_pub, "1") == 0) {
        const char *mfile = getenv("LAKEPORT_TEST_DIE_MARKER_FILE");
        if (mfile && *mfile) {
            FILE *mfp = fopen(mfile, "wb");
            if (mfp) {
                fprintf(mfp, "%ld\n", (long)pid);
                fclose(mfp);
            }
        }
        raise(SIGKILL);
        _exit(137);
    }

    bool pgid_ok = (setpgid(pid, pid) == 0);
    if (!pgid_ok) {
        pgid_ok = (getpgid(pid) == pid);
    }
    bool pub_ok = pgid_ok && lp_active_pgid_add(pid);
    bool ack_ok = false;
    if (pub_ok) {
        char ack_byte = 'G';
        ssize_t swn;
        do {
            swn = write(sync_pipe[1], &ack_byte, 1);
        } while (swn < 0 && errno == EINTR);
        ack_ok = (swn == 1);
    }
    close(sync_pipe[0]);
    close(sync_pipe[1]);

    if (!pub_ok || !ack_ok) {
        if (pgid_ok) (void)kill(-pid, SIGKILL);
        (void)kill(pid, SIGKILL);
        int abort_st = 0;
        while (waitpid(pid, &abort_st, 0) < 0 && errno == EINTR) {}
        if (pub_ok) (void)lp_active_pgid_remove(pid);
        lp_free_strv(argv);
        free(exec_path);
        lp_free_strv(envp);
        close(out_pipe[0]); close(out_pipe[1]);
        close(err_pipe[0]); close(err_pipe[1]);
        if (!pgid_ok) return mk_io_err("lp_run_cancellable_pgroup: setpgid verification failed (child aborted before exec)");
        if (!pub_ok) return mk_io_err("lp_run_cancellable_pgroup: lockdir owner publication failed (child aborted before exec)");
        return mk_io_err("lp_run_cancellable_pgroup: failed to deliver exec ACK to child");
    }

    lp_free_strv(argv);
    free(exec_path);
    lp_free_strv(envp);
    close(out_pipe[1]);
    close(err_pipe[1]);

    int out_fd = out_pipe[0];
    int err_fd = err_pipe[0];
    int fl_out = fcntl(out_fd, F_GETFL, 0);
    if (fl_out >= 0) fcntl(out_fd, F_SETFL, fl_out | O_NONBLOCK);
    int fl_err = fcntl(err_fd, F_GETFL, 0);
    if (fl_err >= 0) fcntl(err_fd, F_SETFL, fl_err | O_NONBLOCK);

    str_buf out_sb = {0};
    str_buf err_sb = {0};
    uint64_t start_ms = monotonic_ms();
    uint64_t term_sent_ms = 0;
    uint32_t eff_grace_ms = (grace_ms == 0) ? 2000u : grace_ms;
    bool term_sent = false;
    bool killed = false;
    bool cancelled = false;
    bool timed_out = false;
    bool reaped = false;
    int status = 0;

    const size_t LP_DRAIN_PER_TICK = 65536u;

    while (!reaped) {
        bool out_full = false;
        bool err_full = false;
        lp_drain_pipe_nonblock(&out_fd, &out_sb, LP_DRAIN_PER_TICK, &out_full);
        lp_drain_pipe_nonblock(&err_fd, &err_sb, LP_DRAIN_PER_TICK, &err_full);

        uint64_t now = monotonic_ms();
        if (!cancelled && lp_is_cancelled_c(cancel_token)) {
            cancelled = true;
        }
        if (!timed_out && timeout_ms > 0 && (now - start_ms) >= (uint64_t)timeout_ms) {
            timed_out = true;
        }

        pid_t w = waitpid(pid, &status, WNOHANG);
        if (w == pid || (w < 0 && errno == ECHILD)) {
            reaped = true;
            break;
        }

        if (cancelled || timed_out) {
            if (!term_sent) {
                (void)kill(-pid, SIGTERM);
                term_sent = true;
                term_sent_ms = now;
            } else if (!killed && (now - term_sent_ms) >= (uint64_t)eff_grace_ms) {
                (void)kill(-pid, SIGKILL);
                killed = true;
            } else if (killed) {
                (void)kill(-pid, SIGKILL);
            }
        }

        /* When flooding stdout/stderr while running normally, poll(0) keeps throughput high while
         * still sampling cancellation/timeout every 64 KiB. Once cancelled/timed out, sleep briefly
         * instead of spinning on flooded pipes so grace/kill stays bounded. */
        int poll_ms = 25;
        if (!cancelled && !timed_out && (out_full || err_full)) {
            poll_ms = 0;
        }
        if (cancelled || timed_out) {
            struct timespec ts = {0, 15000000L}; /* 15ms */
            nanosleep(&ts, NULL);
        } else {
            struct pollfd pfds[2];
            nfds_t nfds = 0;
            if (out_fd >= 0) {
                pfds[nfds].fd = out_fd;
                pfds[nfds].events = POLLIN | POLLHUP | POLLERR;
                pfds[nfds].revents = 0;
                nfds++;
            }
            if (err_fd >= 0) {
                pfds[nfds].fd = err_fd;
                pfds[nfds].events = POLLIN | POLLHUP | POLLERR;
                pfds[nfds].revents = 0;
                nfds++;
            }
            if (nfds > 0) {
                (void)poll(pfds, nfds, poll_ms);
            } else {
                struct timespec ts = {0, 25000000L}; /* 25ms */
                nanosleep(&ts, NULL);
            }
        }
    }

    /* Sample cancellation/timeout once more at leader exit before closing pipes and draining group. */
    if (!cancelled && lp_is_cancelled_c(cancel_token)) cancelled = true;
    if (!timed_out && timeout_ms > 0 && (monotonic_ms() - start_ms) >= (uint64_t)timeout_ms) timed_out = true;

    /* Bounded post-reap pipe drain so a flooding residual grandchild cannot hang shutdown. */
    size_t final_drain_cap = (cancelled || timed_out) ? 65536u : (512u * 1024u);
    lp_drain_pipe_nonblock(&out_fd, &out_sb, final_drain_cap, NULL);
    lp_drain_pipe_nonblock(&err_fd, &err_sb, final_drain_cap, NULL);
    if (out_fd >= 0) { close(out_fd); out_fd = -1; }
    if (err_fd >= 0) { close(err_fd); err_fd = -1; }

    /* On EVERY leader exit path (normal 0, error, cancel, or timeout), drain the entire owned
     * process group (TERM -> grace -> KILL -> reap) until kill(-pid, 0) returns ESRCH. */
    bool group_drained = false;
    if (!lp_fault_group_drain_enabled()) {
        uint64_t drain_origin = term_sent ? term_sent_ms : monotonic_ms();
        uint64_t group_hard_deadline = drain_origin + (uint64_t)eff_grace_ms + 30000u;
        for (;;) {
            int dummy_st = 0;
            while (waitpid(-pid, &dummy_st, WNOHANG) > 0) {}
            if (kill(-pid, 0) != 0 && errno == ESRCH) {
                group_drained = true;
                break;
            }
            uint64_t now = monotonic_ms();
            if (!cancelled && lp_is_cancelled_c(cancel_token)) cancelled = true;
            if (!term_sent) {
                (void)kill(-pid, SIGTERM);
                term_sent = true;
                term_sent_ms = now;
            } else if ((now - term_sent_ms) >= (uint64_t)eff_grace_ms) {
                (void)kill(-pid, SIGKILL);
                killed = true;
            }
            if (now >= group_hard_deadline) {
                (void)kill(-pid, SIGKILL);
                while (waitpid(-pid, &dummy_st, WNOHANG) > 0) {}
                if (kill(-pid, 0) != 0 && errno == ESRCH) group_drained = true;
                break;
            }
            struct timespec ts = {0, 10000000L}; /* 10ms */
            nanosleep(&ts, NULL);
        }
    }

    if (!group_drained) {
        /* Fail closed: keep `pid` in `g_active_compiler_pgids` and mark active locks retained
         * so neither lockdirs nor flock FDs are released while writers may remain. */
        lp_mark_active_locks_retained();
        free(out_sb.data);
        free(err_sb.data);
        return mk_io_err("lp_run_cancellable_pgroup: undrained_process_group: owned process group did not drain to ESRCH; retaining compile locks");
    }

    (void)lp_active_pgid_remove(pid);

    int exit_code = 1;
    if (WIFEXITED(status)) {
        exit_code = WEXITSTATUS(status);
    } else if (WIFSIGNALED(status)) {
        exit_code = 128 + WTERMSIG(status);
    }
    if (timed_out && exit_code == 0) exit_code = 124;
    if (cancelled && exit_code == 0) exit_code = 143;

    lean_obj_res res = lp_mk_pgroup_result(exit_code, &out_sb, &err_sb, cancelled, timed_out);
    free(out_sb.data);
    free(err_sb.data);
    return res;
}

/* Process-group-isolated single-deadline flock holder for pollable wait + orphan-free cancellation. */
typedef struct {
    bool in_use;
    pid_t pid;
    int stdin_fd;
    int stdout_fd;
    char out_buf[256];
    size_t out_len;
    bool reaped;
    int exit_status;
} lp_lock_holder_slot;

#define LP_LOCK_HOLDER_MAX 64
static pthread_mutex_t g_lock_holders_mu = PTHREAD_MUTEX_INITIALIZER;
static lp_lock_holder_slot g_lock_holders[LP_LOCK_HOLDER_MAX];

static const char *LP_FLOCK_HOLDER_SH =
    "trap 'kill 0 2>/dev/null || true; exit 143' INT TERM\n"
    "FLOCK=\"$1\"; TIMEOUT=\"$2\"; L0=\"$3\"; L1=\"$4\"; WAIT_S=\"$5\"; HOLD_S=\"$6\"\n"
    "START=\"$(date +%s)\"\n"
    "DEADLINE=$((START + WAIT_S))\n"
    "exec 9>\"$L0\" || exit 1\n"
    "rc=0\n"
    "if [ \"$WAIT_S\" -le 0 ]; then\n"
    "  \"$FLOCK\" -n -E 75 9 || rc=$?\n"
    "else\n"
    "  \"$FLOCK\" -w \"$WAIT_S\" -E 75 9 || rc=$?\n"
    "fi\n"
    "if [ \"$rc\" -ne 0 ]; then\n"
    "  exec 9>&-\n"
    "  exit \"$rc\"\n"
    "fi\n"
    "NOW=\"$(date +%s)\"\n"
    "REM=$((DEADLINE - NOW))\n"
    "exec 8>\"$L1\" || { exec 9>&-; exit 1; }\n"
    "rc=0\n"
    "if [ \"$REM\" -le 0 ]; then\n"
    "  \"$FLOCK\" -n -E 75 8 || rc=$?\n"
    "else\n"
    "  \"$FLOCK\" -w \"$REM\" -E 75 8 || rc=$?\n"
    "fi\n"
    "if [ \"$rc\" -ne 0 ]; then\n"
    "  exec 8>&-\n"
    "  exec 9>&-\n"
    "  exit \"$rc\"\n"
    "fi\n"
    "printf 'LAKEPORT_LOCKS_HELD\\n'\n"
    "exec \"$TIMEOUT\" --kill-after=5 \"$HOLD_S\" /bin/sh -c 'read _lakeport_release || true'\n";

LEAN_EXPORT lean_obj_res lp_lock_holder_spawn(
    b_lean_obj_arg flock_obj, b_lean_obj_arg timeout_obj,
    b_lean_obj_arg lock0_obj, b_lean_obj_arg lock1_obj,
    uint32_t wait_sec, uint32_t hold_sec, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(flock_obj) || text_has_nul(timeout_obj) ||
        text_has_nul(lock0_obj) || text_has_nul(lock1_obj)) {
        return mk_io_err("lp_lock_holder_spawn: embedded NUL in argument");
    }
    const char *flock_bin = lean_string_cstr(flock_obj);
    const char *timeout_bin = lean_string_cstr(timeout_obj);
    const char *lock0 = lean_string_cstr(lock0_obj);
    const char *lock1 = lean_string_cstr(lock1_obj);

    int in_pipe[2] = {-1, -1};
    int out_pipe[2] = {-1, -1};
    if (pipe(in_pipe) != 0) return mk_io_err_fmt("lp_lock_holder_spawn pipe(in)", strerror(errno));
    if (pipe(out_pipe) != 0) {
        close(in_pipe[0]); close(in_pipe[1]);
        return mk_io_err_fmt("lp_lock_holder_spawn pipe(out)", strerror(errno));
    }
    fcntl(in_pipe[1], F_SETFD, FD_CLOEXEC);
    fcntl(out_pipe[0], F_SETFD, FD_CLOEXEC);
    int fl = fcntl(out_pipe[0], F_GETFL, 0);
    if (fl >= 0) fcntl(out_pipe[0], F_SETFL, fl | O_NONBLOCK);

    char wait_buf[32], hold_buf[32];
    snprintf(wait_buf, sizeof(wait_buf), "%u", (unsigned)wait_sec);
    snprintf(hold_buf, sizeof(hold_buf), "%u", (unsigned)hold_sec);

    pid_t parent_pid = getpid();
    pid_t pid = fork();
    if (pid < 0) {
        int e = errno;
        close(in_pipe[0]); close(in_pipe[1]);
        close(out_pipe[0]); close(out_pipe[1]);
        return mk_io_err_fmt("lp_lock_holder_spawn fork", strerror(e));
    }
    if (pid == 0) {
        (void)setsid();
#if defined(__linux__)
        (void)prctl(PR_SET_PDEATHSIG, SIGTERM);
        if (getppid() != parent_pid) _exit(143);
#endif
        (void)dup2(in_pipe[0], STDIN_FILENO);
        (void)dup2(out_pipe[1], STDOUT_FILENO);
        close(in_pipe[0]); close(in_pipe[1]);
        close(out_pipe[0]); close(out_pipe[1]);
        execl("/bin/sh", "sh", "-c", LP_FLOCK_HOLDER_SH, "_",
              flock_bin, timeout_bin, lock0, lock1, wait_buf, hold_buf, (char *)NULL);
        _exit(127);
    }
    close(in_pipe[0]);
    close(out_pipe[1]);

    pthread_mutex_lock(&g_lock_holders_mu);
    int slot_idx = -1;
    for (int i = 0; i < LP_LOCK_HOLDER_MAX; i++) {
        if (!g_lock_holders[i].in_use) {
            slot_idx = i;
            g_lock_holders[i].in_use = true;
            g_lock_holders[i].pid = pid;
            g_lock_holders[i].stdin_fd = in_pipe[1];
            g_lock_holders[i].stdout_fd = out_pipe[0];
            g_lock_holders[i].out_len = 0;
            g_lock_holders[i].out_buf[0] = '\0';
            g_lock_holders[i].reaped = false;
            g_lock_holders[i].exit_status = 0;
            break;
        }
    }
    pthread_mutex_unlock(&g_lock_holders_mu);
    if (slot_idx < 0) {
        (void)kill(-pid, SIGKILL);
        int st = 0;
        (void)waitpid(pid, &st, 0);
        close(in_pipe[1]);
        close(out_pipe[0]);
        return mk_io_err("lp_lock_holder_spawn: too many concurrent lock holders");
    }
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(slot_idx + 1)));
}

LEAN_EXPORT lean_obj_res lp_lock_holder_pid(uint64_t handle, lean_obj_arg world) {
    (void)world;
    uint32_t out_pid = 0;
    pthread_mutex_lock(&g_lock_holders_mu);
    if (handle >= 1 && handle <= LP_LOCK_HOLDER_MAX) {
        lp_lock_holder_slot *s = &g_lock_holders[handle - 1];
        if (s->in_use) out_pid = (uint32_t)s->pid;
    }
    pthread_mutex_unlock(&g_lock_holders_mu);
    return lean_io_result_mk_ok(lean_box_uint32(out_pid));
}

/* Returns: 0 = still waiting, 1 = LAKEPORT_LOCKS_HELD, 2 = timed out (exit 75), 3 = helper failed. */
LEAN_EXPORT lean_obj_res lp_lock_holder_poll(uint64_t handle, uint32_t poll_ms, lean_obj_arg world) {
    (void)world;
    int stdout_fd = -1;
    pid_t pid = -1;
    pthread_mutex_lock(&g_lock_holders_mu);
    if (handle < 1 || handle > LP_LOCK_HOLDER_MAX || !g_lock_holders[handle - 1].in_use) {
        pthread_mutex_unlock(&g_lock_holders_mu);
        return lean_io_result_mk_ok(lean_box(3));
    }
    stdout_fd = g_lock_holders[handle - 1].stdout_fd;
    pid = g_lock_holders[handle - 1].pid;
    pthread_mutex_unlock(&g_lock_holders_mu);

    if (stdout_fd >= 0 && poll_ms > 0) {
        struct pollfd pfd;
        pfd.fd = stdout_fd;
        pfd.events = POLLIN | POLLHUP | POLLERR;
        pfd.revents = 0;
        (void)poll(&pfd, 1, (int)poll_ms);
    }

    pthread_mutex_lock(&g_lock_holders_mu);
    if (handle < 1 || handle > LP_LOCK_HOLDER_MAX || !g_lock_holders[handle - 1].in_use) {
        pthread_mutex_unlock(&g_lock_holders_mu);
        return lean_io_result_mk_ok(lean_box(3));
    }
    lp_lock_holder_slot *s = &g_lock_holders[handle - 1];
    bool saw_eof = false;
    if (s->stdout_fd >= 0) {
        for (;;) {
            if (s->out_len + 1 >= sizeof(s->out_buf)) break;
            ssize_t r = read(s->stdout_fd, s->out_buf + s->out_len, sizeof(s->out_buf) - 1 - s->out_len);
            if (r > 0) {
                s->out_len += (size_t)r;
                s->out_buf[s->out_len] = '\0';
            } else {
                if (r == 0) saw_eof = true;
                break;
            }
        }
    }
    if (strstr(s->out_buf, "LAKEPORT_LOCKS_HELD") != NULL) {
        pthread_mutex_unlock(&g_lock_holders_mu);
        return lean_io_result_mk_ok(lean_box(1));
    }
    if (!s->reaped && pid > 0) {
        int st = 0;
        pid_t w = waitpid(pid, &st, WNOHANG);
        if (w == pid) {
            s->reaped = true;
            s->exit_status = st;
        } else if (saw_eof && w == 0) {
            pthread_mutex_unlock(&g_lock_holders_mu);
            struct timespec ts = {0, 5000000L}; /* 5ms */
            nanosleep(&ts, NULL);
            pthread_mutex_lock(&g_lock_holders_mu);
            if (handle >= 1 && handle <= LP_LOCK_HOLDER_MAX && g_lock_holders[handle - 1].in_use) {
                s = &g_lock_holders[handle - 1];
                if (!s->reaped) {
                    w = waitpid(pid, &st, WNOHANG);
                    if (w == pid) {
                        s->reaped = true;
                        s->exit_status = st;
                    }
                }
            }
        }
    }
    if (s->reaped) {
        int rc = WIFEXITED(s->exit_status) ? WEXITSTATUS(s->exit_status) : 1;
        pthread_mutex_unlock(&g_lock_holders_mu);
        return lean_io_result_mk_ok(lean_box(rc == 75 ? 2 : 3));
    }
    pthread_mutex_unlock(&g_lock_holders_mu);
    return lean_io_result_mk_ok(lean_box(0));
}

static void lp_lock_holder_cleanup_impl(uint64_t handle, bool graceful) {
    pid_t pid = -1;
    int stdin_fd = -1;
    int stdout_fd = -1;
    bool reaped = false;
    pthread_mutex_lock(&g_lock_holders_mu);
    if (handle < 1 || handle > LP_LOCK_HOLDER_MAX || !g_lock_holders[handle - 1].in_use) {
        pthread_mutex_unlock(&g_lock_holders_mu);
        return;
    }
    lp_lock_holder_slot *s = &g_lock_holders[handle - 1];
    pid = s->pid;
    stdin_fd = s->stdin_fd;
    stdout_fd = s->stdout_fd;
    reaped = s->reaped;
    s->in_use = false;
    s->pid = -1;
    s->stdin_fd = -1;
    s->stdout_fd = -1;
    s->reaped = true;
    pthread_mutex_unlock(&g_lock_holders_mu);

    if (graceful && stdin_fd >= 0) {
        const char msg[] = "release\n";
        (void)write(stdin_fd, msg, sizeof(msg) - 1);
    }
    if (stdin_fd >= 0) close(stdin_fd);
    if (stdout_fd >= 0) close(stdout_fd);

    if (!reaped && pid > 0) {
        int st = 0;
        if (graceful) {
            for (int i = 0; i < 200; i++) {
                pid_t w = waitpid(pid, &st, WNOHANG);
                if (w == pid || (w < 0 && errno == ECHILD)) {
                    reaped = true;
                    break;
                }
                struct timespec ts = {0, 10000000L}; /* 10ms */
                nanosleep(&ts, NULL);
            }
        }
        if (!reaped) {
            (void)kill(-pid, SIGTERM);
            for (int i = 0; i < 10; i++) {
                pid_t w = waitpid(pid, &st, WNOHANG);
                if (w == pid || (w < 0 && errno == ECHILD)) {
                    reaped = true;
                    break;
                }
                struct timespec ts = {0, 10000000L}; /* 10ms */
                nanosleep(&ts, NULL);
            }
        }
        if (!reaped) {
            (void)kill(-pid, SIGKILL);
            for (;;) {
                pid_t w = waitpid(pid, &st, 0);
                if (w == pid || (w < 0 && errno != EINTR)) break;
            }
        }
        /* Ensure no lingering member of the process group survives. */
        (void)kill(-pid, SIGKILL);
    }
}

LEAN_EXPORT lean_obj_res lp_lock_holder_release(uint64_t handle, lean_obj_arg world) {
    (void)world;
    lp_lock_holder_cleanup_impl(handle, true);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_lock_holder_kill(uint64_t handle, lean_obj_arg world) {
    (void)world;
    lp_lock_holder_cleanup_impl(handle, false);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_http_request_raw(b_lean_obj_arg host_obj, uint32_t port,
                                             b_lean_obj_arg method_obj, b_lean_obj_arg path_obj,
                                             b_lean_obj_arg extra_hdrs_obj, b_lean_obj_arg body_obj,
                                             uint32_t timeout_ms, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(host_obj) || text_has_nul(method_obj) || text_has_nul(path_obj) || text_has_nul(extra_hdrs_obj)) {
        return mk_io_err("lp_http_request_raw: embedded NUL in path/control text");
    }
    if (port > 65535u) return mk_io_err("httpRequest: port must be in 0..65535");
    const char *host = lean_string_cstr(host_obj);
    const char *method = lean_string_cstr(method_obj);
    const char *path = lean_string_cstr(path_obj);
    const char *extra_hdrs = lean_string_cstr(extra_hdrs_obj);
    const char *body = lean_string_cstr(body_obj);
    size_t body_len = lean_string_size(body_obj) > 0 ? (lean_string_size(body_obj) - 1) : 0;

    if (strcmp(host, "10.77.0.1") == 0 || strcmp(host, "ovh-host") == 0 || strcmp(host, "baremetal") == 0) {
        return mk_io_err("httpRequest: bare-metal host access is forbidden by project policy");
    }
    const char *ip_str = (strcmp(host, "localhost") == 0 || strcmp(host, "0.0.0.0") == 0) ? "127.0.0.1" : host;

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    if (inet_pton(AF_INET, ip_str, &addr.sin_addr) != 1) {
        return mk_io_err_fmt("httpRequest invalid IPv4 host", host);
    }

    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return mk_io_err("httpRequest socket() failed");
    int fl = fcntl(fd, F_GETFL, 0);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);

    uint64_t deadline = monotonic_ms() + (timeout_ms > 0 ? timeout_ms : 5000);
    int cr = connect(fd, (struct sockaddr *)&addr, sizeof(addr));
    if (cr < 0 && errno != EINPROGRESS) {
        int e = errno;
        close(fd);
        return mk_io_err_fmt("httpRequest connect failed", strerror(e));
    }
    if (cr < 0) {
        uint64_t now = monotonic_ms();
        int wait_ms = (now >= deadline) ? 0 : (int)(deadline - now);
        struct pollfd pfd = { .fd = fd, .events = POLLOUT, .revents = 0 };
        int pr = poll(&pfd, 1, wait_ms);
        if (pr <= 0) {
            close(fd);
            return mk_io_err("httpRequest connect timed out");
        }
        int so_err = 0;
        socklen_t slen = sizeof(so_err);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &so_err, &slen) != 0 || so_err != 0) {
            close(fd);
            return mk_io_err_fmt("httpRequest connect failed", strerror(so_err ? so_err : ECONNREFUSED));
        }
    }

    str_buf req = {0};
    sb_append(&req, method, strlen(method));
    sb_append(&req, " ", 1);
    sb_append(&req, *path ? path : "/", *path ? strlen(path) : 1);
    sb_append(&req, " HTTP/1.1\r\nHost: ", 17);
    sb_append(&req, host, strlen(host));
    char numbers[160];
    int nn = snprintf(numbers, sizeof(numbers), ":%u\r\nContent-Length: %zu\r\nConnection: close\r\n", port, body_len);
    sb_append(&req, numbers, (size_t)nn);
    if (extra_hdrs && *extra_hdrs) {
        sb_append(&req, extra_hdrs, strlen(extra_hdrs));
        size_t el = strlen(extra_hdrs);
        if (el < 2 || extra_hdrs[el - 2] != '\r' || extra_hdrs[el - 1] != '\n') {
            sb_append(&req, "\r\n", 2);
        }
    }
    sb_append(&req, "\r\n", 2);
    if (body_len > 0) sb_append(&req, body, body_len);

    if (req.failed) { free(req.data); close(fd); return mk_io_err("HTTP request allocation failed"); }
    size_t sent = 0;
    while (sent < req.len) {
        uint64_t now = monotonic_ms();
        if (now >= deadline) {
            free(req.data);
            close(fd);
            return mk_io_err("httpRequest send timed out");
        }
        struct pollfd pfd = { .fd = fd, .events = POLLOUT, .revents = 0 };
        int pr = poll(&pfd, 1, (int)(deadline - now));
        if (pr <= 0) {
            if (pr < 0 && errno == EINTR) continue;
            free(req.data);
            close(fd);
            return mk_io_err("httpRequest send poll failed");
        }
        ssize_t wn = send(fd, req.data + sent, req.len - sent, MSG_NOSIGNAL);
        if (wn < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
            free(req.data);
            close(fd);
            return mk_io_err("httpRequest send failed");
        }
        sent += (size_t)wn;
    }
    free(req.data);

    str_buf resp = {0};
    bool have_hdr = false;
    size_t hdr_end = 0;
    bool has_cl = false;
    size_t cl_val = 0;

    while (1) {
        uint64_t now = monotonic_ms();
        if (now >= deadline) {
            free(resp.data);
            close(fd);
            return mk_io_err("httpRequest recv timed out");
        }
        struct pollfd pfd = { .fd = fd, .events = POLLIN, .revents = 0 };
        int pr = poll(&pfd, 1, (int)(deadline - now));
        if (pr < 0) {
            if (errno == EINTR) continue;
            free(resp.data);
            close(fd);
            return mk_io_err("httpRequest recv poll failed");
        }
        if (pr == 0) {
            free(resp.data);
            close(fd);
            return mk_io_err("httpRequest recv timed out");
        }
        char chunk[8192];
        ssize_t rn = recv(fd, chunk, sizeof(chunk), 0);
        if (rn < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
            free(resp.data);
            close(fd);
            return mk_io_err("httpRequest recv failed");
        }
        if (rn == 0) break;
        sb_append(&resp, chunk, (size_t)rn);
        if (resp.failed) { free(resp.data); close(fd); return mk_io_err("HTTP response allocation failed"); }
        if (!have_hdr && resp.data) {
            char *sep = strstr(resp.data, "\r\n\r\n");
            if (sep) {
                have_hdr = true;
                hdr_end = (size_t)(sep - resp.data);
                if (!http_content_length(resp.data, hdr_end, 16u * 1024u * 1024u, &has_cl, &cl_val)) {
                    free(resp.data); close(fd); return mk_io_err("httpRequest unsupported or malformed response framing");
                }
            }
        }
        if (resp.len > 16u * 1024u * 1024u) { free(resp.data); close(fd); return mk_io_err("HTTP response exceeds 16 MiB"); }
        if (have_hdr && ((!strcmp(method, "HEAD")) || (has_cl && resp.len >= hdr_end + 4 + cl_val))) {
            break;
        }
    }
    close(fd);

    if (!have_hdr || !resp.data) {
        free(resp.data);
        return mk_io_err("httpRequest incomplete HTTP response");
    }

    int status_code = 0;
    if (hdr_end < 12 || (memcmp(resp.data, "HTTP/1.1 ", 9) && memcmp(resp.data, "HTTP/1.0 ", 9)) ||
        resp.data[9] < '1' || resp.data[9] > '5' ||
        !isdigit((unsigned char)resp.data[10]) || !isdigit((unsigned char)resp.data[11]) ||
        (resp.data[12] != ' ' && resp.data[12] != '\r')) {
        free(resp.data);
        return mk_io_err("httpRequest malformed HTTP status line");
    }
    status_code = (resp.data[9]-'0')*100 + (resp.data[10]-'0')*10 + resp.data[11]-'0';
    const char *line_end = strstr(resp.data, "\r\n");
    const char *hdr_start = (line_end && (size_t)(line_end - resp.data) < hdr_end) ? (line_end + 2) : (resp.data + hdr_end);
    size_t hdr_len = (hdr_start <= resp.data + hdr_end) ? (size_t)((resp.data + hdr_end) - hdr_start) : 0;
    const char *rbody = resp.data + hdr_end + 4;
    size_t rbody_len = (resp.len >= hdr_end + 4) ? (resp.len - (hdr_end + 4)) : 0;
    if (has_cl && rbody_len < cl_val && strcmp(method, "HEAD") && status_code != 204 && status_code != 304) {
        free(resp.data); return mk_io_err("httpRequest incomplete response body");
    }
    if (!strcmp(method, "HEAD") || status_code == 204 || status_code == 304) rbody_len = 0;
    else if (has_cl && rbody_len > cl_val) rbody_len = cl_val;

    str_buf out = {0};
    char spfx[64];
    int sn = snprintf(spfx, sizeof(spfx), "{\"status\":%d,\"headers\":", status_code);
    sb_append(&out, spfx, (size_t)sn);
    sb_append_json_str(&out, hdr_start, hdr_len);
    sb_append(&out, ",\"body\":", 8);
    sb_append_json_str(&out, rbody, rbody_len);
    sb_append(&out, "}", 1);
    free(resp.data);

    if (out.failed) { free(out.data); return mk_io_err("HTTP JSON allocation failed"); }
    lean_obj_res res_str = lean_mk_string_from_bytes(out.data ? out.data : "{}", out.len);
    free(out.data);
    return lean_io_result_mk_ok(res_str);
}

LEAN_EXPORT lean_obj_res lp_http_serve(b_lean_obj_arg root_dir_obj, b_lean_obj_arg host_obj,
                                       uint32_t port, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(root_dir_obj) || text_has_nul(host_obj)) {
        return mk_io_err("lp_http_serve: embedded NUL in path/control text");
    }
    if (port > 65535u) return mk_io_err("httpServe: port must be in 0..65535");
    /* Serve statically until SIGINT/SIGTERM without HMR */
    signal(SIGPIPE, SIG_IGN);
    g_lp_stop_server = 0;
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = lp_sig_handler;
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGTERM, &sa, NULL);

    const char *root_dir = lean_string_cstr(root_dir_obj);
    const char *host_str = lean_string_cstr(host_obj);
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) return mk_io_err("httpServe socket() failed");
    int one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    if (!host_str || !*host_str || strcmp(host_str, "0.0.0.0") == 0) {
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
    } else if (inet_pton(AF_INET, host_str, &addr.sin_addr) != 1) {
        close(lfd);
        return mk_io_err_fmt("httpServe invalid IPv4 address", host_str);
    }
    if (bind(lfd, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(lfd, 64) != 0) {
        close(lfd);
        return mk_io_err("httpServe bind/listen failed");
    }
    int fl = fcntl(lfd, F_GETFL, 0);
    if (fl >= 0) fcntl(lfd, F_SETFL, fl | O_NONBLOCK);
    struct sockaddr_in bound_addr;
    socklen_t blen = sizeof(bound_addr);
    uint16_t actual_port = (uint16_t)port;
    if (getsockname(lfd, (struct sockaddr *)&bound_addr, &blen) == 0) {
        actual_port = ntohs(bound_addr.sin_port);
    }
    printf("lakeport serve: http://%s:%u/ -> %s\n",
           (host_str && *host_str) ? host_str : "0.0.0.0",
           (unsigned)actual_port, root_dir);
    fflush(stdout);

    int dummy_sse[1];
    size_t n_sse = 0;
    while (!g_lp_stop_server) {
        struct pollfd pfd = { .fd = lfd, .events = POLLIN, .revents = 0 };
        int pr = poll(&pfd, 1, 500);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (pfd.revents & POLLIN) {
            while (1) {
                int cfd = accept(lfd, NULL, NULL);
                if (cfd < 0) break;
                handle_http_client(cfd, root_dir, false, dummy_sse, &n_sse, NULL, NULL, NULL);
            }
        }
    }
    close(lfd);
    return lean_io_result_mk_ok(lean_box(0));
}

#else /* _WIN32 */

static void lp_wsa_init(void) {
    static bool inited = false;
    if (!inited) {
        WSADATA wsa;
        if (WSAStartup(MAKEWORD(2, 2), &wsa) == 0) inited = true;
    }
}

LEAN_EXPORT lean_obj_res lp_pid_alive(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) return lean_io_result_mk_ok(lean_box(0));
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
    if (!h) {
        bool alive = (GetLastError() == ERROR_ACCESS_DENIED);
        return lean_io_result_mk_ok(lean_box(alive ? 1 : 0));
    }
    DWORD code = 0;
    bool alive = GetExitCodeProcess(h, &code) && (code == STILL_ACTIVE);
    CloseHandle(h);
    return lean_io_result_mk_ok(lean_box(alive ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_getpid(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box_uint32((uint32_t)GetCurrentProcessId()));
}

LEAN_EXPORT lean_obj_res lp_pid_status(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) return lean_io_result_mk_ok(lean_box(0));
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
    if (!h) {
        DWORD err = GetLastError();
        if (err == ERROR_INVALID_PARAMETER) return lean_io_result_mk_ok(lean_box(0));
        return lean_io_result_mk_ok(lean_box(2));
    }
    DWORD code = 0;
    uint8_t status = (GetExitCodeProcess(h, &code) && code == STILL_ACTIVE) ? 1 : 0;
    CloseHandle(h);
    return lean_io_result_mk_ok(lean_box(status));
}

LEAN_EXPORT lean_obj_res lp_proc_start_time(uint32_t pid, lean_obj_arg world) {
    (void)world;
    if (pid == 0) return lean_io_result_mk_ok(lean_mk_string("DEAD"));
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
    if (!h) {
        if (GetLastError() == ERROR_INVALID_PARAMETER) return lean_io_result_mk_ok(lean_mk_string("DEAD"));
        return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
    }
    FILETIME ct, et, kt, ut;
    DWORD code = 0;
    if (!GetExitCodeProcess(h, &code) || code != STILL_ACTIVE) {
        CloseHandle(h);
        return lean_io_result_mk_ok(lean_mk_string("DEAD"));
    }
    if (!GetProcessTimes(h, &ct, &et, &kt, &ut)) {
        CloseHandle(h);
        return lean_io_result_mk_ok(lean_mk_string("UNKNOWN"));
    }
    CloseHandle(h);
    uint64_t ticks = ((uint64_t)ct.dwHighDateTime << 32) | (uint64_t)ct.dwLowDateTime;
    char out[96];
    snprintf(out, sizeof(out), "OK:%llu", (unsigned long long)ticks);
    return lean_io_result_mk_ok(lean_mk_string(out));
}

LEAN_EXPORT lean_obj_res lp_proc_cmdline(uint32_t pid, lean_obj_arg world) {
    (void)pid; (void)world;
    return lean_io_result_mk_ok(lean_mk_string(""));
}

LEAN_EXPORT lean_obj_res lp_flock_holder_info(b_lean_obj_arg path_obj, lean_obj_arg world) {
    (void)path_obj; (void)world;
    return lean_io_result_mk_ok(lean_mk_string(""));
}

LEAN_EXPORT lean_obj_res lp_dev_stop_requested(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

static volatile LONG g_lp_win_compile_cancel = 0;

LEAN_EXPORT lean_obj_res lp_compile_cancel_request(lean_obj_arg world) {
    (void)world;
    InterlockedExchange(&g_lp_win_compile_cancel, 1);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_compile_cancel_clear(lean_obj_arg world) {
    (void)world;
    InterlockedExchange(&g_lp_win_compile_cancel, 0);
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_compile_cancel_requested(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box(InterlockedCompareExchange(&g_lp_win_compile_cancel, 0, 0) != 0 ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_new(lean_obj_arg world) {
    (void)world;
    return lean_io_result_mk_ok(lean_box_uint64(0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_cancel(uint64_t token, lean_obj_arg world) {
    (void)token; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_is_cancelled(uint64_t token, lean_obj_arg world) {
    (void)token; (void)world;
    return lean_io_result_mk_ok(lean_box(InterlockedCompareExchange(&g_lp_win_compile_cancel, 0, 0) != 0 ? 1 : 0));
}

LEAN_EXPORT lean_obj_res lp_cancel_token_free(uint64_t token, lean_obj_arg world) {
    (void)token; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_run_cancellable_pgroup(
    b_lean_obj_arg cmd_obj, b_lean_obj_arg args_obj, b_lean_obj_arg cwd_obj,
    b_lean_obj_arg env_kv_obj, uint8_t inherit_env, uint32_t timeout_ms,
    uint32_t grace_ms, uint64_t cancel_token, lean_obj_arg world) {
    (void)cmd_obj; (void)args_obj; (void)cwd_obj; (void)env_kv_obj;
    (void)inherit_env; (void)timeout_ms; (void)grace_ms; (void)cancel_token; (void)world;
    return mk_io_err("lp_run_cancellable_pgroup: POSIX process-group runner unsupported on Windows");
}

LEAN_EXPORT lean_obj_res lp_pgid_status(uint32_t pgid, lean_obj_arg world) {
    (void)pgid; (void)world;
    return lean_io_result_mk_ok(lean_box(2));
}

LEAN_EXPORT lean_obj_res lp_flock_open_pair(b_lean_obj_arg l0, b_lean_obj_arg l1, lean_obj_arg world) {
    (void)l0; (void)l1; (void)world;
    return mk_io_err("lp_flock_open_pair: flock unsupported on Windows (use lockdir)");
}

LEAN_EXPORT lean_obj_res lp_flock_try_lock(uint64_t handle, uint8_t which, lean_obj_arg world) {
    (void)handle; (void)which; (void)world;
    return lean_io_result_mk_ok(lean_box(2));
}

LEAN_EXPORT lean_obj_res lp_flock_close_pair(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_lockdir_hold_register(
    b_lean_obj_arg ld0, b_lean_obj_arg ld1, uint32_t pid,
    b_lean_obj_arg st, b_lean_obj_arg t0, b_lean_obj_arg t1,
    b_lean_obj_arg cmd, lean_obj_arg world) {
    (void)ld0; (void)ld1; (void)pid; (void)st; (void)t0; (void)t1; (void)cmd; (void)world;
    return lean_io_result_mk_ok(lean_box_uint64(0));
}

LEAN_EXPORT lean_obj_res lp_lockdir_hold_unregister(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_flock_hold_is_retained(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_lockdir_hold_is_retained(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_test_set_lock_faults(uint8_t fail_publish, uint8_t fail_drain, lean_obj_arg world) {
    (void)fail_publish; (void)fail_drain; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_lock_holder_spawn(
    b_lean_obj_arg flock_obj, b_lean_obj_arg timeout_obj,
    b_lean_obj_arg lock0_obj, b_lean_obj_arg lock1_obj,
    uint32_t wait_sec, uint32_t hold_sec, lean_obj_arg world) {
    (void)flock_obj; (void)timeout_obj; (void)lock0_obj; (void)lock1_obj;
    (void)wait_sec; (void)hold_sec; (void)world;
    return mk_io_err("lp_lock_holder_spawn: flock holder unsupported on Windows (use lockdir)");
}

LEAN_EXPORT lean_obj_res lp_lock_holder_pid(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box_uint32(0));
}

LEAN_EXPORT lean_obj_res lp_lock_holder_poll(uint64_t handle, uint32_t poll_ms, lean_obj_arg world) {
    (void)handle; (void)poll_ms; (void)world;
    return lean_io_result_mk_ok(lean_box(3));
}

LEAN_EXPORT lean_obj_res lp_lock_holder_release(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_lock_holder_kill(uint64_t handle, lean_obj_arg world) {
    (void)handle; (void)world;
    return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res lp_hmr_dev_serve(b_lean_obj_arg root_dir_obj, b_lean_obj_arg host_obj,
                                          uint32_t port, uint8_t enable_hmr, uint32_t poll_ms,
                                          b_lean_obj_arg ready_port_file_obj,
                                          lean_obj_arg on_poll, lean_obj_arg world) {
    (void)root_dir_obj; (void)host_obj; (void)port; (void)enable_hmr;
    (void)poll_ms; (void)ready_port_file_obj; (void)world;
    if (on_poll) lean_dec(on_poll);
    return mk_io_err("lp_hmr_dev_serve: Windows dev server requires POSIX socket loop; use WSL2 or Node static preview");
}

LEAN_EXPORT lean_obj_res lp_dev_serve_ext(b_lean_obj_arg root_dir_obj, b_lean_obj_arg host_obj,
                                          uint32_t port, uint8_t enable_hmr, uint8_t enable_mcp,
                                          uint32_t poll_ms, b_lean_obj_arg ready_port_file_obj,
                                          lean_obj_arg on_bound, lean_obj_arg on_poll,
                                          lean_obj_arg on_http, lean_obj_arg world) {
    (void)root_dir_obj; (void)host_obj; (void)port; (void)enable_hmr; (void)enable_mcp;
    (void)poll_ms; (void)ready_port_file_obj; (void)world;
    if (on_bound) lean_dec(on_bound);
    if (on_poll) lean_dec(on_poll);
    if (on_http) lean_dec(on_http);
    return mk_io_err("lp_dev_serve_ext: Windows dev server requires POSIX socket loop; use WSL2 or Node static preview");
}

LEAN_EXPORT lean_obj_res lp_http_request_raw(b_lean_obj_arg host_obj, uint32_t port,
                                             b_lean_obj_arg method_obj, b_lean_obj_arg path_obj,
                                             b_lean_obj_arg extra_hdrs_obj, b_lean_obj_arg body_obj,
                                             uint32_t timeout_ms, lean_obj_arg world) {
    (void)world;
    lp_wsa_init();
    if (text_has_nul(host_obj) || text_has_nul(method_obj) || text_has_nul(path_obj) || text_has_nul(extra_hdrs_obj)) {
        return mk_io_err("lp_http_request_raw: embedded NUL in path/control text");
    }
    if (port > 65535u) return mk_io_err("httpRequest: port must be in 0..65535");
    const char *host = lean_string_cstr(host_obj);
    const char *method = lean_string_cstr(method_obj);
    const char *path = lean_string_cstr(path_obj);
    const char *extra_hdrs = lean_string_cstr(extra_hdrs_obj);
    const char *body = lean_string_cstr(body_obj);
    size_t body_len = lean_string_size(body_obj) > 0 ? (lean_string_size(body_obj) - 1) : 0;
    const char *ip_str = (strcmp(host, "localhost") == 0 || strcmp(host, "0.0.0.0") == 0) ? "127.0.0.1" : host;

    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return mk_io_err("httpRequest Winsock socket() failed");
    DWORD tv = (DWORD)(timeout_ms > 0 ? timeout_ms : 5000u);
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, (const char *)&tv, sizeof(tv));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, (const char *)&tv, sizeof(tv));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    if (inet_pton(AF_INET, ip_str, &addr.sin_addr) != 1) {
        closesocket(s);
        return mk_io_err_fmt("httpRequest invalid IPv4 host", host);
    }
    if (connect(s, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        closesocket(s);
        return mk_io_err("httpRequest connect() failed");
    }

    size_t req_cap = strlen(method) + strlen(path) + strlen(host) + strlen(extra_hdrs) + body_len + 256;
    char *req = (char *)malloc(req_cap);
    if (!req) { closesocket(s); return mk_io_err("httpRequest OOM"); }
    int hn = snprintf(req, req_cap,
                      "%s %s HTTP/1.1\r\nHost: %s:%u\r\nConnection: close\r\nContent-Length: %zu\r\n%s\r\n",
                      method, path, ip_str, (unsigned)port, body_len, extra_hdrs);
    if (body_len > 0) memcpy(req + hn, body, body_len);
    size_t total = (size_t)hn + body_len;
    size_t sent = 0;
    while (sent < total) {
        int n = send(s, req + sent, (int)(total - sent), 0);
        if (n <= 0) { free(req); closesocket(s); return mk_io_err("httpRequest send() failed"); }
        sent += (size_t)n;
    }
    free(req);

    size_t cap = 8192, len = 0;
    char *resp = (char *)malloc(cap);
    if (!resp) { closesocket(s); return mk_io_err("httpRequest OOM"); }
    for (;;) {
        if (len + 4096 >= cap) {
            if (cap >= 16 * 1024 * 1024) { free(resp); closesocket(s); return mk_io_err("httpRequest response too large"); }
            cap *= 2;
            char *nr = (char *)realloc(resp, cap);
            if (!nr) { free(resp); closesocket(s); return mk_io_err("httpRequest OOM"); }
            resp = nr;
        }
        int r = recv(s, resp + len, 4096, 0);
        if (r <= 0) break;
        len += (size_t)r;
    }
    closesocket(s);
    resp[len] = '\0';

    int status = 0;
    const char *sp = strchr(resp, ' ');
    if (sp) status = atoi(sp + 1);
    const char *sep = strstr(resp, "\r\n\r\n");
    const char *hdr_s = resp;
    size_t hdr_l = sep ? (size_t)(sep - resp) : len;
    const char *bdy_s = sep ? sep + 4 : "";
    size_t bdy_l = sep ? (len - (size_t)((sep + 4) - resp)) : 0;

    size_t jcap = (hdr_l + bdy_l) * 2 + 128;
    char *jbuf = (char *)malloc(jcap);
    if (!jbuf) { free(resp); return mk_io_err("httpRequest OOM"); }
    size_t pos = (size_t)snprintf(jbuf, jcap, "{\"status\":%d,\"headers\":\"", status);
    for (size_t i = 0; i < hdr_l && pos + 8 < jcap; i++) {
        unsigned char c = (unsigned char)hdr_s[i];
        if (c == '"' || c == '\\') { jbuf[pos++] = '\\'; jbuf[pos++] = (char)c; }
        else if (c == '\r') { jbuf[pos++] = '\\'; jbuf[pos++] = 'r'; }
        else if (c == '\n') { jbuf[pos++] = '\\'; jbuf[pos++] = 'n'; }
        else if (c >= 0x20) { jbuf[pos++] = (char)c; }
    }
    pos += (size_t)snprintf(jbuf + pos, jcap - pos, "\",\"body\":\"");
    for (size_t i = 0; i < bdy_l && pos + 8 < jcap; i++) {
        unsigned char c = (unsigned char)bdy_s[i];
        if (c == '"' || c == '\\') { jbuf[pos++] = '\\'; jbuf[pos++] = (char)c; }
        else if (c == '\r') { jbuf[pos++] = '\\'; jbuf[pos++] = 'r'; }
        else if (c == '\n') { jbuf[pos++] = '\\'; jbuf[pos++] = 'n'; }
        else if (c == '\t') { jbuf[pos++] = '\\'; jbuf[pos++] = 't'; }
        else if (c >= 0x20) { jbuf[pos++] = (char)c; }
    }
    pos += (size_t)snprintf(jbuf + pos, jcap - pos, "\"}");
    lean_obj_res out = lean_io_result_mk_ok(lean_mk_string(jbuf));
    free(jbuf);
    free(resp);
    return out;
}

LEAN_EXPORT lean_obj_res lp_http_serve(b_lean_obj_arg root_dir_obj, b_lean_obj_arg host_obj,
                                       uint32_t port, lean_obj_arg world) {
    (void)root_dir_obj; (void)host_obj; (void)port; (void)world;
    return mk_io_err("lp_http_serve: Windows static server requires POSIX socket loop");
}

#endif /* _WIN32 */

/* Deterministic level-9 gzip compression (mtime=0, no embedded filename), matching `gzip -n -9`. */
LEAN_EXPORT lean_obj_res lp_gzip_file(b_lean_obj_arg src_obj, b_lean_obj_arg dst_obj, lean_obj_arg world) {
    (void)world;
    if (text_has_nul(src_obj) || text_has_nul(dst_obj)) {
        return mk_io_err("lp_gzip_file: embedded NUL in path");
    }
    const char *src_path = lean_string_cstr(src_obj);
    const char *dst_path = lean_string_cstr(dst_obj);
    FILE *fin = fopen(src_path, "rb");
    if (!fin) return mk_io_err_fmt("lp_gzip_file: cannot open source", src_path);
    FILE *fout = fopen(dst_path, "wb");
    if (!fout) {
        fclose(fin);
        return mk_io_err_fmt("lp_gzip_file: cannot open destination", dst_path);
    }

    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    int zrc = deflateInit2(&zs, Z_BEST_COMPRESSION, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY);
    if (zrc != Z_OK) {
        fclose(fin);
        fclose(fout);
        return mk_io_err("lp_gzip_file: deflateInit2 failed");
    }
    gz_header hdr;
    memset(&hdr, 0, sizeof(hdr));
    hdr.os = 3; /* Unix, deterministic header */
    deflateSetHeader(&zs, &hdr);

    const size_t CHUNK = 65536;
    uint8_t *in_buf = (uint8_t *)malloc(CHUNK);
    uint8_t *out_buf = (uint8_t *)malloc(CHUNK);
    if (!in_buf || !out_buf) {
        free(in_buf); free(out_buf);
        deflateEnd(&zs);
        fclose(fin); fclose(fout);
        return mk_io_err("lp_gzip_file: out of memory");
    }

    int flush = Z_NO_FLUSH;
    bool ok = true;
    do {
        size_t nread = fread(in_buf, 1, CHUNK, fin);
        if (ferror(fin)) { ok = false; break; }
        flush = feof(fin) ? Z_FINISH : Z_NO_FLUSH;
        zs.avail_in = (uInt)nread;
        zs.next_in = in_buf;
        do {
            zs.avail_out = (uInt)CHUNK;
            zs.next_out = out_buf;
            zrc = deflate(&zs, flush);
            if (zrc == Z_STREAM_ERROR) { ok = false; break; }
            size_t have = CHUNK - (size_t)zs.avail_out;
            if (have > 0 && fwrite(out_buf, 1, have, fout) != have) {
                ok = false; break;
            }
        } while (zs.avail_out == 0);
    } while (ok && flush != Z_FINISH);

    deflateEnd(&zs);
    free(in_buf);
    free(out_buf);
    int c1 = fclose(fin);
    int c2 = fclose(fout);
    if (!ok || c1 != 0 || c2 != 0) {
        remove(dst_path);
        return mk_io_err_fmt("lp_gzip_file: compression failed", dst_path);
    }
    return lean_io_result_mk_ok(lean_box(0));
}

