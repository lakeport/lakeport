/* Semantic/UI-thread transaction. Superseded and rejected HMR modules are
 * reclaimed via lp_dev_module_unload (FreeLibrary) after their runtime handle
 * is disposed/released.
 *
 * Windows PE/TLS & Runtime Contract (verified from pinned Lean 4.35.0 disassembly):
 * - Static libleanrt.a uses local-exec TLS (gs:[58h][0], 83 sites, zero _tls_index
 *   references) AND nonzero relocated .tls$ pointers (_ZL18__mi_thread_locals ->
 *   &mi_thread_locals_empty, lean_g_tls+8 -> &_mi_theap_empty) whose zero-fill
 *   causes an unconditional NULL dereference in _ZL27mi_thread_local_get_regulary,
 *   while static libc++.a imports FlsAlloc without FlsFree and permanently pins
 *   DLLs after FreeLibrary.
 * - Therefore, compiled-Lean Windows .lpdev.dll modules MUST link against the
 *   pinned Lean 4.35.0 official shared runtime (bin/libInit_shared.dll via
 *   lib/lean/libInit_shared.dll.a), which uses proper Windows DLL _tls_index
 *   indexing (85/85 TLS sites, zero local-exec) and allows .lpdev.dll generations
 *   to contain zero local-exec TLS, zero FlsAlloc, and genuine FreeLibrary unload.
 * - Before LoadLibraryExW is ever called, dev_hmr.inc inspects the candidate PE64
 *   image on disk and fails closed on: malformed/oversized TLS, nonzero TLS raw
 *   template bytes, base relocations inside .tls, unsupported dynamic TLS
 *   callbacks/constructors, local-exec gs:[58h][0] machine code, unapproved or
 *   unfingerprinted runtime DLL imports, or host slot-0 layout mismatch.
 * - All 23 LpDevRuntimeApi calls are proxied synchronously from the single UI
 *   owner thread to a per-generation heap-allocated worker thread with checked
 *   SetEvent, bounded WaitForMultipleObjects(done_ev, thread), non-reentrancy
 *   guards, zero TerminateThread, and canonicalized address+path pin accounting. */
#include <intrin.h>

#ifndef LPW_DEV_MAX_PINNED_GENERATIONS
#define LPW_DEV_MAX_PINNED_GENERATIONS 16u
#endif
#ifndef LPW_DEV_MAX_DLL_BYTES
#define LPW_DEV_MAX_DLL_BYTES (32u * 1024u * 1024u)
#endif
#ifndef LPW_DEV_MAX_DLL_TLS_BYTES
#define LPW_DEV_MAX_DLL_TLS_BYTES 4096u
#endif
#ifndef LPW_DEV_WORKER_CALL_TIMEOUT_MS
#define LPW_DEV_WORKER_CALL_TIMEOUT_MS 15000u
#endif
#ifndef LPW_DEV_WORKER_STOP_TIMEOUT_MS
#define LPW_DEV_WORKER_STOP_TIMEOUT_MS 5000u
#endif
#ifndef LPW_DEV_PINNED_INIT_SHARED_SHA256
#define LPW_DEV_PINNED_INIT_SHARED_SHA256 "da779e21c05a2dc4518eb03e62b7319cc03e813a5abe9aa56607b8f974f8c6b7"
#endif

static __declspec(thread) unsigned char lpw_dev_tls_slot0_reserve[LPW_DEV_MAX_DLL_TLS_BYTES];
static volatile unsigned char lpw_dev_tls_slot0_sink;

static DWORD g_dev_worker_call_timeout_ms = LPW_DEV_WORKER_CALL_TIMEOUT_MS;
static DWORD g_dev_worker_stop_timeout_ms = LPW_DEV_WORKER_STOP_TIMEOUT_MS;
static size_t g_dev_host_tls_max_reserve_offset = 0x40u;
static char g_dev_expected_init_shared_sha256[65] = LPW_DEV_PINNED_INIT_SHARED_SHA256;

enum LpDevWorkerOp {
 LP_DEV_OP_STOP = 0,
 LP_DEV_OP_OPEN,
 LP_DEV_OP_RESERVE,
 LP_DEV_OP_RELEASE,
 LP_DEV_OP_GLUE_ABI,
 LP_DEV_OP_WIRE_SCHEMA,
 LP_DEV_OP_PTR_BYTES,
 LP_DEV_OP_IN_CAP,
 LP_DEV_OP_PUBLIC_CAP,
 LP_DEV_OP_HELD_CAP,
 LP_DEV_OP_IN_BUF,
 LP_DEV_OP_LIFECYCLE,
 LP_DEV_OP_INIT,
 LP_DEV_OP_DISPOSE,
 LP_DEV_OP_DISPATCH,
 LP_DEV_OP_CALL_TOKEN,
 LP_DEV_OP_PUBLIC_LEN,
 LP_DEV_OP_HELD_LEN,
 LP_DEV_OP_PUBLIC_BUF,
 LP_DEV_OP_HELD_BUF,
 LP_DEV_OP_HMR_SAVE,
 LP_DEV_OP_HMR_RESTORE,
 LP_DEV_OP_OUTPUT_STATUS,
 LP_DEV_OP_MIN_PUBLIC_CAP
};

struct LpDevWorker {
 LpDevModule module;
 const void *api_addr;
 wchar_t *wide_path;
 wchar_t *module_file_path;
 HANDLE thread;
 HANDLE req_ev;
 HANDLE done_ev;
 DWORD owner_thread_id;
 DWORD worker_thread_id;
 volatile LONG in_call;
 LpDevWorkerOp op;
 uint32_t a0, a1, a2, a3;
 uint32_t r_u32;
 int32_t r_i32;
 uintptr_t r_uptr;
 bool active;
 bool faulted;
 DWORD last_wait_result;
 uint32_t rejected_wrong_thread_calls;
 uint32_t rejected_reentrant_calls;
};

static LpDevWorker *g_dev_workers[2] = {nullptr, nullptr};
static int dev_active_slot = -1;
static LpDevModule dev_active_module;
static bool dev_active_module_loaded;
static uint64_t dev_active_module_bytes;
static size_t dev_unloaded_module_count;
static size_t dev_pinned_module_count;

/* ---------- Self-contained SHA-256 & PE64/TLS/Host-Layout admission guards ---------- */

static bool lpw_dev_sha256_bytes(const uint8_t *bytes, size_t size, char out[65]) {
 if (!out || size > ULONG_MAX) return false;
 BCRYPT_ALG_HANDLE alg = nullptr;
 BCRYPT_HASH_HANDLE hash = nullptr;
 DWORD obj_size = 0, got = 0;
 uint8_t digest[32] = {};
 uint8_t *obj = nullptr;
 bool ok = BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) >= 0;
 if (ok) ok = BCryptGetProperty(alg, BCRYPT_OBJECT_LENGTH, (PUCHAR)&obj_size, sizeof(obj_size), &got, 0) >= 0;
 if (ok) { obj = (uint8_t *)malloc(obj_size); ok = (obj != nullptr); }
 if (ok) ok = BCryptCreateHash(alg, &hash, obj, obj_size, nullptr, 0, 0) >= 0;
 if (ok && size > 0) ok = BCryptHashData(hash, (PUCHAR)bytes, (ULONG)size, 0) >= 0;
 if (ok) ok = BCryptFinishHash(hash, digest, sizeof(digest), 0) >= 0;
 if (hash) BCryptDestroyHash(hash);
 free(obj);
 if (alg) BCryptCloseAlgorithmProvider(alg, 0);
 if (!ok) return false;
 static const char hex[] = "0123456789abcdef";
 for (size_t i = 0; i < 32; i++) {
  out[i * 2] = hex[digest[i] >> 4];
  out[i * 2 + 1] = hex[digest[i] & 0xFu];
 }
 out[64] = '\0';
 return true;
}

static bool lpw_dev_read_file_wide(const wchar_t *wpath, size_t max_bytes, uint8_t **out_bytes, size_t *out_len) {
 if (!wpath || !out_bytes || !out_len) return false;
 *out_bytes = nullptr;
 *out_len = 0;
 HANDLE h = CreateFileW(wpath, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
 if (h == INVALID_HANDLE_VALUE) return false;
 LARGE_INTEGER sz = {};
 if (!GetFileSizeEx(h, &sz) || sz.QuadPart <= 0 || (uint64_t)sz.QuadPart > (uint64_t)max_bytes) {
  CloseHandle(h);
  return false;
 }
 size_t total = (size_t)sz.QuadPart;
 uint8_t *buf = (uint8_t *)malloc(total);
 if (!buf) { CloseHandle(h); return false; }
 size_t off = 0;
 while (off < total) {
  DWORD want = (total - off > 0x1000000u) ? 0x1000000u : (DWORD)(total - off);
  DWORD got = 0;
  if (!ReadFile(h, buf + off, want, &got, nullptr) || got == 0) {
   free(buf);
   CloseHandle(h);
   return false;
  }
  off += got;
 }
 CloseHandle(h);
 *out_bytes = buf;
 *out_len = total;
 return true;
}

static bool lpw_pe_rva_to_off(const IMAGE_SECTION_HEADER *secs, uint16_t nsec, uint32_t rva, size_t file_len, size_t *out_off) {
 for (uint16_t i = 0; i < nsec; i++) {
  uint32_t va = secs[i].VirtualAddress;
  uint32_t span = secs[i].Misc.VirtualSize > secs[i].SizeOfRawData ? secs[i].Misc.VirtualSize : secs[i].SizeOfRawData;
  if (rva >= va && (rva - va) < span) {
   uint32_t delta = rva - va;
   if (delta >= secs[i].SizeOfRawData) return false;
   size_t foff = (size_t)secs[i].PointerToRawData + (size_t)delta;
   if (foff >= file_len) return false;
   *out_off = foff;
   return true;
  }
 }
 return false;
}

static bool lpw_ascii_ieq(const char *a, const char *b) {
 if (!a || !b) return false;
 while (*a && *b) {
  int ca = (*a >= 'A' && *a <= 'Z') ? (*a + 32) : *a;
  int cb = (*b >= 'A' && *b <= 'Z') ? (*b + 32) : *b;
  if (ca != cb) return false;
  a++; b++;
 }
 return *a == '\0' && *b == '\0';
}

static bool lpw_ascii_istarts_with(const char *s, const char *prefix) {
 if (!s || !prefix) return false;
 while (*prefix) {
  if (!*s) return false;
  int ca = (*s >= 'A' && *s <= 'Z') ? (*s + 32) : *s;
  int cb = (*prefix >= 'A' && *prefix <= 'Z') ? (*prefix + 32) : *prefix;
  if (ca != cb) return false;
  s++; prefix++;
 }
 return true;
}

static bool lpw_dev_is_allowed_system_import(const char *dll_name) {
 if (!dll_name || !*dll_name) return false;
 if (lpw_ascii_istarts_with(dll_name, "api-ms-win-") || lpw_ascii_istarts_with(dll_name, "ext-ms-win-")) {
  return true;
 }
 static const char *const kAllowed[] = {
  "kernel32.dll", "user32.dll", "advapi32.dll", "ws2_32.dll", "ole32.dll", "oleaut32.dll",
  "shell32.dll", "gdi32.dll", "bcrypt.dll", "psapi.dll", "dbghelp.dll", "iphlpapi.dll",
  "userenv.dll", "icu.dll", "ucrtbase.dll", "msvcrt.dll", "ntdll.dll",
  "vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll", "msvcp140_1.dll", "msvcp140_2.dll"
 };
 for (size_t i = 0; i < sizeof(kAllowed) / sizeof(kAllowed[0]); i++) {
  if (lpw_ascii_ieq(dll_name, kAllowed[i])) return true;
 }
 return false;
}

static size_t lpw_dev_scan_local_exec_tls_in_pe(const uint8_t *buf, size_t len, const IMAGE_SECTION_HEADER *secs, uint16_t nsec, size_t *out_gs58_total) {
 size_t total_gs58 = 0;
 size_t local_exec = 0;
 for (uint16_t si = 0; si < nsec; si++) {
  if ((secs[si].Characteristics & IMAGE_SCN_MEM_EXECUTE) == 0) continue;
  size_t off = secs[si].PointerToRawData;
  size_t raw = secs[si].SizeOfRawData;
  if (off >= len || raw == 0) continue;
  if (off + raw > len) raw = len - off;
  const uint8_t *code = buf + off;
  for (size_t i = 0; i + 12 <= raw; i++) {
   /* x64: 65 [48|4C] 8B modrm(mod=00,rm=100) 25 58 00 00 00  => mov r64, qword ptr gs:[58h] */
   if (code[i] == 0x65 && (code[i + 1] == 0x48 || code[i + 1] == 0x4C) &&
       code[i + 2] == 0x8B && (code[i + 3] & 0xC7u) == 0x04u &&
       code[i + 4] == 0x25 && code[i + 5] == 0x58 && code[i + 6] == 0x00 &&
       code[i + 7] == 0x00 && code[i + 8] == 0x00) {
    total_gs58++;
    uint8_t b0 = code[i + 9];
    uint8_t b1 = code[i + 10];
    uint8_t b2 = code[i + 11];
    /* Unindexed slot-0 load: mov r64, [r64] (no SIB scale*index, disp=0) */
    if ((b0 == 0x48 || b0 == 0x49 || b0 == 0x4C || b0 == 0x4D) && b1 == 0x8B) {
     uint8_t mod = (uint8_t)(b2 & 0xC0u);
     uint8_t rm = (uint8_t)(b2 & 0x07u);
     if (mod == 0x00u && rm != 4u && rm != 5u) {
      local_exec++;
     } else if (mod == 0x40u && rm != 4u && i + 13 <= raw && code[i + 12] == 0x00u) {
      local_exec++;
     } else if (mod == 0x80u && rm != 4u && i + 16 <= raw &&
                code[i + 12] == 0x00u && code[i + 13] == 0x00u &&
                code[i + 14] == 0x00u && code[i + 15] == 0x00u) {
      local_exec++;
     }
    }
   }
  }
 }
 if (out_gs58_total) *out_gs58_total = total_gs58;
 return local_exec;
}

static bool lpw_dev_verify_host_tls_layout(char *error, size_t cap) {
 lpw_dev_tls_slot0_reserve[0] = 0;
 lpw_dev_tls_slot0_sink = lpw_dev_tls_slot0_reserve[0];
 void **tls_arr = (void **)__readgsqword(0x58);
 if (!tls_arr || !tls_arr[0]) {
  snprintf(error, cap, "host EXE slot-0 TLS pointer is null");
  return false;
 }
 const uint8_t *slot0 = (const uint8_t *)tls_arr[0];
 const uint8_t *reserve = &lpw_dev_tls_slot0_reserve[0];
 if (reserve < slot0) {
  snprintf(error, cap, "host EXE TLS reserve address precedes TEB slot-0 base");
  return false;
 }
 size_t reserve_off = (size_t)(reserve - slot0);
 HMODULE hmod = GetModuleHandleW(nullptr);
 if (!hmod) {
  snprintf(error, cap, "host EXE module handle unavailable");
  return false;
 }
 const uint8_t *base = (const uint8_t *)hmod;
 const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)base;
 if (dos->e_magic != IMAGE_DOS_SIGNATURE) {
  snprintf(error, cap, "host EXE DOS signature invalid");
  return false;
 }
 const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
 if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
  snprintf(error, cap, "host EXE PE64 headers invalid");
  return false;
 }
 const IMAGE_DATA_DIRECTORY &tls_dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_TLS];
 if (tls_dir.VirtualAddress == 0 || tls_dir.Size < sizeof(IMAGE_TLS_DIRECTORY64)) {
  snprintf(error, cap, "host EXE PE TLS directory absent");
  return false;
 }
 const IMAGE_TLS_DIRECTORY64 *td = (const IMAGE_TLS_DIRECTORY64 *)(base + tls_dir.VirtualAddress);
 if (td->EndAddressOfRawData < td->StartAddressOfRawData) {
  snprintf(error, cap, "host EXE PE TLS directory bounds inverted");
  return false;
 }
 uint64_t host_tls_total = (td->EndAddressOfRawData - td->StartAddressOfRawData) + (uint64_t)td->SizeOfZeroFill;
 if (reserve_off > g_dev_host_tls_max_reserve_offset) {
  snprintf(error, cap, "host EXE TLS reserve offset mismatch (offset=0x%zx > max=0x%zx)",
           reserve_off, g_dev_host_tls_max_reserve_offset);
  return false;
 }
 if ((uint64_t)reserve_off + (uint64_t)sizeof(lpw_dev_tls_slot0_reserve) > host_tls_total) {
  snprintf(error, cap, "host EXE TLS reserve exceeds host slot-0 allocation (off=0x%zx total=0x%llx)",
           reserve_off, (unsigned long long)host_tls_total);
  return false;
 }
 return true;
}

static bool lpw_dev_verify_pinned_init_shared_beside(const wchar_t *candidate_wpath, char *error, size_t cap) {
 if (!candidate_wpath || !*candidate_wpath) {
  snprintf(error, cap, "missing candidate path for libInit_shared.dll verification");
  return false;
 }
 const wchar_t *slash = nullptr;
 for (const wchar_t *p = candidate_wpath; *p; p++) {
  if (*p == L'\\' || *p == L'/') slash = p;
 }
 if (!slash) {
  snprintf(error, cap, "candidate path has no directory component for app-local libInit_shared.dll");
  return false;
 }
 size_t dir_len = (size_t)(slash - candidate_wpath) + 1;
 const wchar_t *kName = L"libInit_shared.dll";
 size_t name_len = wcslen(kName);
 wchar_t *rt_path = (wchar_t *)malloc((dir_len + name_len + 1) * sizeof(wchar_t));
 if (!rt_path) {
  snprintf(error, cap, "out of memory resolving app-local libInit_shared.dll");
  return false;
 }
 memcpy(rt_path, candidate_wpath, dir_len * sizeof(wchar_t));
 memcpy(rt_path + dir_len, kName, (name_len + 1) * sizeof(wchar_t));
 uint8_t *rt_bytes = nullptr;
 size_t rt_len = 0;
 bool read_ok = lpw_dev_read_file_wide(rt_path, 64u * 1024u * 1024u, &rt_bytes, &rt_len);
 free(rt_path);
 if (!read_ok) {
  snprintf(error, cap, "candidate imports libInit_shared.dll but app-local libInit_shared.dll is missing");
  return false;
 }
 char actual_sha[65] = {};
 bool hash_ok = lpw_dev_sha256_bytes(rt_bytes, rt_len, actual_sha);
 if (!hash_ok) {
  free(rt_bytes);
  snprintf(error, cap, "failed to hash app-local libInit_shared.dll");
  return false;
 }
 if (g_dev_expected_init_shared_sha256[0] == '\0' || strcmp(actual_sha, g_dev_expected_init_shared_sha256) != 0) {
  free(rt_bytes);
  snprintf(error, cap, "unknown runtime fingerprint: app-local libInit_shared.dll sha256=%.16s != pinned %.16s",
           actual_sha, g_dev_expected_init_shared_sha256);
  return false;
 }
 /* Also confirm the pinned libInit_shared.dll itself has zero local-exec gs:[58h][0] TLS sites. */
 if (rt_len >= sizeof(IMAGE_DOS_HEADER)) {
  const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)rt_bytes;
  if (dos->e_magic == IMAGE_DOS_SIGNATURE && dos->e_lfanew > 0 &&
      (size_t)dos->e_lfanew + sizeof(IMAGE_NT_HEADERS64) <= rt_len) {
   const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(rt_bytes + dos->e_lfanew);
   size_t sec_off = (size_t)dos->e_lfanew + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) + nt->FileHeader.SizeOfOptionalHeader;
   uint16_t nsec = nt->FileHeader.NumberOfSections;
   if (nt->Signature == IMAGE_NT_SIGNATURE && nt->OptionalHeader.Magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC &&
       sec_off + (size_t)nsec * sizeof(IMAGE_SECTION_HEADER) <= rt_len) {
    const IMAGE_SECTION_HEADER *secs = (const IMAGE_SECTION_HEADER *)(rt_bytes + sec_off);
    size_t rt_le = lpw_dev_scan_local_exec_tls_in_pe(rt_bytes, rt_len, secs, nsec, nullptr);
    if (rt_le > 0) {
     free(rt_bytes);
     snprintf(error, cap, "app-local libInit_shared.dll unexpectedly uses local-exec TLS (%zu sites)", rt_le);
     return false;
    }
   }
  }
 }
 free(rt_bytes);
 return true;
}

static bool lpw_dev_inspect_candidate_pe_tls(const char *path, char *error, size_t cap) {
 if (!lpw_dev_verify_host_tls_layout(error, cap)) return false;
 wchar_t *wpath = config_wide(path);
 if (!wpath) {
  snprintf(error, cap, "invalid candidate DLL path");
  return false;
 }
 uint8_t *buf = nullptr;
 size_t len = 0;
 bool read_ok = lpw_dev_read_file_wide(wpath, LPW_DEV_MAX_DLL_BYTES, &buf, &len);
 if (!read_ok) {
  free(wpath);
  snprintf(error, cap, "candidate PE unreadable or exceeds %u byte bound", (unsigned)LPW_DEV_MAX_DLL_BYTES);
  return false;
 }
 auto fail_cleanup = [&](const char *fmt, ...) -> bool {
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(error, cap, fmt, ap);
  va_end(ap);
  free(buf);
  free(wpath);
  return false;
 };

 if (len < sizeof(IMAGE_DOS_HEADER)) return fail_cleanup("candidate file truncated before DOS header");
 const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)buf;
 if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew < 0 ||
     (size_t)dos->e_lfanew + sizeof(IMAGE_NT_HEADERS64) > len) {
  return fail_cleanup("candidate file is not a valid PE64 image");
 }
 const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(buf + dos->e_lfanew);
 if (nt->Signature != IMAGE_NT_SIGNATURE ||
     nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
     (nt->FileHeader.Characteristics & IMAGE_FILE_DLL) == 0 ||
     nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
  return fail_cleanup("candidate file is not an AMD64 PE64 DLL");
 }
 uint16_t nsec = nt->FileHeader.NumberOfSections;
 size_t sec_off = (size_t)dos->e_lfanew + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) + nt->FileHeader.SizeOfOptionalHeader;
 if (nsec == 0 || sec_off + (size_t)nsec * sizeof(IMAGE_SECTION_HEADER) > len) {
  return fail_cleanup("candidate PE section table invalid");
 }
 const IMAGE_SECTION_HEADER *secs = (const IMAGE_SECTION_HEADER *)(buf + sec_off);
 uint64_t image_base = nt->OptionalHeader.ImageBase;

 /* 1. Scan all executable sections for unsupported local-exec TLS (gs:[58h][0]). */
 size_t gs58_total = 0;
 size_t local_exec_tls = lpw_dev_scan_local_exec_tls_in_pe(buf, len, secs, nsec, &gs58_total);
 if (local_exec_tls > 0) {
  return fail_cleanup("candidate PE uses unsupported local-exec TLS (gs:[58h][0], %zu sites); link against Windows DLL _tls_index runtime (libInit_shared.dll)", local_exec_tls);
 }

 /* 2. Audit PE import table for unknown runtime DLLs and FlsAlloc pinning. */
 bool imports_lean_init_shared = false;
 if (nt->OptionalHeader.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_IMPORT) {
  const IMAGE_DATA_DIRECTORY &imp_dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (imp_dir.VirtualAddress != 0 && imp_dir.Size >= sizeof(IMAGE_IMPORT_DESCRIPTOR)) {
   size_t imp_off = 0;
   if (!lpw_pe_rva_to_off(secs, nsec, imp_dir.VirtualAddress, len, &imp_off)) {
    return fail_cleanup("candidate PE import directory RVA unmapped");
   }
   for (size_t idx = 0; idx < 256 && imp_off + (idx + 1) * sizeof(IMAGE_IMPORT_DESCRIPTOR) <= len; idx++) {
    const IMAGE_IMPORT_DESCRIPTOR *desc = (const IMAGE_IMPORT_DESCRIPTOR *)(buf + imp_off + idx * sizeof(IMAGE_IMPORT_DESCRIPTOR));
    if (desc->Name == 0 && desc->FirstThunk == 0 && desc->OriginalFirstThunk == 0) break;
    size_t name_off = 0;
    if (!lpw_pe_rva_to_off(secs, nsec, desc->Name, len, &name_off)) {
     return fail_cleanup("candidate PE import DLL name RVA unmapped");
    }
    char dll_name[128] = {};
    size_t k = 0;
    while (name_off + k < len && k + 1 < sizeof(dll_name) && buf[name_off + k] != 0) {
     dll_name[k] = (char)buf[name_off + k];
     k++;
    }
    dll_name[k] = '\0';
    if (lpw_ascii_ieq(dll_name, "libInit_shared.dll")) {
     imports_lean_init_shared = true;
    } else if (!lpw_dev_is_allowed_system_import(dll_name)) {
     return fail_cleanup("candidate PE imports unknown/unapproved runtime DLL: %s", dll_name);
    }
    /* Check imported function names for FlsAlloc (permanent Windows loader pinning). */
    uint32_t thunk_rva = desc->OriginalFirstThunk ? desc->OriginalFirstThunk : desc->FirstThunk;
    size_t thunk_off = 0;
    if (thunk_rva != 0 && lpw_pe_rva_to_off(secs, nsec, thunk_rva, len, &thunk_off)) {
     for (size_t ti = 0; ti < 4096 && thunk_off + (ti + 1) * sizeof(uint64_t) <= len; ti++) {
      uint64_t entry = 0;
      memcpy(&entry, buf + thunk_off + ti * sizeof(uint64_t), sizeof(entry));
      if (entry == 0) break;
      if ((entry & IMAGE_ORDINAL_FLAG64) != 0) continue;
      size_t ibn_off = 0;
      if (entry <= 0xFFFFFFFFull && lpw_pe_rva_to_off(secs, nsec, (uint32_t)entry, len, &ibn_off) && ibn_off + 2 < len) {
       const char *fn = (const char *)(buf + ibn_off + 2);
       size_t max_fn = len - (ibn_off + 2);
       if (max_fn >= 8 && strncmp(fn, "FlsAlloc", 8) == 0 && (max_fn == 8 || fn[8] == '\0')) {
        return fail_cleanup("candidate PE directly imports FlsAlloc (unsafe permanent DLL loader pinning)");
       }
      }
     }
    }
   }
  }
 }

 /* 3. Inspect PE TLS directory: footprint, nonzero template data, .tls base relocations, and callbacks. */
 if (nt->OptionalHeader.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_TLS) {
  const IMAGE_DATA_DIRECTORY &tls_dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_TLS];
  if (tls_dir.VirtualAddress != 0 && tls_dir.Size != 0) {
   size_t tls_off = 0;
   if (tls_dir.Size < sizeof(IMAGE_TLS_DIRECTORY64) ||
       !lpw_pe_rva_to_off(secs, nsec, tls_dir.VirtualAddress, len, &tls_off) ||
       tls_off + sizeof(IMAGE_TLS_DIRECTORY64) > len) {
    return fail_cleanup("candidate PE TLS directory malformed or unmapped");
   }
   IMAGE_TLS_DIRECTORY64 td = {};
   memcpy(&td, buf + tls_off, sizeof(td));
   if (td.EndAddressOfRawData < td.StartAddressOfRawData) {
    return fail_cleanup("candidate PE TLS raw data range inverted");
   }
   uint64_t raw_len = td.EndAddressOfRawData - td.StartAddressOfRawData;
   uint64_t zero_fill = (uint64_t)td.SizeOfZeroFill;
   if (raw_len > LPW_DEV_MAX_DLL_TLS_BYTES || zero_fill > LPW_DEV_MAX_DLL_TLS_BYTES ||
       raw_len + zero_fill > LPW_DEV_MAX_DLL_TLS_BYTES) {
    return fail_cleanup("candidate PE TLS footprint (%llu bytes) exceeds bound (%u)",
                        (unsigned long long)(raw_len + zero_fill), (unsigned)LPW_DEV_MAX_DLL_TLS_BYTES);
   }
   uint32_t raw_start_rva = 0;
   if (raw_len > 0) {
    if (td.StartAddressOfRawData < image_base || (td.StartAddressOfRawData - image_base) > 0xFFFFFFFFull) {
     return fail_cleanup("candidate PE TLS template VA out of image range");
    }
    raw_start_rva = (uint32_t)(td.StartAddressOfRawData - image_base);
    size_t raw_off = 0;
    if (!lpw_pe_rva_to_off(secs, nsec, raw_start_rva, len, &raw_off) || raw_off + (size_t)raw_len > len) {
     return fail_cleanup("candidate PE TLS raw template bytes unmapped");
    }
    /* Reject any base relocation targeting the .tls raw template (relocated pointer initializers). */
    if (nt->OptionalHeader.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_BASERELOC) {
     const IMAGE_DATA_DIRECTORY &rel_dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_BASERELOC];
     if (rel_dir.VirtualAddress != 0 && rel_dir.Size >= sizeof(IMAGE_BASE_RELOCATION)) {
      size_t rel_off = 0;
      if (!lpw_pe_rva_to_off(secs, nsec, rel_dir.VirtualAddress, len, &rel_off)) {
       return fail_cleanup("candidate PE base relocation directory unmapped");
      }
      size_t pos = 0;
      while (pos + sizeof(IMAGE_BASE_RELOCATION) <= rel_dir.Size && rel_off + pos + sizeof(IMAGE_BASE_RELOCATION) <= len) {
       IMAGE_BASE_RELOCATION blk = {};
       memcpy(&blk, buf + rel_off + pos, sizeof(blk));
       if (blk.SizeOfBlock < sizeof(IMAGE_BASE_RELOCATION)) break;
       if (pos + blk.SizeOfBlock > rel_dir.Size || rel_off + pos + blk.SizeOfBlock > len) break;
       size_t count = (blk.SizeOfBlock - sizeof(IMAGE_BASE_RELOCATION)) / sizeof(uint16_t);
       for (size_t ri = 0; ri < count; ri++) {
        uint16_t ent = 0;
        memcpy(&ent, buf + rel_off + pos + sizeof(IMAGE_BASE_RELOCATION) + ri * sizeof(uint16_t), sizeof(ent));
        uint16_t rtype = (uint16_t)(ent >> 12);
        uint32_t rva = blk.VirtualAddress + (uint32_t)(ent & 0x0FFFu);
        if (rtype != IMAGE_REL_BASED_ABSOLUTE &&
            rva >= raw_start_rva && rva < raw_start_rva + (uint32_t)raw_len) {
         return fail_cleanup("candidate PE has base relocation inside TLS template (rva=0x%x)", rva);
        }
       }
       pos += blk.SizeOfBlock;
      }
     }
    }
    for (size_t bi = 0; bi < (size_t)raw_len; bi++) {
     if (buf[raw_off + bi] != 0) {
      return fail_cleanup("candidate PE has nonzero TLS initial template data (offset=0x%zx val=0x%02x)",
                          bi, (unsigned)buf[raw_off + bi]);
     }
    }
   }
   /* Count and validate TLS callbacks. */
   size_t cb_count = 0;
   if (td.AddressOfCallBacks != 0) {
    if (td.AddressOfCallBacks < image_base || (td.AddressOfCallBacks - image_base) > 0xFFFFFFFFull) {
     return fail_cleanup("candidate PE TLS callback table VA invalid");
    }
    size_t cb_off = 0;
    if (!lpw_pe_rva_to_off(secs, nsec, (uint32_t)(td.AddressOfCallBacks - image_base), len, &cb_off)) {
     return fail_cleanup("candidate PE TLS callback table unmapped");
    }
    while (cb_off + sizeof(uint64_t) <= len && cb_count < 64) {
     uint64_t cb_va = 0;
     memcpy(&cb_va, buf + cb_off, sizeof(cb_va));
     if (cb_va == 0) break;
     cb_count++;
     cb_off += sizeof(uint64_t);
    }
    if (cb_count >= 64) return fail_cleanup("candidate PE TLS callback table unterminated or excessive");
   }
   if (cb_count > 0) {
    /* Only the exact empty MinGW dllcrt2.o CRT stub on a pinned libInit_shared.dll module
     * (8 zero template bytes, 0 zero-fill, 0 gs:[58h] instructions, exactly 2 CRT stubs) is admitted.
     * Any user TLS callback, C++ dynamic thread_local constructor/destructor, or MSVC TLS callback is refused. */
    bool is_mingw_empty_stub = (imports_lean_init_shared && raw_len == 8 && zero_fill == 0 &&
                                gs58_total == 0 && cb_count == 2);
    if (!is_mingw_empty_stub) {
     return fail_cleanup("candidate PE has unsupported dynamic TLS callbacks/initializers (callbacks=%zu raw=%llu gs58=%zu)",
                         cb_count, (unsigned long long)raw_len, gs58_total);
    }
   }
  }
 }

 /* 4. If candidate imports libInit_shared.dll, verify app-local SHA-256 fingerprint & non-local-exec TLS. */
 if (imports_lean_init_shared) {
  if (!lpw_dev_verify_pinned_init_shared_beside(wpath, error, cap)) {
   free(buf);
   free(wpath);
   return false;
  }
 }

 free(buf);
 free(wpath);
 return true;
}

static bool lpw_dev_load_module_checked(const char *path, LpDevModule *out, char *error, size_t cap) {
 if (!lpw_dev_inspect_candidate_pe_tls(path, error, cap)) return false;
 return lp_dev_module_load(path, out, error, cap) != 0;
}

/* ---------- Per-generation isolated worker thread with bounded wait & ownership guards ---------- */

static DWORD WINAPI lpw_dev_worker_proc(LPVOID param) {
 LpDevWorker *w = (LpDevWorker *)param;
 w->worker_thread_id = GetCurrentThreadId();
 lpw_dev_tls_slot0_reserve[0] = 0;
 lpw_dev_tls_slot0_sink = lpw_dev_tls_slot0_reserve[0];
 for (;;) {
  if (WaitForSingleObject(w->req_ev, INFINITE) != WAIT_OBJECT_0) break;
  const LpDevRuntimeApi *api = w->module.api;
  switch (w->op) {
   case LP_DEV_OP_STOP:
    SetEvent(w->done_ev);
    return 0;
   case LP_DEV_OP_OPEN:           w->r_u32  = api->open(); break;
   case LP_DEV_OP_RESERVE:        w->r_i32  = api->reserve(w->a0, w->a1, w->a2, w->a3); break;
   case LP_DEV_OP_RELEASE:        w->r_i32  = api->release(w->a0); break;
   case LP_DEV_OP_GLUE_ABI:       w->r_u32  = api->glue_abi(); break;
   case LP_DEV_OP_WIRE_SCHEMA:    w->r_u32  = api->wire_schema(); break;
   case LP_DEV_OP_PTR_BYTES:      w->r_u32  = api->ptr_bytes(); break;
   case LP_DEV_OP_IN_CAP:         w->r_u32  = api->in_cap(w->a0); break;
   case LP_DEV_OP_PUBLIC_CAP:     w->r_u32  = api->public_cap(w->a0); break;
   case LP_DEV_OP_HELD_CAP:       w->r_u32  = api->held_cap(w->a0); break;
   case LP_DEV_OP_IN_BUF:         w->r_uptr = api->in_buf(w->a0); break;
   case LP_DEV_OP_LIFECYCLE:      w->r_u32  = api->lifecycle(w->a0); break;
   case LP_DEV_OP_INIT:           w->r_i32  = api->init(w->a0); break;
   case LP_DEV_OP_DISPOSE:        w->r_i32  = api->dispose(w->a0); break;
   case LP_DEV_OP_DISPATCH:       w->r_i32  = api->dispatch(w->a0, w->a1, w->a2, w->a3); break;
   case LP_DEV_OP_CALL_TOKEN:     w->r_u32  = api->call_token(w->a0); break;
   case LP_DEV_OP_PUBLIC_LEN:     w->r_u32  = api->public_len(w->a0, w->a1); break;
   case LP_DEV_OP_HELD_LEN:       w->r_u32  = api->held_len(w->a0, w->a1); break;
   case LP_DEV_OP_PUBLIC_BUF:     w->r_uptr = api->public_buf(w->a0, w->a1); break;
   case LP_DEV_OP_HELD_BUF:       w->r_uptr = api->held_buf(w->a0, w->a1); break;
   case LP_DEV_OP_HMR_SAVE:       w->r_i32  = api->hmr_save(w->a0); break;
   case LP_DEV_OP_HMR_RESTORE:    w->r_i32  = api->hmr_restore(w->a0, w->a1, w->a2); break;
   case LP_DEV_OP_OUTPUT_STATUS:  w->r_i32  = api->output_status(w->a0, w->a1); break;
   case LP_DEV_OP_MIN_PUBLIC_CAP: w->r_u32  = api->min_public_cap(); break;
  }
  SetEvent(w->done_ev);
 }
 return 0;
}

static bool lpw_dev_worker_call_ptr(LpDevWorker *w, LpDevWorkerOp op, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3) {
 if (!w || !w->active || w->faulted || !w->thread || !w->req_ev || !w->done_ev) return false;
 if (GetCurrentThreadId() != w->owner_thread_id) {
  InterlockedIncrement((volatile LONG *)&w->rejected_wrong_thread_calls);
  return false;
 }
 if (InterlockedCompareExchange(&w->in_call, 1, 0) != 0) {
  InterlockedIncrement((volatile LONG *)&w->rejected_reentrant_calls);
  return false;
 }
 w->op = op;
 w->a0 = a0; w->a1 = a1; w->a2 = a2; w->a3 = a3;
 w->r_u32 = 0;
 w->r_i32 = LP_E_RETIRED;
 w->r_uptr = 0;
 ResetEvent(w->done_ev);
 if (!SetEvent(w->req_ev)) {
  w->faulted = true;
  w->last_wait_result = WAIT_FAILED;
  InterlockedExchange(&w->in_call, 0);
  return false;
 }
 HANDLE waits[2] = { w->done_ev, w->thread };
 DWORD wr = WaitForMultipleObjects(2, waits, FALSE, g_dev_worker_call_timeout_ms);
 if (wr != WAIT_OBJECT_0) {
  w->faulted = true;
  w->last_wait_result = wr;
  InterlockedExchange(&w->in_call, 0);
  return false;
 }
 InterlockedExchange(&w->in_call, 0);
 return true;
}

static bool lpw_dev_worker_call(int slot, LpDevWorkerOp op, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3) {
 if (slot < 0 || slot > 1) return false;
 return lpw_dev_worker_call_ptr(g_dev_workers[slot], op, a0, a1, a2, a3);
}

#define LPW_DEFINE_DEV_WORKER_API(S) \
 static uint32_t  lpw_dw##S##_open(void) { return lpw_dev_worker_call(S, LP_DEV_OP_OPEN, 0, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static int32_t   lpw_dw##S##_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t e) { return lpw_dev_worker_call(S, LP_DEV_OP_RESERVE, h, i, p, e) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static int32_t   lpw_dw##S##_release(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_RELEASE, h, 0, 0, 0) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static uint32_t  lpw_dw##S##_glue_abi(void) { return lpw_dev_worker_call(S, LP_DEV_OP_GLUE_ABI, 0, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_wire_schema(void) { return lpw_dev_worker_call(S, LP_DEV_OP_WIRE_SCHEMA, 0, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_ptr_bytes(void) { return lpw_dev_worker_call(S, LP_DEV_OP_PTR_BYTES, 0, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_in_cap(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_IN_CAP, h, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_public_cap(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_PUBLIC_CAP, h, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_held_cap(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_HELD_CAP, h, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uintptr_t lpw_dw##S##_in_buf(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_IN_BUF, h, 0, 0, 0) ? g_dev_workers[S]->r_uptr : 0u; } \
 static uint32_t  lpw_dw##S##_lifecycle(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_LIFECYCLE, h, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static int32_t   lpw_dw##S##_init(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_INIT, h, 0, 0, 0) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static int32_t   lpw_dw##S##_dispose(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_DISPOSE, h, 0, 0, 0) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static int32_t   lpw_dw##S##_dispatch(uint32_t h, uint32_t l, uint32_t p, uint32_t e) { return lpw_dev_worker_call(S, LP_DEV_OP_DISPATCH, h, l, p, e) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static uint32_t  lpw_dw##S##_call_token(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_CALL_TOKEN, h, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_public_len(uint32_t h, uint32_t t) { return lpw_dev_worker_call(S, LP_DEV_OP_PUBLIC_LEN, h, t, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uint32_t  lpw_dw##S##_held_len(uint32_t h, uint32_t t) { return lpw_dev_worker_call(S, LP_DEV_OP_HELD_LEN, h, t, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static uintptr_t lpw_dw##S##_public_buf(uint32_t h, uint32_t t) { return lpw_dev_worker_call(S, LP_DEV_OP_PUBLIC_BUF, h, t, 0, 0) ? g_dev_workers[S]->r_uptr : 0u; } \
 static uintptr_t lpw_dw##S##_held_buf(uint32_t h, uint32_t t) { return lpw_dev_worker_call(S, LP_DEV_OP_HELD_BUF, h, t, 0, 0) ? g_dev_workers[S]->r_uptr : 0u; } \
 static int32_t   lpw_dw##S##_hmr_save(uint32_t h) { return lpw_dev_worker_call(S, LP_DEV_OP_HMR_SAVE, h, 0, 0, 0) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static int32_t   lpw_dw##S##_hmr_restore(uint32_t h, uint32_t n, uint32_t r) { return lpw_dev_worker_call(S, LP_DEV_OP_HMR_RESTORE, h, n, r, 0) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static int32_t   lpw_dw##S##_output_status(uint32_t h, uint32_t t) { return lpw_dev_worker_call(S, LP_DEV_OP_OUTPUT_STATUS, h, t, 0, 0) ? g_dev_workers[S]->r_i32 : LP_E_RETIRED; } \
 static uint32_t  lpw_dw##S##_min_public_cap(void) { return lpw_dev_worker_call(S, LP_DEV_OP_MIN_PUBLIC_CAP, 0, 0, 0, 0) ? g_dev_workers[S]->r_u32 : 0u; } \
 static const LpDevRuntimeApi g_dev_worker_api_##S = { \
  LP_DEV_MODULE_ABI, (uint32_t)sizeof(LpDevRuntimeApi), \
  lpw_dw##S##_open, lpw_dw##S##_reserve, lpw_dw##S##_release, lpw_dw##S##_glue_abi, \
  lpw_dw##S##_wire_schema, lpw_dw##S##_ptr_bytes, lpw_dw##S##_in_cap, lpw_dw##S##_public_cap, \
  lpw_dw##S##_held_cap, lpw_dw##S##_in_buf, lpw_dw##S##_lifecycle, lpw_dw##S##_init, \
  lpw_dw##S##_dispose, lpw_dw##S##_dispatch, lpw_dw##S##_call_token, lpw_dw##S##_public_len, \
  lpw_dw##S##_held_len, lpw_dw##S##_public_buf, lpw_dw##S##_held_buf, lpw_dw##S##_hmr_save, \
  lpw_dw##S##_hmr_restore, lpw_dw##S##_output_status, lpw_dw##S##_min_public_cap \
 };

LPW_DEFINE_DEV_WORKER_API(0)
LPW_DEFINE_DEV_WORKER_API(1)
#undef LPW_DEFINE_DEV_WORKER_API

static const LpDevRuntimeApi *lpw_dev_worker_api_for(int slot) {
 return (slot == 0) ? &g_dev_worker_api_0 : &g_dev_worker_api_1;
}

static wchar_t *lpw_dev_module_canonical_path(HMODULE hmod) {
 if (!hmod) return nullptr;
 DWORD cap = 512;
 for (int attempt = 0; attempt < 4; attempt++) {
  wchar_t *buf = (wchar_t *)malloc((size_t)cap * sizeof(wchar_t));
  if (!buf) return nullptr;
  DWORD n = GetModuleFileNameW(hmod, buf, cap);
  if (n == 0) { free(buf); return nullptr; }
  if (n < cap - 1) return buf;
  free(buf);
  cap *= 2;
 }
 return nullptr;
}

static bool lpw_dev_worker_start(int slot, LpDevModule mod, const char *path) {
 if (slot < 0 || slot > 1 || g_dev_workers[slot] != nullptr) return false;
 LpDevWorker *w = (LpDevWorker *)calloc(1, sizeof(LpDevWorker));
 if (!w) return false;
 w->module = mod;
 w->api_addr = (const void *)mod.api;
 w->wide_path = path ? config_wide(path) : nullptr;
 w->module_file_path = lpw_dev_module_canonical_path((HMODULE)mod.library);
 w->owner_thread_id = GetCurrentThreadId();
 w->req_ev = CreateEventW(nullptr, FALSE, FALSE, nullptr);
 w->done_ev = CreateEventW(nullptr, FALSE, FALSE, nullptr);
 if (!w->req_ev || !w->done_ev) {
  if (w->req_ev) CloseHandle(w->req_ev);
  if (w->done_ev) CloseHandle(w->done_ev);
  free(w->wide_path);
  free(w->module_file_path);
  free(w);
  return false;
 }
 w->thread = CreateThread(nullptr, 8u * 1024u * 1024u, lpw_dev_worker_proc, w, 0, nullptr);
 if (!w->thread) {
  CloseHandle(w->req_ev);
  CloseHandle(w->done_ev);
  free(w->wide_path);
  free(w->module_file_path);
  free(w);
  return false;
 }
 w->active = true;
 g_dev_workers[slot] = w;
 return true;
}

static void lpw_dev_worker_stop_and_unload(int slot) {
 if (slot < 0 || slot > 1) return;
 LpDevWorker *w = g_dev_workers[slot];
 if (!w) return;
 g_dev_workers[slot] = nullptr;
 if (w->active && !w->faulted) {
  (void)lpw_dev_worker_call_ptr(w, LP_DEV_OP_STOP, 0, 0, 0, 0);
 }
 DWORD jw = w->thread ? WaitForSingleObject(w->thread, g_dev_worker_stop_timeout_ms) : WAIT_OBJECT_0;
 if (jw != WAIT_OBJECT_0) {
  /* Worker thread did not exit within timeout. NEVER call TerminateThread,
   * NEVER FreeLibrary while the thread may still execute inside the DLL, and
   * NEVER free(w) while the thread still holds w. Account as pinned. */
  dev_pinned_module_count++;
  fprintf(stderr, "[lakeport-win-hmr] retired worker thread did not exit within %lums; leaving DLL pinned without TerminateThread (pinned=%zu/%u)\n",
          (unsigned long)g_dev_worker_stop_timeout_ms, dev_pinned_module_count, (unsigned)LPW_DEV_MAX_PINNED_GENERATIONS);
  fflush(stderr);
  return;
 }
 if (w->thread) CloseHandle(w->thread);
 if (w->req_ev) CloseHandle(w->req_ev);
 if (w->done_ev) CloseHandle(w->done_ev);
 HMODULE orig_hmod = (HMODULE)w->module.library;
 lp_dev_module_unload(&w->module);
 HMODULE still_by_addr = nullptr;
 bool mapped_by_addr = (w->api_addr != nullptr && orig_hmod != nullptr &&
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     (LPCWSTR)w->api_addr, &still_by_addr) != 0 && still_by_addr == orig_hmod);
 bool mapped_by_canonical = (w->module_file_path != nullptr && GetModuleHandleW(w->module_file_path) != nullptr);
 bool mapped_by_raw = (w->wide_path != nullptr && GetModuleHandleW(w->wide_path) != nullptr);
 bool pinned = mapped_by_addr || mapped_by_canonical || mapped_by_raw;
 if (pinned) {
  dev_pinned_module_count++;
  fprintf(stderr, "[lakeport-win-hmr] retired DLL remained pinned in Windows loader after FreeLibrary (pinned=%zu/%u)\n",
          dev_pinned_module_count, (unsigned)LPW_DEV_MAX_PINNED_GENERATIONS);
  fflush(stderr);
 } else {
  dev_unloaded_module_count++;
 }
 free(w->wide_path);
 free(w->module_file_path);
 free(w);
}

static bool host_dev_attach_initial_module(HostApp *app, LpDevModule *mod, const char *path) {
 if (!app || !mod || !mod->api) return false;
 if (!lpw_dev_worker_start(0, *mod, path)) return false;
 dev_active_slot = 0;
 dev_active_module = *mod;
 dev_active_module_loaded = true;
 app->runtime = lpw_dev_worker_api_for(0);
 return true;
}

static void host_dev_unload_active_module(void) {
 if (dev_active_slot >= 0) {
  lpw_dev_worker_stop_and_unload(dev_active_slot);
  dev_active_slot = -1;
  memset(&dev_active_module, 0, sizeof(dev_active_module));
  dev_active_module_loaded = false;
  dev_active_module_bytes = 0;
 } else if (dev_active_module_loaded) {
  lp_dev_module_unload(&dev_active_module);
  dev_active_module_loaded = false;
  dev_active_module_bytes = 0;
  dev_unloaded_module_count++;
 }
}

static bool host_has_native_views(const LpViewMirror *mirror){
 for(size_t i=0;i<mirror->bucket_cap;i++){
  const LpMirrorNode *node=mirror->buckets[i];
  if(!node || !node->element)continue;
  LpElementContentKind ck=LP_CONTENT_CONTAINER;
  if((lp_element_props_kind(node->element,&ck) && ck==LP_CONTENT_NATIVE_VIEW) ||
     lp_element_attr(node->element,"viewType"))return true;
 }
 return false;
}

static bool host_hmr_copy_node_key(const LpMirrorNode *n, char *buf, size_t cap) {
 if (!n || !buf || cap < 2) return false;
 buf[0] = '\0';
 const LpElementValue *a11y = lpw_a11y_for_mirror(n);
 const char *aid = nullptr;
 size_t alen = 0;
 if (a11y && lpw_a11y_opt_str(a11y, 0, &aid, &alen) && alen > 0) {
  size_t cpy = alen < cap - 1 ? alen : cap - 1;
  memcpy(buf, aid, cpy);
  buf[cpy] = '\0';
  return true;
 }
 if (n->element) {
  const char *k = lp_element_attr(n->element, "id");
  if (k && *k) { snprintf(buf, cap, "%s", k); return true; }
  k = lp_element_attr(n->element, "name");
  if (k && *k) { snprintf(buf, cap, "%s", k); return true; }
  k = lp_element_attr(n->element, "aria-label");
  if (k && *k) { snprintf(buf, cap, "%s", k); return true; }
 }
 if (n->label && *n->label) { snprintf(buf, cap, "%s", n->label); return true; }
 return false;
}

static int64_t host_hmr_resolve_node(const LpViewMirror *old_mirror, const LpViewMirror *new_mirror, int64_t old_id) {
 if (old_id < 0 || !old_mirror || !new_mirror) return -1;
 const LpMirrorNode *old_node = lp_mirror_get(old_mirror, (uint32_t)old_id);
 if (!old_node) return -1;
 char old_key[256] = {};
 if (host_hmr_copy_node_key(old_node, old_key, sizeof(old_key))) {
  for (size_t i = 0; i < new_mirror->bucket_cap; i++) {
   const LpMirrorNode *cand = new_mirror->buckets[i];
   if (!cand || cand->kind != old_node->kind) continue;
   char cand_key[256] = {};
   if (host_hmr_copy_node_key(cand, cand_key, sizeof(cand_key)) && strcmp(cand_key, old_key) == 0) {
    return (int64_t)cand->id;
   }
  }
 }
 const LpMirrorNode *same_id = lp_mirror_get(new_mirror, (uint32_t)old_id);
 if (same_id && same_id->kind == old_node->kind) return (int64_t)same_id->id;
 return -1;
}

static size_t host_hmr_clamp_utf8_offset(const char *s, size_t offset) {
 if (!s) return 0;
 size_t len = strlen(s);
 if (offset >= len) return len;
 while (offset > 0 && (((unsigned char)s[offset]) & 0xC0u) == 0x80u) offset--;
 return offset;
}

static bool host_hmr_ime_active(const HostApp *app) {
 return app && (app->ime_composing || (app->ime_preedit && *app->ime_preedit) ||
                lpw_any_native_edit_ime_composing(app));
}

static void host_cancel_generation_effects(HostApp *app) {
 if (app->hwnd) {
  for (size_t i = 0; i < app->win_timer_count; i++) {
   KillTimer(app->hwnd, app->win_timers[i].timer_id);
  }
 }
 app->win_timer_count = 0;
 app->pending_timer_count = 0;
 lpw_async_set_window(&app->async_manager, nullptr);
 lpw_async_shutdown(&app->async_manager);
 memset(&app->async_manager, 0, sizeof(app->async_manager));
 if (app->hwnd) lpw_async_set_window(&app->async_manager, app->hwnd);
 lpw_ws_destroy(app->ws);
 app->ws = nullptr;
 for (size_t i = 0; i < app->queued_effect_count; i++) {
  lp_effect_req_free(&app->queued_effects[i]);
 }
 app->queued_effect_count = 0;
}

static volatile LONG g_dev_admit_in_progress = 0;

static bool host_admit_module_styled(HostApp *app,const char *path,LpNativeStylesheet *styles,char *error,size_t cap){
 if(InterlockedCompareExchange(&g_dev_admit_in_progress,1,0)!=0){
  snprintf(error,cap,"concurrent or reentrant HMR admission refused");
  return false;
 }
#define HMR_REFUSE(message) do{snprintf(error,cap,"%s",message);InterlockedExchange(&g_dev_admit_in_progress,0);return false;}while(0)
 if(!app||!path)HMR_REFUSE("invalid HMR arguments");
 if(dev_active_slot>=0&&g_dev_workers[dev_active_slot]&&GetCurrentThreadId()!=g_dev_workers[dev_active_slot]->owner_thread_id)
  HMR_REFUSE("HMR admission must run on the UI owner thread");
 if(app->terminal||app->read_frame||app->phase!=LP_PHASE_IDLE||app->readiness!=LP_READY_ACCEPT_EXTERNAL)
  HMR_REFUSE("live generation is not idle");
 if(host_hmr_ime_active(app))
  HMR_REFUSE("HMR deferred: active IME composition in progress");
 if(app->native_hwnd_count||host_has_native_views(&app->mirror))
  HMR_REFUSE("native-view reconciliation required");
 if(app->epoch.reload==UINT32_MAX)HMR_REFUSE("reload epoch exhausted");
 if(dev_pinned_module_count>=LPW_DEV_MAX_PINNED_GENERATIONS)
  HMR_REFUSE("pinned native module budget exhausted (restart dev host)");
 wchar_t *wide=config_wide(path);WIN32_FILE_ATTRIBUTE_DATA facts={};
 if(!wide)HMR_REFUSE("invalid native module path");
 bool regular=GetFileAttributesExW(wide,GetFileExInfoStandard,&facts)!=0 && !(facts.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY);
 free(wide);uint64_t bytes=((uint64_t)facts.nFileSizeHigh<<32)|facts.nFileSizeLow;
 if(!regular||bytes>LPW_DEV_MAX_DLL_BYTES)HMR_REFUSE("native module file size bound");
 /* Fail-closed PE64/TLS/host-layout/import-fingerprint inspection BEFORE checkpointing or LoadLibraryExW. */
 if(!lpw_dev_inspect_candidate_pe_tls(path,error,cap)){
  InterlockedExchange(&g_dev_admit_in_progress,0);
  return false;
 }
 const LpDevRuntimeApi *old=host_api(app);
 int32_t n=old->hmr_save(app->runtime_handle);
 if(n<0)HMR_REFUSE("live canonical checkpoint refused");
 uint8_t *checkpoint=(uint8_t *)malloc(n?(size_t)n:1);
 if(!checkpoint)HMR_REFUSE("checkpoint allocation refused");
 if(n){
  uintptr_t old_in=old->in_buf(app->runtime_handle);
  if(!old_in){free(checkpoint);HMR_REFUSE("live input buffer unavailable");}
  memcpy(checkpoint,(const void *)old_in,(size_t)n);
 }
 LpDevModule module={};
 if(!lp_dev_module_load(path,&module,error,cap)){free(checkpoint);InterlockedExchange(&g_dev_admit_in_progress,0);return false;}
 int staging_slot=(dev_active_slot==0)?1:0;
 if(!lpw_dev_worker_start(staging_slot,module,path)){
  lp_dev_module_unload(&module);
  free(checkpoint);
  HMR_REFUSE("failed to create candidate worker thread");
 }
 const LpDevRuntimeApi *cand_api=lpw_dev_worker_api_for(staging_slot);
 HostApp next={};next.runtime=cand_api;next.dev_staging=true;
 next.cfg=app->cfg;next.engine=app->engine;next.measurer=app->measurer;
 next.epoch=app->epoch;next.epoch.reload++;next.pub_cap=app->pub_cap;next.held_cap=app->held_cap;
 next.vp=app->vp;next.inter={-1,-1,-1,-1,-1,NULL,0,0};lp_mirror_init(&next.mirror);
 next.runtime_handle=cand_api->open();
 bool ready=next.runtime_handle && cand_api->reserve(next.runtime_handle,(uint32_t)n>65536?(uint32_t)n:65536,next.pub_cap,next.held_cap)==LP_OK &&
  cand_api->init(next.runtime_handle)==LP_OK;
 if(ready){
  if(n){
   uintptr_t cand_in=cand_api->in_buf(next.runtime_handle);
   if(!cand_in){ready=false;}
   else memcpy((void *)cand_in,checkpoint,(size_t)n);
  }
  if(ready)ready=cand_api->hmr_restore(next.runtime_handle,(uint32_t)n,next.epoch.reload)==LP_OK;
 }
 free(checkpoint);
 if(ready && styles){ready=lp_native_stylesheet_retain(styles);if(ready)next.styles=styles;}
 else if(ready){
  std::string sheet(path);size_t slash=sheet.find_last_of("/\\");
  if(slash==std::string::npos)ready=false;
  else{
   sheet.resize(slash+1);sheet+="bundle.lpcss";size_t length=0;
   uint8_t *data=lpw_read_file(sheet.c_str(),&length);LpNativeError failure={};
   ready=data && lp_native_stylesheet_parse(data,length,&next.styles,&failure)==LP_NATIVE_READY;free(data);
  }
 }
 if(ready)ready=host_send_initialize(&next)&&!next.terminal&&
  !host_has_native_views(&next.mirror)&&next.phase==LP_PHASE_IDLE&&next.readiness==LP_READY_ACCEPT_EXTERNAL;
 LpScrollState *preserved_scrolls=nullptr;
 size_t preserved_scroll_count=0;
 if(ready){
  next.inter.focus_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.focus_id);
  next.inter.hover_id=host_hmr_resolve_node(&app->mirror,&next.mirror,app->inter.hover_id);
  if(app->input_scroll_count>0){
   preserved_scrolls=(LpScrollState *)malloc(app->input_scroll_count*sizeof(*preserved_scrolls));
   if(!preserved_scrolls){
    ready=false;
   } else {
    for(size_t i=0;i<app->input_scroll_count;i++){
     int64_t mapped=host_hmr_resolve_node(&app->mirror,&next.mirror,app->input_scrolls[i].node_id);
     if(mapped<0)continue;
     bool dup=false;
     for(size_t j=0;j<preserved_scroll_count;j++){
      if(preserved_scrolls[j].node_id==mapped){
       preserved_scrolls[j].scroll_x=app->input_scrolls[i].scroll_x;
       preserved_scrolls[j].scroll_y=app->input_scrolls[i].scroll_y;
       dup=true;
       break;
      }
     }
     if(!dup){
      preserved_scrolls[preserved_scroll_count++]={mapped,app->input_scrolls[i].scroll_x,app->input_scrolls[i].scroll_y};
     }
    }
    next.input_scrolls=preserved_scrolls;
    next.input_scroll_count=preserved_scroll_count;
   }
  }
 }
 if(ready){host_relayout(&next);ready=!next.terminal&&next.frame;}
 if(!ready){
  bool staging_faulted=(g_dev_workers[staging_slot]!=nullptr && g_dev_workers[staging_slot]->faulted);
  if(next.runtime_handle && !staging_faulted){cand_api->dispose(next.runtime_handle);cand_api->release(next.runtime_handle);}
  lpw_dev_worker_stop_and_unload(staging_slot);
  free(preserved_scrolls);
  lp_mirror_free(&next.mirror);lp_native_frame_release(next.frame);lp_native_stylesheet_release(next.styles);
  for(size_t i=0;i<next.queued_effect_count;i++)lp_effect_req_free(&next.queued_effects[i]);free(next.queued_effects);
  snprintf(error,cap,"candidate refused: %.400s",
           staging_faulted?"staging worker died/timed out":(next.terminal_msg[0]?next.terminal_msg:"migration/init/frame/command admission"));
  InterlockedExchange(&g_dev_admit_in_progress,0);
  return false;
 }
 host_cancel_generation_effects(app);
 int64_t next_edit_node=app->edit_cursor_init
  ? host_hmr_resolve_node(&app->mirror,&next.mirror,app->edit_node_id)
  : -1;
 uint32_t old_handle=app->runtime_handle;LpViewMirror old_mirror=app->mirror;
 LpNativeFrame *old_frame=app->frame;LpNativeStylesheet *old_styles=app->styles;
 LpScrollState *old_scrolls=app->input_scrolls;
 LpEffectReq *old_effects=app->queued_effects;
 app->runtime=next.runtime;app->runtime_handle=next.runtime_handle;app->epoch=next.epoch;
 app->generation=next.generation;app->next_seq=next.next_seq;app->delivery_commit=next.delivery_commit;
 app->phase=next.phase;app->readiness=next.readiness;app->mirror=next.mirror;app->frame=next.frame;app->styles=next.styles;
 app->inter=next.inter;app->input_scrolls=preserved_scrolls;app->input_scroll_count=preserved_scroll_count;
 app->queued_effects=next.queued_effects;app->queued_effect_count=next.queued_effect_count;app->queued_effect_cap=next.queued_effect_cap;
 app->mouse_down=false;app->drag_candidate=false;app->pending_high_surrogate=0;app->smooth_on=false;
 for(size_t i=0;i<app->native_edit_count;i++){
  int64_t mapped=host_hmr_resolve_node(&old_mirror,&app->mirror,app->native_edits[i].node_id);
  if(mapped>=0){
   for(size_t j=0;j<i;j++){
    if(app->native_edits[j].node_id==mapped){ mapped=-1; break; }
   }
  }
  app->native_edits[i].node_id=mapped;
 }
 if(next_edit_node>=0){
  const LpMirrorNode *edit_mn=lp_mirror_get(&app->mirror,(uint32_t)next_edit_node);
  if(edit_mn&&edit_mn->kind==LP_NODE_INPUT){
   const char *val=edit_mn->value?edit_mn->value:"";
   app->edit_node_id=next_edit_node;
   app->edit_cursor=host_hmr_clamp_utf8_offset(val,app->edit_cursor);
   app->edit_anchor=host_hmr_clamp_utf8_offset(val,app->edit_anchor);
   app->edit_last_len=strlen(val);
   app->edit_cursor_init=true;
  } else {
   app->edit_node_id=-1;app->edit_cursor=0;app->edit_anchor=0;app->edit_last_len=0;app->edit_cursor_init=false;
  }
 } else {
  app->edit_node_id=-1;app->edit_cursor=0;app->edit_anchor=0;app->edit_last_len=0;app->edit_cursor_init=false;
 }
 app->css_diag_logged_sheet=nullptr;
 app->css_diag_logged_gen=0;
 old->dispose(old_handle);old->release(old_handle);
 host_dev_unload_active_module();
 dev_active_slot=staging_slot;
 dev_active_module=module;
 dev_active_module_loaded=true;
 dev_active_module_bytes=bytes;
 free(old_scrolls);
 free(old_effects);
 lp_mirror_free(&old_mirror);lp_native_frame_release(old_frame);lp_native_stylesheet_release(old_styles);
 if(app->queued_effect_count>0&&!app->terminal){
  host_process_queued_work(app,false);
  if(!app->terminal)host_relayout(app);
 }
 if(!app->terminal){
  lpw_reconcile_native_edits(app);
  if(!app->cfg.headless&&app->inter.focus_id>=0&&lpw_native_edit_is_mounted(app,app->inter.focus_id)){
   lpw_native_edit_focus_node(app,app->inter.focus_id);
  } else if(!app->cfg.headless&&app->hwnd){
   HWND cur_focus=GetFocus();
   if(!cur_focus || cur_focus!=app->hwnd) SetFocus(app->hwnd);
  }
 }
 if(app->hwnd)InvalidateRect(app->hwnd,NULL,FALSE);
 InterlockedExchange(&g_dev_admit_in_progress,0);
 return true;
#undef HMR_REFUSE
}
static bool host_expect_stale_epoch(HostApp *app){
 if(app->epoch.reload<=1)return false;
 LpEpoch stale=app->epoch;stale.reload--;LpByteBuf request;lp_buf_init(&request);
 bool encoded=lp_req2_encode_drain(stale,app->next_seq,&request);const auto *api=host_api(app);
 uintptr_t in_ptr=(encoded && request.len<=api->in_cap(app->runtime_handle)) ? api->in_buf(app->runtime_handle) : 0;
 if(in_ptr){
  memcpy((void *)in_ptr,request.data,request.len);
  int32_t status=api->dispatch(app->runtime_handle,(uint32_t)request.len,app->pub_cap,app->held_cap);
  uint32_t token=api->call_token(app->runtime_handle);LpRejectX reason={};char error[256]={};
  uintptr_t pub_ptr=api->public_buf(app->runtime_handle,token);
  encoded=status==LP_FRAME_REFUSED && pub_ptr!=0 && lp_rejectx_decode((const uint8_t *)pub_ptr,
    api->public_len(app->runtime_handle,token),&reason,error,sizeof error) && reason.kind==0 && reason.code==1;
 } else encoded=false;
 lp_buf_free(&request);return encoded;
}
