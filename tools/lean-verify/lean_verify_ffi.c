#define _POSIX_C_SOURCE 200809L

#include <lean/lean.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

/* ============================================================================
 * FIPS 180-4 SHA-256 (self-contained, streaming, zero external dependencies)
 * ============================================================================ */

typedef struct {
    uint32_t state[8];
    uint64_t bitcount;
    uint8_t buffer[64];
    size_t buflen;
} lv_sha256_ctx;

static const uint32_t lv_sha256_k[64] = {
    0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u,
    0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
    0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
    0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
    0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu,
    0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
    0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,
    0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
    0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
    0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
    0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u,
    0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
    0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u,
    0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
    0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
    0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
};

static inline uint32_t lv_rotr32(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32u - n));
}

static void lv_sha256_transform(uint32_t state[8], const uint8_t block[64]) {
    uint32_t w[64];
    for (size_t i = 0; i < 16; i++) {
        w[i] = ((uint32_t)block[i * 4 + 0] << 24) |
               ((uint32_t)block[i * 4 + 1] << 16) |
               ((uint32_t)block[i * 4 + 2] << 8)  |
               ((uint32_t)block[i * 4 + 3]);
    }
    for (size_t i = 16; i < 64; i++) {
        uint32_t s0 = lv_rotr32(w[i - 15], 7) ^ lv_rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = lv_rotr32(w[i - 2], 17) ^ lv_rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }

    uint32_t a = state[0];
    uint32_t b = state[1];
    uint32_t c = state[2];
    uint32_t d = state[3];
    uint32_t e = state[4];
    uint32_t f = state[5];
    uint32_t g = state[6];
    uint32_t h = state[7];

    for (size_t i = 0; i < 64; i++) {
        uint32_t s1 = lv_rotr32(e, 6) ^ lv_rotr32(e, 11) ^ lv_rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t temp1 = h + s1 + ch + lv_sha256_k[i] + w[i];
        uint32_t s0 = lv_rotr32(a, 2) ^ lv_rotr32(a, 13) ^ lv_rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t temp2 = s0 + maj;

        h = g;
        g = f;
        f = e;
        e = d + temp1;
        d = c;
        c = b;
        b = a;
        a = temp1 + temp2;
    }

    state[0] += a;
    state[1] += b;
    state[2] += c;
    state[3] += d;
    state[4] += e;
    state[5] += f;
    state[6] += g;
    state[7] += h;
}

static void lv_sha256_init(lv_sha256_ctx *ctx) {
    ctx->state[0] = 0x6a09e667u;
    ctx->state[1] = 0xbb67ae85u;
    ctx->state[2] = 0x3c6ef372u;
    ctx->state[3] = 0xa54ff53au;
    ctx->state[4] = 0x510e527fu;
    ctx->state[5] = 0x9b05688cu;
    ctx->state[6] = 0x1f83d9abu;
    ctx->state[7] = 0x5be0cd19u;
    ctx->bitcount = 0;
    ctx->buflen = 0;
}

static void lv_sha256_update(lv_sha256_ctx *ctx, const uint8_t *data, size_t len) {
    ctx->bitcount += (uint64_t)len * 8u;
    size_t offset = 0;

    if (ctx->buflen > 0) {
        size_t need = 64u - ctx->buflen;
        if (len < need) {
            memcpy(ctx->buffer + ctx->buflen, data, len);
            ctx->buflen += len;
            return;
        }
        memcpy(ctx->buffer + ctx->buflen, data, need);
        lv_sha256_transform(ctx->state, ctx->buffer);
        ctx->buflen = 0;
        offset += need;
    }

    while (offset + 64u <= len) {
        lv_sha256_transform(ctx->state, data + offset);
        offset += 64u;
    }

    if (offset < len) {
        ctx->buflen = len - offset;
        memcpy(ctx->buffer, data + offset, ctx->buflen);
    }
}

static void lv_sha256_final_hex(lv_sha256_ctx *ctx, char hex_out[65]) {
    ctx->buffer[ctx->buflen++] = 0x80u;
    if (ctx->buflen > 56u) {
        while (ctx->buflen < 64u) {
            ctx->buffer[ctx->buflen++] = 0x00u;
        }
        lv_sha256_transform(ctx->state, ctx->buffer);
        ctx->buflen = 0;
    }
    while (ctx->buflen < 56u) {
        ctx->buffer[ctx->buflen++] = 0x00u;
    }
    for (int i = 7; i >= 0; i--) {
        ctx->buffer[56 + (7 - i)] = (uint8_t)((ctx->bitcount >> (i * 8)) & 0xffu);
    }
    lv_sha256_transform(ctx->state, ctx->buffer);

    static const char hex_digits[] = "0123456789abcdef";
    for (size_t i = 0; i < 8; i++) {
        uint32_t word = ctx->state[i];
        for (int b = 3; b >= 0; b--) {
            uint8_t byte = (uint8_t)((word >> (b * 8)) & 0xffu);
            size_t pos = (i * 4 + (size_t)(3 - b)) * 2;
            hex_out[pos]     = hex_digits[(byte >> 4) & 0x0fu];
            hex_out[pos + 1] = hex_digits[byte & 0x0fu];
        }
    }
    hex_out[64] = '\0';
}

static lean_obj_res lv_mk_user_err(const char *prefix, const char *detail, int errnum) {
    char buf[1024];
    if (errnum != 0) {
        snprintf(buf, sizeof(buf), "%s: %s (%s)", prefix, detail, strerror(errnum));
    } else {
        snprintf(buf, sizeof(buf), "%s: %s", prefix, detail);
    }
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(buf)));
}

/* Pure ByteArray -> 64-char lowercase hex SHA-256 String */
LEAN_EXPORT lean_obj_res lv_sha256_bytes(b_lean_obj_arg b) {
    lv_sha256_ctx ctx;
    lv_sha256_init(&ctx);
    const uint8_t *ptr = lean_sarray_cptr((lean_object *)b);
    size_t len = lean_sarray_size(b);
    if (len > 0) {
        lv_sha256_update(&ctx, ptr, len);
    }
    char hex[65];
    lv_sha256_final_hex(&ctx, hex);
    return lean_mk_string_from_bytes(hex, 64);
}

/* Streaming file SHA-256 -> IO String formatted as "<bytes>:<64-hex-sha256>" */
LEAN_EXPORT lean_obj_res lv_sha256_file(b_lean_obj_arg path) {
    const char *cpath = lean_string_cstr(path);
    int fd = open(cpath, O_RDONLY);
    if (fd < 0) {
        return lv_mk_user_err("lv_sha256_file open failed", cpath, errno);
    }

    struct stat st;
    if (fstat(fd, &st) != 0) {
        int err = errno;
        close(fd);
        return lv_mk_user_err("lv_sha256_file fstat failed", cpath, err);
    }
    if (!S_ISREG(st.st_mode)) {
        close(fd);
        return lv_mk_user_err("lv_sha256_file not a regular file", cpath, 0);
    }

    lv_sha256_ctx ctx;
    lv_sha256_init(&ctx);
    uint8_t buf[65536];
    uint64_t total_bytes = 0;

    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            int err = errno;
            close(fd);
            return lv_mk_user_err("lv_sha256_file read failed", cpath, err);
        }
        if (n == 0) {
            break;
        }
        lv_sha256_update(&ctx, buf, (size_t)n);
        total_bytes += (uint64_t)n;
    }
    close(fd);

    char hex[65];
    lv_sha256_final_hex(&ctx, hex);
    char out[104];
    int written = snprintf(out, sizeof(out), "%" PRIu64 ":%s", total_bytes, hex);
    if (written < 0 || (size_t)written >= sizeof(out)) {
        return lv_mk_user_err("lv_sha256_file format overflow", cpath, 0);
    }
    return lean_io_result_mk_ok(lean_mk_string_from_bytes(out, (size_t)written));
}

/* Process ID -> IO UInt32 */
LEAN_EXPORT lean_obj_res lv_getpid(void) {
    uint32_t pid = (uint32_t)getpid();
    return lean_io_result_mk_ok(lean_box_uint32(pid));
}

/* Monotonic clock in milliseconds -> IO UInt64 */
LEAN_EXPORT lean_obj_res lv_monotonic_ms(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return lv_mk_user_err("lv_monotonic_ms", "clock_gettime failed", errno);
    }
    uint64_t ms = (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
    return lean_io_result_mk_ok(lean_box_uint64(ms));
}

/* Symlink-safe lstat kind -> IO UInt8:
 * 0 = missing (ENOENT)
 * 1 = regular file
 * 2 = directory
 * 3 = symlink
 * 4 = other
 */
LEAN_EXPORT lean_obj_res lv_lstat_kind(b_lean_obj_arg path) {
    const char *cpath = lean_string_cstr(path);
    struct stat st;
    if (lstat(cpath, &st) != 0) {
        if (errno == ENOENT) {
            return lean_io_result_mk_ok(lean_box(0));
        }
        return lv_mk_user_err("lv_lstat_kind failed", cpath, errno);
    }
    uint8_t kind = 4;
    if (S_ISREG(st.st_mode)) {
        kind = 1;
    } else if (S_ISDIR(st.st_mode)) {
        kind = 2;
    } else if (S_ISLNK(st.st_mode)) {
        kind = 3;
    }
    return lean_io_result_mk_ok(lean_box((size_t)kind));
}

/* Directory entry names (excluding "." and "..") -> IO (Array String) */
LEAN_EXPORT lean_obj_res lv_list_dir(b_lean_obj_arg path) {
    const char *cpath = lean_string_cstr(path);
    DIR *dir = opendir(cpath);
    if (!dir) {
        return lv_mk_user_err("lv_list_dir opendir failed", cpath, errno);
    }

    lean_object *arr = lean_mk_empty_array();
    for (;;) {
        errno = 0;
        struct dirent *ent = readdir(dir);
        if (!ent) {
            if (errno != 0) {
                int err = errno;
                closedir(dir);
                lean_dec(arr);
                return lv_mk_user_err("lv_list_dir readdir failed", cpath, err);
            }
            break;
        }
        if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
            continue;
        }
        arr = lean_array_push(arr, lean_mk_string(ent->d_name));
    }
    closedir(dir);
    return lean_io_result_mk_ok(arr);
}

/* Unlink a single file/symlink -> IO Unit */
LEAN_EXPORT lean_obj_res lv_unlink_file(b_lean_obj_arg path) {
    const char *cpath = lean_string_cstr(path);
    if (unlink(cpath) != 0 && errno != ENOENT) {
        return lv_mk_user_err("lv_unlink_file failed", cpath, errno);
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static int lv_rm_rf_internal(const char *cpath) {
    struct stat st;
    if (lstat(cpath, &st) != 0) {
        if (errno == ENOENT) {
            return 0;
        }
        return -1;
    }
    if (!S_ISDIR(st.st_mode)) {
        if (unlink(cpath) != 0 && errno != ENOENT) {
            return -1;
        }
        return 0;
    }

    DIR *dir = opendir(cpath);
    if (!dir) {
        if (errno == ENOENT) {
            return 0;
        }
        return -1;
    }

    size_t base_len = strlen(cpath);
    struct dirent *ent;
    while ((ent = readdir(dir)) != NULL) {
        if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
            continue;
        }
        size_t name_len = strlen(ent->d_name);
        size_t child_cap = base_len + 1 + name_len + 1;
        char *child = (char *)malloc(child_cap);
        if (!child) {
            closedir(dir);
            errno = ENOMEM;
            return -1;
        }
        snprintf(child, child_cap, "%s/%s", cpath, ent->d_name);
        int rc = lv_rm_rf_internal(child);
        int saved_err = errno;
        free(child);
        if (rc != 0) {
            closedir(dir);
            errno = saved_err;
            return -1;
        }
    }
    closedir(dir);

    if (rmdir(cpath) != 0 && errno != ENOENT) {
        return -1;
    }
    return 0;
}

/* Symlink-safe recursive directory removal -> IO Unit */
LEAN_EXPORT lean_obj_res lv_rmdir_recursive(b_lean_obj_arg path) {
    const char *cpath = lean_string_cstr(path);
    if (lv_rm_rf_internal(cpath) != 0) {
        return lv_mk_user_err("lv_rmdir_recursive failed", cpath, errno);
    }
    return lean_io_result_mk_ok(lean_box(0));
}

/* Atomic file write via temporary file + POSIX rename -> IO Unit */
LEAN_EXPORT lean_obj_res lv_atomic_write(b_lean_obj_arg tmp_path, b_lean_obj_arg final_path, b_lean_obj_arg content) {
    const char *ctmp = lean_string_cstr(tmp_path);
    const char *cfinal = lean_string_cstr(final_path);
    const uint8_t *data = lean_sarray_cptr((lean_object *)content);
    size_t total = lean_sarray_size(content);

    int fd = open(ctmp, O_WRONLY | O_CREAT | O_TRUNC, 0664);
    if (fd < 0) {
        return lv_mk_user_err("lv_atomic_write open failed", ctmp, errno);
    }

    size_t written = 0;
    while (written < total) {
        ssize_t n = write(fd, data + written, total - written);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            int err = errno;
            close(fd);
            unlink(ctmp);
            return lv_mk_user_err("lv_atomic_write write failed", ctmp, err);
        }
        written += (size_t)n;
    }

    if (close(fd) != 0) {
        int err = errno;
        unlink(ctmp);
        return lv_mk_user_err("lv_atomic_write close failed", ctmp, err);
    }

    if (rename(ctmp, cfinal) != 0) {
        int err = errno;
        unlink(ctmp);
        return lv_mk_user_err("lv_atomic_write rename failed", cfinal, err);
    }

    return lean_io_result_mk_ok(lean_box(0));
}
