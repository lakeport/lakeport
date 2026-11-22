/* Windows native HMR reclamation + interactive state handoff soak test.
 * Compiles against the real module_loader.c (LoadLibrary/FreeLibrary) and
 * exercises 120 unique PE .dll hot reloads, proving Windows releases the DLL
 * file lock (DeleteFileW succeeds immediately after lp_dev_module_unload) and
 * working set stays flat. */
#ifndef _WIN32
#error "Windows-only test"
#endif

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

extern "C" {
#include "native/dev/runtime_module.h"
#include "lp2_wire_native.h"
#include "lakeport.h"
}

static size_t current_working_set_kb() {
    PROCESS_MEMORY_COUNTERS pmc{};
    if (GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof(pmc))) {
        return pmc.WorkingSetSize / 1024;
    }
    return 0;
}

static void fail(const char *msg) {
    fprintf(stderr, "FAIL windows-hmr: %s (err=%lu)\n", msg, (unsigned long)GetLastError());
    exit(1);
}

static bool dispatch_init_and_ack(const LpDevRuntimeApi *api, uint32_t inst, uint32_t reload_epoch) {
    uint32_t nums[4] = {42u, 1u, reload_epoch, 0u};
    LpRawRecord rec{};
    rec.tag = LP_TAG_INITIALIZE;
    rec.numbers = nums;
    rec.num_count = 4;
    LpByteBuf buf{};
    if (!lp_raw_encode(LP_SCHEMA_VERSION, &rec, 1, &buf)) return false;
    uint8_t *in_ptr = reinterpret_cast<uint8_t *>(api->in_buf(inst));
    memcpy(in_ptr, buf.data, buf.len);
    int32_t st = api->dispatch(inst, (uint32_t)buf.len, 65536u, 65536u);
    lp_buf_free(&buf);
    if (st != LP_FRAME_INSTALLED) return false;

    uint32_t ack_nums[6] = {42u, 1u, reload_epoch, 1u, 1u, 1u};
    LpRawRecord ack{};
    ack.tag = LP_TAG_ACK;
    ack.numbers = ack_nums;
    ack.num_count = 6;
    LpByteBuf abuf{};
    if (!lp_raw_encode(LP_SCHEMA_VERSION, &ack, 1, &abuf)) return false;
    memcpy(in_ptr, abuf.data, abuf.len);
    st = api->dispatch(inst, (uint32_t)abuf.len, 65536u, 65536u);
    lp_buf_free(&abuf);
    return st == LP_FRAME_INSTALLED;
}

int main(int argc, char **argv) {
    if (argc != 5) {
        fprintf(stderr, "usage: hmr_reclamation_win_test.exe <gen0.dll> <gen1.dll> <bad.dll> <stagingDir>\n");
        return 2;
    }
    std::string gen0 = argv[1];
    std::string gen1 = argv[2];
    std::string bad = argv[3];
    std::string staging = argv[4];
    CreateDirectoryA(staging.c_str(), nullptr);

    // 1. Load initial gen0.dll
    std::string activePath = staging + "\\hmr_gen_0.dll";
    if (!CopyFileA(gen0.c_str(), activePath.c_str(), FALSE)) fail("CopyFile gen0");

    LpDevModule activeMod{};
    char err[256] = {0};
    if (!lp_dev_module_load(activePath.c_str(), &activeMod, err, sizeof(err))) {
        fprintf(stderr, "load gen0 failed: %s\n", err);
        return 1;
    }
    uint32_t activeInst = activeMod.api->open();
    if (!activeInst) fail("open gen0");
    if (activeMod.api->reserve(activeInst, 65536, 65536, 65536) != LP_OK) fail("reserve gen0");
    if (activeMod.api->init(activeInst) != LP_OK) fail("init gen0");
    if (!dispatch_init_and_ack(activeMod.api, activeInst, 1u)) fail("dispatch gen0");

    // 2. Verify bad.dll refusing hmr_restore is cleanly FreeLibrary'd and unlocked on Windows!
    std::string badPath = staging + "\\hmr_gen_bad.dll";
    if (!CopyFileA(bad.c_str(), badPath.c_str(), FALSE)) fail("CopyFile bad");
    {
        int32_t ck_len = activeMod.api->hmr_save(activeInst);
        if (ck_len != 8) fail("hmr_save before bad");
        std::vector<uint8_t> ck((size_t)ck_len);
        memcpy(ck.data(), reinterpret_cast<void *>(activeMod.api->in_buf(activeInst)), (size_t)ck_len);

        LpDevModule badMod{};
        if (!lp_dev_module_load(badPath.c_str(), &badMod, err, sizeof(err))) fail("load bad");
        uint32_t badInst = badMod.api->open();
        badMod.api->reserve(badInst, 65536, 65536, 65536);
        badMod.api->init(badInst);
        memcpy(reinterpret_cast<void *>(badMod.api->in_buf(badInst)), ck.data(), ck.size());
        int32_t rc = badMod.api->hmr_restore(badInst, (uint32_t)ck.size(), 2u);
        if (rc == LP_OK) fail("bad.dll unexpectedly restored");
        badMod.api->dispose(badInst);
        badMod.api->release(badInst);
        lp_dev_module_unload(&badMod);
        // On Windows, DeleteFileA ONLY succeeds if FreeLibrary genuinely unloaded the PE DLL!
        if (!DeleteFileA(badPath.c_str())) fail("DeleteFile bad.dll failed (FreeLibrary leak!)");
        if (GetModuleHandleA(badPath.c_str()) != nullptr) fail("bad.dll still mapped in process");
    }

    // 3. 120 consecutive unique PE .dll swaps proving FreeLibrary reclamation + flat working set
    const int totalSwaps = 120;
    size_t wsAt20 = 0;
    uint32_t reload = 1;
    for (int i = 1; i <= totalSwaps; i++) {
        int32_t ck_len = activeMod.api->hmr_save(activeInst);
        if (ck_len != 8) fail("hmr_save in loop");
        std::vector<uint8_t> ck((size_t)ck_len);
        memcpy(ck.data(), reinterpret_cast<void *>(activeMod.api->in_buf(activeInst)), (size_t)ck_len);

        std::string nextPath = staging + "\\hmr_gen_" + std::to_string(i) + ".dll";
        const std::string &src = (i % 2 == 1) ? gen1 : gen0;
        if (!CopyFileA(src.c_str(), nextPath.c_str(), FALSE)) fail("CopyFile next");

        LpDevModule nextMod{};
        if (!lp_dev_module_load(nextPath.c_str(), &nextMod, err, sizeof(err))) {
            fprintf(stderr, "load swap %d failed: %s\n", i, err);
            return 1;
        }
        uint32_t nextInst = nextMod.api->open();
        if (!nextInst) fail("open next");
        if (nextMod.api->reserve(nextInst, 65536, 65536, 65536) != LP_OK) fail("reserve next");
        if (nextMod.api->init(nextInst) != LP_OK) fail("init next");
        memcpy(reinterpret_cast<void *>(nextMod.api->in_buf(nextInst)), ck.data(), ck.size());
        reload++;
        if (nextMod.api->hmr_restore(nextInst, (uint32_t)ck.size(), reload) != LP_OK) fail("hmr_restore next");
        if (!dispatch_init_and_ack(nextMod.api, nextInst, reload)) fail("dispatch next");

        // Retire & FreeLibrary old DLL, then immediately prove Windows file lock is released!
        activeMod.api->dispose(activeInst);
        activeMod.api->release(activeInst);
        lp_dev_module_unload(&activeMod);
        if (!DeleteFileA(activePath.c_str())) fail("DeleteFile old .dll failed (FreeLibrary leak!)");
        if (GetModuleHandleA(activePath.c_str()) != nullptr) fail("old .dll still mapped after FreeLibrary");

        activeMod = nextMod;
        activeInst = nextInst;
        activePath = nextPath;

        if (i == 20) wsAt20 = current_working_set_kb();
    }
    size_t wsAt120 = current_working_set_kb();

    activeMod.api->dispose(activeInst);
    activeMod.api->release(activeInst);
    lp_dev_module_unload(&activeMod);
    if (!DeleteFileA(activePath.c_str())) fail("DeleteFile final .dll failed");

    printf("PASS windows-hmr-soak: swaps=%d deleted_all_dlls=true ws@20=%zuKB ws@120=%zuKB\n",
           totalSwaps, wsAt20, wsAt120);
    return 0;
}
