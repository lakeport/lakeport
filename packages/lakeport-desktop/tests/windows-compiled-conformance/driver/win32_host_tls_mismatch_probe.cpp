/*
 * Negative Acceptance Probe: Host EXE Slot-0 TLS Layout / Reserve Offset Mismatch
 *
 * Intentionally places a 2048-byte __declspec(thread) buffer in the host EXE BEFORE
 * including lakeport_windows_host.cpp so lpw_dev_tls_slot0_reserve lands at offset
 * >= 0x800 (> g_dev_host_tls_max_reserve_offset == 0x40). Verifies that
 * lpw_dev_load_module_checked() fails closed BEFORE LoadLibraryExW is ever called.
 */
#ifndef _WIN32
#error "Windows-only probe"
#endif

static __declspec(thread) unsigned char g_intentional_host_tls_shift[2048];
static volatile unsigned char g_intentional_host_tls_sink;

#define LAKEPORT_HOST_NO_MAIN 1
#define LAKEPORT_HOST_NO_BUILTIN_RUNTIME 1
#define LP_NATIVE_DEV 1
#define LAKEPORT_MSVC_STL_RUNTIME 1

#include "lakeport_windows_host.cpp"

#include <cstdio>
#include <cstring>

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: win32_host_tls_mismatch_probe.exe <gen1.lpdev.dll>\n");
        return 2;
    }
    g_intentional_host_tls_shift[0] = 0x5Au;
    g_intentional_host_tls_shift[2047] = 0xA5u;
    g_intentional_host_tls_sink = g_intentional_host_tls_shift[0];

    void **tls_arr = (void **)__readgsqword(0x58);
    size_t reserve_off = (size_t)(&lpw_dev_tls_slot0_reserve[0] - (const unsigned char *)tls_arr[0]);
    fprintf(stdout, "INFO [NEG_HOST_TLS] observed lpw_dev_tls_slot0_reserve offset=0x%zx (max=0x%zx)\n",
            reserve_off, g_dev_host_tls_max_reserve_offset);
    fflush(stdout);

    if (reserve_off <= g_dev_host_tls_max_reserve_offset) {
        fprintf(stderr, "FAIL [NEG_HOST_TLS] probe did not shift reserve offset beyond 0x%zx\n",
                g_dev_host_tls_max_reserve_offset);
        return 1;
    }

    char err[512] = {};
    LpDevModule mod = {};
    bool loaded = lpw_dev_load_module_checked(argv[1], &mod, err, sizeof(err));
    if (loaded) {
        fprintf(stderr, "FAIL [NEG_HOST_TLS] expected refusal on host TLS offset mismatch, but module loaded!\n");
        lp_dev_module_unload(&mod);
        return 1;
    }
    if (strstr(err, "offset mismatch") == nullptr) {
        fprintf(stderr, "FAIL [NEG_HOST_TLS] unexpected error string: %s\n", err);
        return 1;
    }
    if (GetModuleHandleA(argv[1]) != nullptr) {
        fprintf(stderr, "FAIL [NEG_HOST_TLS] candidate DLL was mapped despite host TLS mismatch refusal!\n");
        return 1;
    }
    fprintf(stdout, "PASS [NEG_HOST_TLS] host EXE slot-0 TLS offset mismatch (0x%zx) refused before LoadLibraryExW: %s\n",
            reserve_off, err);
    fflush(stdout);
    return 0;
}
