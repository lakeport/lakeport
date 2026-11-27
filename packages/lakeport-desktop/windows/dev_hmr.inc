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
 * - Before LoadLibraryExW is ever called, dev_hmr.inc opens the candidate PE64
 *   image (and app-local libInit_shared.dll when imported) with deny-write /
 *   deny-delete sharing (FILE_SHARE_READ only), reads directly from those open
 *   handles, and fails closed on: malformed/oversized TLS, nonzero TLS raw
 *   template bytes, base relocations inside .tls, unsupported TLS callbacks or
 *   non-empty .CRT$XD* dynamic initializers (admitting ONLY the pinned Lean
 *   4.35.0 MinGW CRT tlssup.o/tlsthrd.o callback & table fingerprint, which is
 *   a toolchain-bound structural + masked-instruction classifier — NOT a
 *   universal x86-64 proof or hostile-DLL sandbox), local-exec gs:[58h][0]
 *   sequences, unapproved or unfingerprinted runtime DLL imports, inconsistent
 *   already-loaded libInit_shared.dll mappings, or host slot-0 layout mismatch.
 * - File handles remain locked (FILE_SHARE_READ only) across checkpointing and
 *   LoadLibraryExW, followed by post-load file-identity (BY_HANDLE_FILE_INFORMATION)
 *   and loaded-dependency verification before releasing the handles. Windows OS
 *   loader, NTFS share semantics, DllMain/admitted native code, and host glue
 *   remain part of the explicit trusted boundary.
 * - All 23 LpDevRuntimeApi calls are proxied synchronously from the single UI
 *   owner thread to a per-generation heap-allocated worker thread with checked
 *   SetEvent, bounded WaitForMultipleObjects(done_ev, thread), non-reentrancy
 *   guards, zero TerminateThread, and canonicalized address+path pin accounting. */
#include <intrin.h>
#ifndef PSAPI_VERSION
#define PSAPI_VERSION 2
#endif
#include <psapi.h>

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

static wchar_t *lpw_dev_module_canonical_path(HMODULE hmod);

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

static bool lpw_dev_read_from_handle(HANDLE h, size_t max_bytes, uint8_t **out_bytes, size_t *out_len) {
 if (!h || h == INVALID_HANDLE_VALUE || !out_bytes || !out_len) return false;
 *out_bytes = nullptr;
 *out_len = 0;
 if (GetFileType(h) != FILE_TYPE_DISK) return false;
 LARGE_INTEGER zero = {};
 if (!SetFilePointerEx(h, zero, nullptr, FILE_BEGIN)) return false;
 LARGE_INTEGER sz = {};
 if (!GetFileSizeEx(h, &sz) || sz.QuadPart <= 0 || (uint64_t)sz.QuadPart > (uint64_t)max_bytes) {
  return false;
 }
 size_t total = (size_t)sz.QuadPart;
 uint8_t *buf = (uint8_t *)malloc(total);
 if (!buf) return false;
 size_t off = 0;
 while (off < total) {
  DWORD want = (total - off > 0x1000000u) ? 0x1000000u : (DWORD)(total - off);
  DWORD got = 0;
  if (!ReadFile(h, buf + off, want, &got, nullptr) || got == 0) {
   free(buf);
   return false;
  }
  off += got;
 }
 *out_bytes = buf;
 *out_len = total;
 return true;
}

static bool lpw_dev_file_info_eq(const BY_HANDLE_FILE_INFORMATION &a, const BY_HANDLE_FILE_INFORMATION &b) {
 return a.dwVolumeSerialNumber == b.dwVolumeSerialNumber &&
        a.nFileIndexHigh == b.nFileIndexHigh &&
        a.nFileIndexLow == b.nFileIndexLow &&
        a.nFileSizeHigh == b.nFileSizeHigh &&
        a.nFileSizeLow == b.nFileSizeLow;
}

static wchar_t *lpw_dev_final_dos_path_from_handle(HANDLE h) {
 if (!h || h == INVALID_HANDLE_VALUE) return nullptr;
 DWORD need = GetFinalPathNameByHandleW(h, nullptr, 0, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
 if (need == 0 || need > 32768u) return nullptr;
 wchar_t *raw = (wchar_t *)malloc(((size_t)need + 1) * sizeof(wchar_t));
 if (!raw) return nullptr;
 DWORD got = GetFinalPathNameByHandleW(h, raw, need + 1, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
 if (got == 0 || got > need) { free(raw); return nullptr; }
 /* Strip \\?\UNC\ -> \\ or \\?\X:\ -> X:\ so LoadLibraryExW & module_loader.c see standard DOS/UNC paths. */
 wchar_t *norm = nullptr;
 if (wcsncmp(raw, L"\\\\?\\UNC\\", 8) == 0) {
  size_t rem = wcslen(raw + 8);
  norm = (wchar_t *)malloc((rem + 3) * sizeof(wchar_t));
  if (norm) {
   norm[0] = L'\\'; norm[1] = L'\\';
   memcpy(norm + 2, raw + 8, (rem + 1) * sizeof(wchar_t));
  }
 } else if (wcsncmp(raw, L"\\\\?\\", 4) == 0 && raw[4] != 0 && raw[5] == L':' && raw[6] == L'\\' && got < 260u) {
  size_t rem = wcslen(raw + 4);
  norm = (wchar_t *)malloc((rem + 1) * sizeof(wchar_t));
  if (norm) memcpy(norm, raw + 4, (rem + 1) * sizeof(wchar_t));
 } else {
  norm = raw;
  raw = nullptr;
 }
 free(raw);
 return norm;
}

static char *lpw_dev_wide_to_utf8(const wchar_t *ws) {
 if (!ws) return nullptr;
 int need = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, ws, -1, nullptr, 0, nullptr, nullptr);
 if (need <= 0) return nullptr;
 char *out = (char *)malloc((size_t)need);
 if (!out) return nullptr;
 if (WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, ws, -1, out, need, nullptr, nullptr) <= 0) {
  free(out);
  return nullptr;
 }
 return out;
}

static bool lpw_pe_rva_to_off_ex(const IMAGE_SECTION_HEADER *secs, uint16_t nsec, uint32_t rva, size_t file_len,
                                 size_t *out_off, uint32_t *out_chars, size_t *out_avail_in_sec) {
 for (uint16_t i = 0; i < nsec; i++) {
  uint32_t va = secs[i].VirtualAddress;
  uint32_t span = secs[i].Misc.VirtualSize > secs[i].SizeOfRawData ? secs[i].Misc.VirtualSize : secs[i].SizeOfRawData;
  if (rva >= va && (rva - va) < span) {
   uint32_t delta = rva - va;
   if (delta >= secs[i].SizeOfRawData) return false;
   size_t foff = (size_t)secs[i].PointerToRawData + (size_t)delta;
   if (foff >= file_len) return false;
   size_t sec_rem = (size_t)(secs[i].SizeOfRawData - delta);
   if (foff + sec_rem > file_len) sec_rem = file_len - foff;
   if (out_off) *out_off = foff;
   if (out_chars) *out_chars = secs[i].Characteristics;
   if (out_avail_in_sec) *out_avail_in_sec = sec_rem;
   return true;
  }
 }
 return false;
}

static bool lpw_pe_rva_to_off(const IMAGE_SECTION_HEADER *secs, uint16_t nsec, uint32_t rva, size_t file_len, size_t *out_off) {
 return lpw_pe_rva_to_off_ex(secs, nsec, rva, file_len, out_off, nullptr, nullptr);
}

/* Returns true if any non-ABSOLUTE base relocation overlaps [range_rva, range_rva + range_len),
 * or if the base relocation directory itself is malformed (fail-closed). */
static bool lpw_pe_range_has_reloc(const uint8_t *buf, size_t len, const IMAGE_SECTION_HEADER *secs, uint16_t nsec,
                                   const IMAGE_NT_HEADERS64 *nt, uint32_t range_rva, uint32_t range_len, uint32_t *first_hit_rva) {
 if (range_len == 0) return false;
 if (nt->OptionalHeader.NumberOfRvaAndSizes <= IMAGE_DIRECTORY_ENTRY_BASERELOC) return false;
 const IMAGE_DATA_DIRECTORY &rel_dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_BASERELOC];
 if (rel_dir.VirtualAddress == 0 || rel_dir.Size == 0) return false;
 if (rel_dir.Size < sizeof(IMAGE_BASE_RELOCATION)) return true;
 size_t rel_off = 0;
 if (!lpw_pe_rva_to_off(secs, nsec, rel_dir.VirtualAddress, len, &rel_off)) return true;
 uint64_t r_start = (uint64_t)range_rva;
 uint64_t r_end = r_start + (uint64_t)range_len;
 size_t pos = 0;
 while (pos + sizeof(IMAGE_BASE_RELOCATION) <= rel_dir.Size && rel_off + pos + sizeof(IMAGE_BASE_RELOCATION) <= len) {
  IMAGE_BASE_RELOCATION blk = {};
  memcpy(&blk, buf + rel_off + pos, sizeof(blk));
  if (blk.SizeOfBlock < sizeof(IMAGE_BASE_RELOCATION)) return true;
  if (pos + blk.SizeOfBlock > rel_dir.Size || rel_off + pos + blk.SizeOfBlock > len) return true;
  size_t count = (blk.SizeOfBlock - sizeof(IMAGE_BASE_RELOCATION)) / sizeof(uint16_t);
  for (size_t ri = 0; ri < count; ri++) {
   uint16_t ent = 0;
   memcpy(&ent, buf + rel_off + pos + sizeof(IMAGE_BASE_RELOCATION) + ri * sizeof(uint16_t), sizeof(ent));
   uint16_t rtype = (uint16_t)(ent >> 12);
   if (rtype == IMAGE_REL_BASED_ABSOLUTE) continue;
   uint64_t erva = (uint64_t)blk.VirtualAddress + (uint64_t)(ent & 0x0FFFu);
   uint64_t esize = (rtype == IMAGE_REL_BASED_DIR64) ? 8ull :
                    (rtype == IMAGE_REL_BASED_HIGHLOW) ? 4ull : 2ull;
   if (erva < r_end && (erva + esize) > r_start) {
    if (first_hit_rva) *first_hit_rva = (uint32_t)erva;
    return true;
   }
  }
  pos += blk.SizeOfBlock;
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

static wchar_t *lpw_dev_module_canonical_path(HMODULE hmod);

/* Toolchain-bound MinGW CRT TLS callback fingerprints extracted from the pinned
 * Lean 4.35.0 Windows toolchain lib/libmingw32.a
 *   libmingw32.a sha256                 = 0892dac181bb2c587ac8bfe34bdd0418074e07f997aa8807b1c22986d4baf71e
 *   lib64_libmingw32_a-tlssup.o sha256  = 0825c171522522552bda4ebed1190f20e309825050421494cfa5feb952cba57f
 *   lib64_libmingw32_a-tlsthrd.o sha256 = 9de3618092bf5ac4953c742e16636f6ac41eafe04ef670e6d446528ef15250cc
 *
 * Distinction: this is a toolchain-bound structural + masked-instruction/table
 * classifier for the pinned MinGW CRT stubs. It is NOT a universal x86-64
 * instruction semantics proof or a hostile-DLL sandbox. */
static const char kMinGwDynTlsInitMaskedSha256[] =
 "9cc80c4a60da2b901395a9bbab5301dcf42bf3f01406ae454a8d07e2c3254f01";
static const char kMinGwDynTlsDtorMaskedSha256[] =
 "9e30f6bb2c1b57817000e38893f86d82df55375d34a75eade335b96c680c40fe";
static const char kMinGwTlsCallbackMaskedSha256[] =
 "2c0a9909c1fb07945af34bbc7998bcd6fb88cee5fc3bb76ef9c4a1359ea6887b";

static bool lpw_pe_resolve_rel32(uint32_t fn_rva, const uint8_t *buf, size_t fn_off, size_t fn_len,
                                 size_t disp_off, uint32_t *out_rva) {
 if (!out_rva || disp_off + 4u > fn_len) return false;
 int32_t disp = 0;
 memcpy(&disp, buf + fn_off + disp_off, sizeof(disp));
 int64_t next_ip = (int64_t)fn_rva + (int64_t)(disp_off + 4u);
 int64_t target = next_ip + (int64_t)disp;
 if (target < 0 || target > 0xFFFFFFFFll) return false;
 *out_rva = (uint32_t)target;
 return true;
}

/* Follow up to 4 linker-emitted x64 near-JMP thunks (E9 rel32) inside executable sections. */
static bool lpw_pe_unwrap_jmp_thunk(const uint8_t *buf, size_t len, const IMAGE_SECTION_HEADER *secs, uint16_t nsec,
                                    const IMAGE_NT_HEADERS64 *nt, uint32_t start_rva,
                                    uint32_t *out_rva, size_t *out_off, size_t *out_avail) {
 uint32_t cur = start_rva;
 for (int hop = 0; hop < 4; hop++) {
  size_t off = 0, avail = 0;
  uint32_t chars = 0;
  if (!lpw_pe_rva_to_off_ex(secs, nsec, cur, len, &off, &chars, &avail)) return false;
  if ((chars & IMAGE_SCN_MEM_EXECUTE) == 0) return false;
  if (avail >= 5u && buf[off] == 0xE9u) {
   if (lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, cur, 5u, nullptr)) return false;
   uint32_t next = 0;
   if (!lpw_pe_resolve_rel32(cur, buf, off, avail, 1u, &next)) return false;
   if (next == cur) return false;
   cur = next;
   continue;
  }
  if (out_rva) *out_rva = cur;
  if (out_off) *out_off = off;
  if (out_avail) *out_avail = avail;
  return true;
 }
 return false;
}

static bool lpw_pe_verify_masked_fn_sha256(const uint8_t *buf, size_t len, const IMAGE_SECTION_HEADER *secs, uint16_t nsec,
                                           const IMAGE_NT_HEADERS64 *nt, uint32_t fn_rva, size_t fn_len,
                                           const uint16_t *rel32_offs, size_t rel32_count, const char *expected_sha,
                                           size_t *out_off) {
 if (fn_len == 0 || fn_len > 512u || !expected_sha) return false;
 size_t off = 0, avail = 0;
 uint32_t chars = 0;
 if (!lpw_pe_rva_to_off_ex(secs, nsec, fn_rva, len, &off, &chars, &avail)) return false;
 if ((chars & IMAGE_SCN_MEM_EXECUTE) == 0 || avail < fn_len) return false;
 if (lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, fn_rva, (uint32_t)fn_len, nullptr)) return false;
 uint8_t masked[512] = {};
 memcpy(masked, buf + off, fn_len);
 for (size_t i = 0; i < rel32_count; i++) {
  if ((size_t)rel32_offs[i] + 4u > fn_len) return false;
  memset(masked + rel32_offs[i], 0, 4u);
 }
 char actual_sha[65] = {};
 if (!lpw_dev_sha256_bytes(masked, fn_len, actual_sha)) return false;
 if (strcmp(actual_sha, expected_sha) != 0) return false;
 if (out_off) *out_off = off;
 return true;
}

static bool lpw_dev_verify_pinned_mingw_crt_tls_callbacks(
    const uint8_t *buf, size_t len, const IMAGE_SECTION_HEADER *secs, uint16_t nsec,
    const IMAGE_NT_HEADERS64 *nt, uint64_t image_base, uint32_t cb_table_rva,
    const uint64_t cb_vas[2], char *error, size_t cap) {
 /* Null terminator of the 2-entry callback array must not be overwritten by a relocation. */
 if (lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, cb_table_rva + 16u, 8u, nullptr)) {
  snprintf(error, cap, "candidate PE TLS callback terminator has unexpected base relocation");
  return false;
 }
 if (cb_vas[0] < image_base || (cb_vas[0] - image_base) > 0xFFFFFFFFull ||
     cb_vas[1] < image_base || (cb_vas[1] - image_base) > 0xFFFFFFFFull) {
  snprintf(error, cap, "candidate PE TLS callback VA out of image range");
  return false;
 }

 /* 1. Verify cb[0] == pinned tlssup.o __dyn_tls_init (0x69 bytes, 5 REL32 fixups). */
 uint32_t cb0_rva = 0;
 size_t cb0_off = 0, cb0_avail = 0;
 if (!lpw_pe_unwrap_jmp_thunk(buf, len, secs, nsec, nt, (uint32_t)(cb_vas[0] - image_base),
                              &cb0_rva, &cb0_off, &cb0_avail)) {
  snprintf(error, cap, "candidate PE TLS callback[0] unmapped, non-executable, or invalid thunk");
  return false;
 }
 static const uint16_t kInitRelocs[] = {0x09u, 0x25u, 0x2Cu, 0x53u, 0x65u};
 if (!lpw_pe_verify_masked_fn_sha256(buf, len, secs, nsec, nt, cb0_rva, 0x69u,
                                     kInitRelocs, sizeof(kInitRelocs) / sizeof(kInitRelocs[0]),
                                     kMinGwDynTlsInitMaskedSha256, &cb0_off)) {
  snprintf(error, cap, "candidate PE TLS callback[0] does not match pinned MinGW CRT __dyn_tls_init identity");
  return false;
 }
 /* Verify .refptr._CRT_MT and __guard_dispatch_icall_fptr targets map inside the PE image. */
 uint32_t crt_mt_ref_rva = 0, guard_fptr_rva = 0;
 size_t dummy_off = 0;
 if (!lpw_pe_resolve_rel32(cb0_rva, buf, cb0_off, 0x69u, 0x09u, &crt_mt_ref_rva) ||
     !lpw_pe_rva_to_off(secs, nsec, crt_mt_ref_rva, len, &dummy_off) ||
     !lpw_pe_resolve_rel32(cb0_rva, buf, cb0_off, 0x69u, 0x53u, &guard_fptr_rva) ||
     !lpw_pe_rva_to_off(secs, nsec, guard_fptr_rva, len, &dummy_off)) {
  snprintf(error, cap, "candidate PE TLS callback[0] CRT table reference unmapped");
  return false;
 }
 /* Verify __dyn_tls_init's .CRT$XD* dynamic TLS initializer range [__xd_a, __xd_z) is empty / all-zero. */
 uint32_t xd_end_rva = 0, xd_start_rva = 0;
 if (!lpw_pe_resolve_rel32(cb0_rva, buf, cb0_off, 0x69u, 0x25u, &xd_end_rva) ||
     !lpw_pe_resolve_rel32(cb0_rva, buf, cb0_off, 0x69u, 0x2Cu, &xd_start_rva)) {
  snprintf(error, cap, "candidate PE TLS callback[0] .CRT$XD* range invalid");
  return false;
 }
 if (xd_end_rva < xd_start_rva || (xd_end_rva - xd_start_rva) > 4096u || ((xd_end_rva - xd_start_rva) % 8u) != 0) {
  snprintf(error, cap, "candidate PE TLS .CRT$XD* table bounds invalid (start=0x%x end=0x%x)", xd_start_rva, xd_end_rva);
  return false;
 }
 if (xd_end_rva > xd_start_rva) {
  uint32_t xd_len = xd_end_rva - xd_start_rva;
  size_t xd_off = 0, xd_avail = 0;
  if (!lpw_pe_rva_to_off_ex(secs, nsec, xd_start_rva, len, &xd_off, nullptr, &xd_avail) || xd_avail < xd_len) {
   snprintf(error, cap, "candidate PE TLS .CRT$XD* dynamic initializer table unmapped");
   return false;
  }
  uint32_t hit_rva = 0;
  if (lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, xd_start_rva, xd_len, &hit_rva)) {
   snprintf(error, cap, "candidate PE has dynamic TLS initializer in .CRT$XD* (reloc rva=0x%x)", hit_rva);
   return false;
  }
  for (uint32_t i = 0; i < xd_len; i++) {
   if (buf[xd_off + i] != 0) {
    snprintf(error, cap, "candidate PE has non-empty .CRT$XD* dynamic TLS initializer table (offset=0x%x)", i);
    return false;
   }
  }
 }
 uint32_t raw_t0_rva = 0, helper_rva = 0;
 size_t helper_off = 0, helper_avail = 0;
 if (!lpw_pe_resolve_rel32(cb0_rva, buf, cb0_off, 0x69u, 0x65u, &raw_t0_rva) ||
     !lpw_pe_unwrap_jmp_thunk(buf, len, secs, nsec, nt, raw_t0_rva, &helper_rva, &helper_off, &helper_avail)) {
  snprintf(error, cap, "candidate PE TLS callback[0] __mingw_TLScallback target invalid");
  return false;
 }

 /* 2. Verify cb[1] == pinned tlssup.o __dyn_tls_dtor (0x12 bytes, 2 REL32 fixups targeting helper_rva). */
 uint32_t cb1_rva = 0;
 size_t cb1_off = 0, cb1_avail = 0;
 if (!lpw_pe_unwrap_jmp_thunk(buf, len, secs, nsec, nt, (uint32_t)(cb_vas[1] - image_base),
                              &cb1_rva, &cb1_off, &cb1_avail)) {
  snprintf(error, cap, "candidate PE TLS callback[1] unmapped, non-executable, or invalid thunk");
  return false;
 }
 static const uint16_t kDtorRelocs[] = {0x05u, 0x0Du};
 if (!lpw_pe_verify_masked_fn_sha256(buf, len, secs, nsec, nt, cb1_rva, 0x12u,
                                     kDtorRelocs, sizeof(kDtorRelocs) / sizeof(kDtorRelocs[0]),
                                     kMinGwDynTlsDtorMaskedSha256, &cb1_off)) {
  snprintf(error, cap, "candidate PE TLS callback[1] does not match pinned MinGW CRT __dyn_tls_dtor identity");
  return false;
 }
 uint32_t raw_t1_rva = 0, raw_t2_rva = 0, t1_rva = 0, t2_rva = 0;
 if (!lpw_pe_resolve_rel32(cb1_rva, buf, cb1_off, 0x12u, 0x05u, &raw_t1_rva) ||
     !lpw_pe_resolve_rel32(cb1_rva, buf, cb1_off, 0x12u, 0x0Du, &raw_t2_rva) ||
     !lpw_pe_unwrap_jmp_thunk(buf, len, secs, nsec, nt, raw_t1_rva, &t1_rva, nullptr, nullptr) ||
     !lpw_pe_unwrap_jmp_thunk(buf, len, secs, nsec, nt, raw_t2_rva, &t2_rva, nullptr, nullptr) ||
     t1_rva != helper_rva || t2_rva != helper_rva) {
  snprintf(error, cap, "candidate PE TLS callback[1] does not target the same __mingw_TLScallback helper as callback[0]");
  return false;
 }

 /* 3. Verify shared helper == pinned tlsthrd.o __mingw_TLScallback (0x192 bytes, 31 REL32 fixups). */
 static const uint16_t kHelperRelocs[] = {
  0x17u, 0x26u, 0x34u, 0x3Au, 0x41u, 0x51u, 0x58u, 0x89u,
  0x90u, 0x9Bu, 0xA9u, 0xAFu, 0xB6u, 0xC2u, 0xC9u, 0xF5u,
  0xFDu, 0x107u, 0x10Du, 0x113u, 0x120u, 0x126u, 0x12Fu, 0x135u,
  0x13Bu, 0x147u, 0x155u, 0x164u, 0x16Eu, 0x179u, 0x17Fu
 };
 if (!lpw_pe_verify_masked_fn_sha256(buf, len, secs, nsec, nt, helper_rva, 0x192u,
                                     kHelperRelocs, sizeof(kHelperRelocs) / sizeof(kHelperRelocs[0]),
                                     kMinGwTlsCallbackMaskedSha256, &helper_off)) {
  snprintf(error, cap, "candidate PE TLS helper does not match pinned MinGW CRT __mingw_TLScallback identity");
  return false;
 }
 /* Verify the 4-entry switch jump table in .rdata referenced at helper_rva + 0x17. */
 uint32_t jt_rva = 0;
 size_t jt_off = 0, jt_avail = 0;
 if (!lpw_pe_resolve_rel32(helper_rva, buf, helper_off, 0x192u, 0x17u, &jt_rva) ||
     !lpw_pe_rva_to_off_ex(secs, nsec, jt_rva, len, &jt_off, nullptr, &jt_avail) ||
     jt_avail < 16u ||
     lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, jt_rva, 16u, nullptr)) {
  snprintf(error, cap, "candidate PE TLS helper switch jump table invalid or relocated");
  return false;
 }
 static const uint32_t kExpectedCaseOffs[4] = {0x24u, 0xFBu, 0x8Fu, 0x99u};
 for (size_t k = 0; k < 4; k++) {
  int32_t rel = 0;
  memcpy(&rel, buf + jt_off + k * sizeof(int32_t), sizeof(rel));
  int64_t dest = (int64_t)jt_rva + (int64_t)rel;
  if (dest != (int64_t)helper_rva + (int64_t)kExpectedCaseOffs[k]) {
   snprintf(error, cap, "candidate PE TLS helper jump table entry[%zu] target mismatch", k);
   return false;
  }
 }
 /* Verify _fpreset target called at helper_rva + 0x90 is exact fninit; ret (DB E3 C3). */
 uint32_t raw_fp_rva = 0, fp_rva = 0;
 size_t fp_off = 0, fp_avail = 0;
 if (!lpw_pe_resolve_rel32(helper_rva, buf, helper_off, 0x192u, 0x90u, &raw_fp_rva) ||
     !lpw_pe_unwrap_jmp_thunk(buf, len, secs, nsec, nt, raw_fp_rva, &fp_rva, &fp_off, &fp_avail) ||
     fp_avail < 3u ||
     lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, fp_rva, 3u, nullptr) ||
     buf[fp_off] != 0xDBu || buf[fp_off + 1] != 0xE3u || buf[fp_off + 2] != 0xC3u) {
  snprintf(error, cap, "candidate PE TLS helper _fpreset target does not match pinned fninit;ret");
  return false;
 }
 return true;
}

static bool lpw_wstr_ieq(const wchar_t *a, const wchar_t *b) {
 if (!a || !b) return false;
 while (*a && *b) {
  wchar_t ca = (*a >= L'A' && *a <= L'Z') ? (wchar_t)(*a + 32) : *a;
  wchar_t cb = (*b >= L'A' && *b <= L'Z') ? (wchar_t)(*b + 32) : *b;
  if (ca != cb) return false;
  a++; b++;
 }
 return *a == 0 && *b == 0;
}

static const wchar_t *lpw_wpath_basename(const wchar_t *p) {
 if (!p) return L"";
 const wchar_t *base = p;
 for (const wchar_t *q = p; *q; q++) {
  if (*q == L'\\' || *q == L'/') base = q + 1;
 }
 return base;
}

/* Verify that an already-loaded HMODULE in memory matches the verified pinned PE64 file bytes
 * across DOS/NT headers, section headers, and non-relocated executable + .buildid sections. */
static bool lpw_dev_verify_in_memory_pe_matches_file(HMODULE hmod, const uint8_t *file_bytes, size_t file_len,
                                                     char *error, size_t cap) {
 if (!hmod || !file_bytes || file_len < sizeof(IMAGE_DOS_HEADER)) {
  snprintf(error, cap, "already-loaded libInit_shared.dll in-memory verification invalid arguments");
  return false;
 }
 const IMAGE_DOS_HEADER *fdos = (const IMAGE_DOS_HEADER *)file_bytes;
 if (fdos->e_magic != IMAGE_DOS_SIGNATURE || fdos->e_lfanew <= 0 ||
     (size_t)fdos->e_lfanew + sizeof(IMAGE_NT_HEADERS64) > file_len) {
  snprintf(error, cap, "pinned libInit_shared.dll file headers invalid");
  return false;
 }
 const IMAGE_NT_HEADERS64 *fnt = (const IMAGE_NT_HEADERS64 *)(file_bytes + fdos->e_lfanew);
 size_t fsec_off = (size_t)fdos->e_lfanew + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) + fnt->FileHeader.SizeOfOptionalHeader;
 uint16_t fnsec = fnt->FileHeader.NumberOfSections;
 if (fnt->Signature != IMAGE_NT_SIGNATURE || fnt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
     fnsec == 0 || fsec_off + (size_t)fnsec * sizeof(IMAGE_SECTION_HEADER) > file_len) {
  snprintf(error, cap, "pinned libInit_shared.dll file section table invalid");
  return false;
 }
 const IMAGE_SECTION_HEADER *fsecs = (const IMAGE_SECTION_HEADER *)(file_bytes + fsec_off);

 const uint8_t *mem = (const uint8_t *)hmod;
 const IMAGE_DOS_HEADER *mdos = (const IMAGE_DOS_HEADER *)mem;
 if (mdos->e_magic != IMAGE_DOS_SIGNATURE || mdos->e_lfanew != fdos->e_lfanew) {
  snprintf(error, cap, "already-loaded libInit_shared.dll in-memory DOS header mismatch");
  return false;
 }
 const IMAGE_NT_HEADERS64 *mnt = (const IMAGE_NT_HEADERS64 *)(mem + mdos->e_lfanew);
 if (mnt->Signature != IMAGE_NT_SIGNATURE ||
     mnt->FileHeader.Machine != fnt->FileHeader.Machine ||
     mnt->FileHeader.NumberOfSections != fnsec ||
     mnt->FileHeader.TimeDateStamp != fnt->FileHeader.TimeDateStamp ||
     mnt->FileHeader.Characteristics != fnt->FileHeader.Characteristics ||
     mnt->OptionalHeader.Magic != fnt->OptionalHeader.Magic ||
     mnt->OptionalHeader.SizeOfImage != fnt->OptionalHeader.SizeOfImage ||
     mnt->OptionalHeader.SizeOfHeaders != fnt->OptionalHeader.SizeOfHeaders ||
     mnt->OptionalHeader.AddressOfEntryPoint != fnt->OptionalHeader.AddressOfEntryPoint ||
     mnt->OptionalHeader.CheckSum != fnt->OptionalHeader.CheckSum) {
  snprintf(error, cap, "already-loaded libInit_shared.dll in-memory PE64 header mismatch (ts=0x%lx vs 0x%lx, img=0x%lx vs 0x%lx)",
           (unsigned long)mnt->FileHeader.TimeDateStamp, (unsigned long)fnt->FileHeader.TimeDateStamp,
           (unsigned long)mnt->OptionalHeader.SizeOfImage, (unsigned long)fnt->OptionalHeader.SizeOfImage);
  return false;
 }
 const IMAGE_SECTION_HEADER *msecs = (const IMAGE_SECTION_HEADER *)(mem + fsec_off);
 for (uint16_t i = 0; i < fnsec; i++) {
  if (memcmp(msecs[i].Name, fsecs[i].Name, 8) != 0 ||
      msecs[i].VirtualAddress != fsecs[i].VirtualAddress ||
      msecs[i].Misc.VirtualSize != fsecs[i].Misc.VirtualSize ||
      msecs[i].SizeOfRawData != fsecs[i].SizeOfRawData ||
      msecs[i].Characteristics != fsecs[i].Characteristics) {
   snprintf(error, cap, "already-loaded libInit_shared.dll in-memory section[%u] header mismatch", (unsigned)i);
   return false;
  }
 }
 uint32_t img_size = fnt->OptionalHeader.SizeOfImage;
 for (uint16_t i = 0; i < fnsec; i++) {
  bool check_sec = ((fsecs[i].Characteristics & IMAGE_SCN_MEM_EXECUTE) != 0) ||
                   (memcmp(fsecs[i].Name, ".buildid", 8) == 0);
  if (!check_sec) continue;
  uint32_t va = fsecs[i].VirtualAddress;
  uint32_t cmp_len = (fsecs[i].Misc.VirtualSize < fsecs[i].SizeOfRawData)
                     ? fsecs[i].Misc.VirtualSize : fsecs[i].SizeOfRawData;
  if (cmp_len == 0) continue;
  if ((uint64_t)va + (uint64_t)cmp_len > (uint64_t)img_size ||
      (size_t)fsecs[i].PointerToRawData + (size_t)cmp_len > file_len) {
   snprintf(error, cap, "already-loaded libInit_shared.dll section[%u] bounds invalid", (unsigned)i);
   return false;
  }
  if (lpw_pe_range_has_reloc(file_bytes, file_len, fsecs, fnsec, fnt, va, cmp_len, nullptr)) {
   snprintf(error, cap, "already-loaded libInit_shared.dll executable/buildid section[%u] unexpectedly relocated", (unsigned)i);
   return false;
  }
  if (memcmp(mem + va, file_bytes + fsecs[i].PointerToRawData, cmp_len) != 0) {
   snprintf(error, cap, "already-loaded libInit_shared.dll in-memory section[%u] bytes differ from pinned runtime", (unsigned)i);
   return false;
  }
 }
 return true;
}

/* Verify that if any module named libInit_shared.dll is already loaded in this process,
 * there is at most one such module, its backing file hashes to the pinned SHA-256, AND
 * its in-memory PE64 headers + .text + .buildid match the verified pinned runtime bytes. */
static bool lpw_dev_verify_loaded_init_shared_mapping(
    const uint8_t *pinned_rt_bytes, size_t pinned_rt_len, const BY_HANDLE_FILE_INFORMATION *beside_rt_fi,
    bool *out_was_preloaded, HMODULE *out_preloaded_mod, char *error, size_t cap) {
 if (out_was_preloaded) *out_was_preloaded = false;
 if (out_preloaded_mod) *out_preloaded_mod = nullptr;
 HMODULE loaded_by_name = nullptr;
 bool has_by_name = (GetModuleHandleExW(0, L"libInit_shared.dll", &loaded_by_name) != 0 && loaded_by_name != nullptr);

 /* Sweep all process modules so duplicate or unexpected same-basename mappings are never missed. */
 DWORD cap_bytes = 512u * (DWORD)sizeof(HMODULE);
 HMODULE *mods = nullptr;
 DWORD needed = 0;
 bool enum_ok = false;
 for (int attempt = 0; attempt < 4; attempt++) {
  mods = (HMODULE *)malloc(cap_bytes);
  if (!mods) break;
  if (K32EnumProcessModules(GetCurrentProcess(), mods, cap_bytes, &needed)) {
   if (needed <= cap_bytes) { enum_ok = true; break; }
   cap_bytes = needed + 64u * (DWORD)sizeof(HMODULE);
   free(mods);
   mods = nullptr;
  } else {
   free(mods);
   mods = nullptr;
   break;
  }
 }
 if (!enum_ok) {
  if (has_by_name) FreeLibrary(loaded_by_name);
  snprintf(error, cap, "K32EnumProcessModules failed while verifying loaded libInit_shared.dll identity");
  return false;
 }
 size_t mod_count = needed / sizeof(HMODULE);
 size_t matching_count = 0;
 HMODULE swept_match = nullptr;
 for (size_t i = 0; i < mod_count; i++) {
  wchar_t *mpath = lpw_dev_module_canonical_path(mods[i]);
  if (!mpath) continue;
  if (lpw_wstr_ieq(lpw_wpath_basename(mpath), L"libInit_shared.dll")) {
   matching_count++;
   swept_match = mods[i];
  }
  free(mpath);
 }
 free(mods);

 if (matching_count > 1) {
  if (has_by_name) FreeLibrary(loaded_by_name);
  snprintf(error, cap, "already-loaded libInit_shared.dll identity mismatch: multiple same-basename modules loaded (%zu)", matching_count);
  return false;
 }
 if (!has_by_name && matching_count == 0) {
  return true;
 }
 HMODULE target_mod = has_by_name ? loaded_by_name : swept_match;
 if (has_by_name && matching_count == 1 && swept_match != loaded_by_name) {
  FreeLibrary(loaded_by_name);
  snprintf(error, cap, "already-loaded libInit_shared.dll identity mismatch: loader handle disagrees with EnumProcessModules");
  return false;
 }

 /* Check backing file of the already-loaded libInit_shared.dll. */
 wchar_t *loaded_wpath = lpw_dev_module_canonical_path(target_mod);
 if (!loaded_wpath) {
  if (has_by_name) FreeLibrary(loaded_by_name);
  snprintf(error, cap, "already-loaded libInit_shared.dll identity mismatch: GetModuleFileNameW failed");
  return false;
 }
 HANDLE lh = CreateFileW(loaded_wpath, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
 if (lh == INVALID_HANDLE_VALUE) {
  free(loaded_wpath);
  if (has_by_name) FreeLibrary(loaded_by_name);
  snprintf(error, cap, "already-loaded libInit_shared.dll identity mismatch: backing file unreadable or exclusively locked");
  return false;
 }
 BY_HANDLE_FILE_INFORMATION lfi = {};
 bool got_lfi = GetFileInformationByHandle(lh, &lfi) != 0;
 bool same_as_beside = (got_lfi && beside_rt_fi != nullptr && lpw_dev_file_info_eq(lfi, *beside_rt_fi));
 if (!same_as_beside) {
  uint8_t *lbytes = nullptr;
  size_t llen = 0;
  bool r_ok = lpw_dev_read_from_handle(lh, 64u * 1024u * 1024u, &lbytes, &llen);
  CloseHandle(lh);
  if (!r_ok) {
   free(loaded_wpath);
   if (has_by_name) FreeLibrary(loaded_by_name);
   snprintf(error, cap, "already-loaded libInit_shared.dll identity mismatch: failed reading loaded backing file");
   return false;
  }
  char loaded_sha[65] = {};
  bool h_ok = lpw_dev_sha256_bytes(lbytes, llen, loaded_sha);
  free(lbytes);
  if (!h_ok || g_dev_expected_init_shared_sha256[0] == '\0' || strcmp(loaded_sha, g_dev_expected_init_shared_sha256) != 0) {
   free(loaded_wpath);
   if (has_by_name) FreeLibrary(loaded_by_name);
   snprintf(error, cap, "already-loaded libInit_shared.dll identity mismatch: loaded sha256=%.16s != pinned %.16s",
            h_ok ? loaded_sha : "error", g_dev_expected_init_shared_sha256);
   return false;
  }
 } else {
  CloseHandle(lh);
 }
 free(loaded_wpath);

 /* Also verify the already-mapped in-memory PE64 image matches the verified pinned bytes. */
 bool mem_ok = lpw_dev_verify_in_memory_pe_matches_file(target_mod, pinned_rt_bytes, pinned_rt_len, error, cap);
 if (mem_ok) {
  if (out_was_preloaded) *out_was_preloaded = true;
  if (out_preloaded_mod) *out_preloaded_mod = target_mod;
 }
 if (has_by_name) FreeLibrary(loaded_by_name);
 return mem_ok;
}

/* File-lifetime lock held across PE inspection, live checkpointing (hmr_save),
 * and LoadLibraryExW so deterministic replace/rename/overwrite/delete cannot alter
 * the inspected candidate or app-local libInit_shared.dll bytes before load. */
struct LpDevLockedModule {
 HANDLE cand_handle;
 HANDLE rt_handle;
 BY_HANDLE_FILE_INFORMATION cand_fi;
 BY_HANDLE_FILE_INFORMATION rt_fi;
 wchar_t *cand_final_wpath;
 char *cand_load_utf8;
 wchar_t *rt_final_wpath;
 bool imports_lean_init_shared;
 bool has_rt_handle;
 bool rt_was_preloaded;
 HMODULE preloaded_rt_mod;
 uint32_t cand_timedatestamp;
 uint32_t cand_size_of_image;
 uint32_t cand_entry_rva;
 uint16_t cand_num_sections;
 uint32_t rt_timedatestamp;
 uint32_t rt_size_of_image;
 uint32_t rt_entry_rva;
 uint16_t rt_num_sections;
};

typedef void (*LpDevBetweenInspectAndLoadHook)(const wchar_t *cand_wpath, const wchar_t *rt_wpath, void *ctx);
static LpDevBetweenInspectAndLoadHook g_dev_between_inspect_and_load_hook = nullptr;
static void *g_dev_between_inspect_and_load_ctx = nullptr;

static void lpw_dev_release_locked_module(LpDevLockedModule *lm) {
 if (!lm) return;
 if (lm->rt_handle && lm->rt_handle != INVALID_HANDLE_VALUE) CloseHandle(lm->rt_handle);
 if (lm->cand_handle && lm->cand_handle != INVALID_HANDLE_VALUE) CloseHandle(lm->cand_handle);
 free(lm->cand_final_wpath);
 free(lm->cand_load_utf8);
 free(lm->rt_final_wpath);
 memset(lm, 0, sizeof(*lm));
}

static bool lpw_dev_verify_and_lock_pinned_init_shared(
    const wchar_t *candidate_final_wpath, LpDevLockedModule *lm, char *error, size_t cap) {
 if (!candidate_final_wpath || !*candidate_final_wpath || !lm) {
  snprintf(error, cap, "missing candidate path for libInit_shared.dll verification");
  return false;
 }
 const wchar_t *slash = nullptr;
 for (const wchar_t *p = candidate_final_wpath; *p; p++) {
  if (*p == L'\\' || *p == L'/') slash = p;
 }
 if (!slash) {
  snprintf(error, cap, "candidate path has no directory component for app-local libInit_shared.dll");
  return false;
 }
 size_t dir_len = (size_t)(slash - candidate_final_wpath) + 1;
 const wchar_t *kName = L"libInit_shared.dll";
 size_t name_len = wcslen(kName);
 wchar_t *rt_path = (wchar_t *)malloc((dir_len + name_len + 1) * sizeof(wchar_t));
 if (!rt_path) {
  snprintf(error, cap, "out of memory resolving app-local libInit_shared.dll");
  return false;
 }
 memcpy(rt_path, candidate_final_wpath, dir_len * sizeof(wchar_t));
 memcpy(rt_path + dir_len, kName, (name_len + 1) * sizeof(wchar_t));

 /* Open app-local libInit_shared.dll with FILE_SHARE_READ ONLY (deny write, deny delete/rename)
  * and hold this handle open until after LoadLibraryExW + post-load verification finish. */
 HANDLE rh = CreateFileW(rt_path, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
 free(rt_path);
 if (rh == INVALID_HANDLE_VALUE) {
  snprintf(error, cap, "candidate imports libInit_shared.dll but app-local libInit_shared.dll is missing or write-locked");
  return false;
 }
 BY_HANDLE_FILE_INFORMATION rfi = {};
 if (!GetFileInformationByHandle(rh, &rfi) || (rfi.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
  CloseHandle(rh);
  snprintf(error, cap, "app-local libInit_shared.dll file identity query failed");
  return false;
 }
 wchar_t *rt_final = lpw_dev_final_dos_path_from_handle(rh);
 if (!rt_final) {
  CloseHandle(rh);
  snprintf(error, cap, "app-local libInit_shared.dll canonical path resolution failed");
  return false;
 }
 uint8_t *rt_bytes = nullptr;
 size_t rt_len = 0;
 if (!lpw_dev_read_from_handle(rh, 64u * 1024u * 1024u, &rt_bytes, &rt_len)) {
  free(rt_final);
  CloseHandle(rh);
  snprintf(error, cap, "failed reading app-local libInit_shared.dll from locked handle");
  return false;
 }
 char actual_sha[65] = {};
 bool hash_ok = lpw_dev_sha256_bytes(rt_bytes, rt_len, actual_sha);
 if (!hash_ok) {
  free(rt_bytes);
  free(rt_final);
  CloseHandle(rh);
  snprintf(error, cap, "failed to hash app-local libInit_shared.dll");
  return false;
 }
 if (g_dev_expected_init_shared_sha256[0] == '\0' || strcmp(actual_sha, g_dev_expected_init_shared_sha256) != 0) {
  free(rt_bytes);
  free(rt_final);
  CloseHandle(rh);
  snprintf(error, cap, "unknown runtime fingerprint: app-local libInit_shared.dll sha256=%.16s != pinned %.16s",
           actual_sha, g_dev_expected_init_shared_sha256);
  return false;
 }
 /* Verify PE64 headers & confirm zero local-exec gs:[58h][0] TLS sites in pinned libInit_shared.dll. */
 if (rt_len < sizeof(IMAGE_DOS_HEADER)) {
  free(rt_bytes); free(rt_final); CloseHandle(rh);
  snprintf(error, cap, "app-local libInit_shared.dll truncated");
  return false;
 }
 const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)rt_bytes;
 if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 ||
     (size_t)dos->e_lfanew + sizeof(IMAGE_NT_HEADERS64) > rt_len) {
  free(rt_bytes); free(rt_final); CloseHandle(rh);
  snprintf(error, cap, "app-local libInit_shared.dll is not a valid PE64 DLL");
  return false;
 }
 const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(rt_bytes + dos->e_lfanew);
 size_t sec_off = (size_t)dos->e_lfanew + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) + nt->FileHeader.SizeOfOptionalHeader;
 uint16_t nsec = nt->FileHeader.NumberOfSections;
 if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
     nsec == 0 || sec_off + (size_t)nsec * sizeof(IMAGE_SECTION_HEADER) > rt_len) {
  free(rt_bytes); free(rt_final); CloseHandle(rh);
  snprintf(error, cap, "app-local libInit_shared.dll PE64 section table invalid");
  return false;
 }
 const IMAGE_SECTION_HEADER *secs = (const IMAGE_SECTION_HEADER *)(rt_bytes + sec_off);
 size_t rt_le = lpw_dev_scan_local_exec_tls_in_pe(rt_bytes, rt_len, secs, nsec, nullptr);
 if (rt_le > 0) {
  free(rt_bytes); free(rt_final); CloseHandle(rh);
  snprintf(error, cap, "app-local libInit_shared.dll unexpectedly uses local-exec TLS (%zu sites)", rt_le);
  return false;
 }

 /* Check whether any libInit_shared.dll is ALREADY loaded in this process and verify its exact identity
  * BEFORE checkpointing, LoadLibraryExW, or effect cancellation. */
 bool rt_was_preloaded = false;
 HMODULE preloaded_rt_mod = nullptr;
 if (!lpw_dev_verify_loaded_init_shared_mapping(rt_bytes, rt_len, &rfi, &rt_was_preloaded, &preloaded_rt_mod, error, cap)) {
  free(rt_bytes); free(rt_final); CloseHandle(rh);
  return false;
 }

 lm->rt_handle = rh;
 lm->rt_fi = rfi;
 lm->rt_final_wpath = rt_final;
 lm->has_rt_handle = true;
 lm->rt_was_preloaded = rt_was_preloaded;
 lm->preloaded_rt_mod = preloaded_rt_mod;
 lm->rt_timedatestamp = nt->FileHeader.TimeDateStamp;
 lm->rt_size_of_image = nt->OptionalHeader.SizeOfImage;
 lm->rt_entry_rva = nt->OptionalHeader.AddressOfEntryPoint;
 lm->rt_num_sections = nsec;
 free(rt_bytes);
 return true;
}

static bool lpw_dev_inspect_and_lock_candidate(const char *path, LpDevLockedModule *out_lock, char *error, size_t cap) {
 if (!out_lock) {
  snprintf(error, cap, "missing candidate lock output");
  return false;
 }
 memset(out_lock, 0, sizeof(*out_lock));
 if (!lpw_dev_verify_host_tls_layout(error, cap)) return false;
 wchar_t *wpath = config_wide(path);
 if (!wpath) {
  snprintf(error, cap, "invalid candidate DLL path");
  return false;
 }
 /* Open candidate with FILE_SHARE_READ ONLY (deny write, deny delete/rename) so inspected bytes
  * remain immutable until after LoadLibraryExW + post-load verification complete. */
 HANDLE ch = CreateFileW(wpath, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
 free(wpath);
 if (ch == INVALID_HANDLE_VALUE) {
  snprintf(error, cap, "candidate PE unreadable, missing, or write-locked");
  return false;
 }
 BY_HANDLE_FILE_INFORMATION cfi = {};
 if (!GetFileInformationByHandle(ch, &cfi) || (cfi.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
  CloseHandle(ch);
  snprintf(error, cap, "candidate PE is not a regular file");
  return false;
 }
 uint64_t fbytes = ((uint64_t)cfi.nFileSizeHigh << 32) | (uint64_t)cfi.nFileSizeLow;
 if (fbytes == 0 || fbytes > LPW_DEV_MAX_DLL_BYTES) {
  CloseHandle(ch);
  snprintf(error, cap, "candidate PE unreadable or exceeds %u byte bound", (unsigned)LPW_DEV_MAX_DLL_BYTES);
  return false;
 }
 wchar_t *final_wpath = lpw_dev_final_dos_path_from_handle(ch);
 char *load_utf8 = final_wpath ? lpw_dev_wide_to_utf8(final_wpath) : nullptr;
 if (!final_wpath || !load_utf8) {
  free(final_wpath);
  free(load_utf8);
  CloseHandle(ch);
  snprintf(error, cap, "candidate PE canonical path resolution failed");
  return false;
 }
 uint8_t *buf = nullptr;
 size_t len = 0;
 if (!lpw_dev_read_from_handle(ch, LPW_DEV_MAX_DLL_BYTES, &buf, &len)) {
  free(final_wpath);
  free(load_utf8);
  CloseHandle(ch);
  snprintf(error, cap, "candidate PE unreadable or exceeds %u byte bound", (unsigned)LPW_DEV_MAX_DLL_BYTES);
  return false;
 }
 out_lock->cand_handle = ch;
 out_lock->cand_fi = cfi;
 out_lock->cand_final_wpath = final_wpath;
 out_lock->cand_load_utf8 = load_utf8;

 auto fail_cleanup = [&](const char *fmt, ...) -> bool {
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(error, cap, fmt, ap);
  va_end(ap);
  free(buf);
  lpw_dev_release_locked_module(out_lock);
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
 out_lock->cand_timedatestamp = nt->FileHeader.TimeDateStamp;
 out_lock->cand_size_of_image = nt->OptionalHeader.SizeOfImage;
 out_lock->cand_entry_rva = nt->OptionalHeader.AddressOfEntryPoint;
 out_lock->cand_num_sections = nsec;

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
 out_lock->imports_lean_init_shared = imports_lean_init_shared;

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
    size_t raw_off = 0, raw_avail = 0;
    if (!lpw_pe_rva_to_off_ex(secs, nsec, raw_start_rva, len, &raw_off, nullptr, &raw_avail) || raw_avail < (size_t)raw_len) {
     return fail_cleanup("candidate PE TLS raw template bytes unmapped");
    }
    uint32_t rel_hit = 0;
    if (lpw_pe_range_has_reloc(buf, len, secs, nsec, nt, raw_start_rva, (uint32_t)raw_len, &rel_hit)) {
     return fail_cleanup("candidate PE has base relocation inside TLS template (rva=0x%x)", rel_hit);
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
   uint32_t cb_table_rva = 0;
   uint64_t cb_vas[2] = {0, 0};
   if (td.AddressOfCallBacks != 0) {
    if (td.AddressOfCallBacks < image_base || (td.AddressOfCallBacks - image_base) > 0xFFFFFFFFull) {
     return fail_cleanup("candidate PE TLS callback table VA invalid");
    }
    cb_table_rva = (uint32_t)(td.AddressOfCallBacks - image_base);
    size_t cb_off = 0, cb_avail = 0;
    if (!lpw_pe_rva_to_off_ex(secs, nsec, cb_table_rva, len, &cb_off, nullptr, &cb_avail)) {
     return fail_cleanup("candidate PE TLS callback table unmapped");
    }
    size_t cur_off = cb_off;
    bool found_term = false;
    while (cur_off + sizeof(uint64_t) <= cb_off + cb_avail && cb_count < 64) {
     uint64_t cb_va = 0;
     memcpy(&cb_va, buf + cur_off, sizeof(cb_va));
     if (cb_va == 0) { found_term = true; break; }
     if (cb_count < 2) cb_vas[cb_count] = cb_va;
     cb_count++;
     cur_off += sizeof(uint64_t);
    }
    if (!found_term || cb_count >= 64) return fail_cleanup("candidate PE TLS callback table unterminated or excessive");
   }
   if (cb_count > 0) {
    /* Structural pre-check + toolchain-bound masked-instruction & table classifier for pinned
     * Lean 4.35.0 MinGW CRT (tlssup.o __dyn_tls_init / __dyn_tls_dtor + tlsthrd.o __mingw_TLScallback
     * + empty .CRT$XD* table + 4-entry switch table + fninit;ret _fpreset). */
    bool shape_ok = (imports_lean_init_shared && raw_len == 8 && zero_fill == 0 &&
                     gs58_total == 0 && cb_count == 2);
    if (!shape_ok) {
     return fail_cleanup("candidate PE has unsupported dynamic TLS callbacks/initializers (callbacks=%zu raw=%llu gs58=%zu)",
                         cb_count, (unsigned long long)raw_len, gs58_total);
    }
    char cb_err[256] = {};
    if (!lpw_dev_verify_pinned_mingw_crt_tls_callbacks(buf, len, secs, nsec, nt, image_base, cb_table_rva, cb_vas, cb_err, sizeof(cb_err))) {
     return fail_cleanup("candidate PE has unsupported dynamic TLS callbacks/initializers: %s", cb_err);
    }
   }
  }
 }

 /* 4. If candidate imports libInit_shared.dll, lock & verify app-local SHA-256 fingerprint,
  *    zero local-exec TLS, and already-loaded process mapping identity. */
 if (imports_lean_init_shared) {
  if (!lpw_dev_verify_and_lock_pinned_init_shared(out_lock->cand_final_wpath, out_lock, error, cap)) {
   free(buf);
   lpw_dev_release_locked_module(out_lock);
   return false;
  }
 }

 free(buf);
 return true;
}

/* Post-load verification: confirm LoadLibraryExW actually mapped the exact locked file
 * (same NTFS volume serial + file index + size + PE64 header fields) and that any loaded
 * libInit_shared.dll mapping matches the pinned runtime headers. */
static bool lpw_dev_verify_post_load_identity(const LpDevLockedModule *lm, const LpDevModule *mod, char *error, size_t cap) {
 if (!lm || !mod || !mod->library) {
  snprintf(error, cap, "post-load identity check missing module handle");
  return false;
 }
 HMODULE hm = (HMODULE)mod->library;
 wchar_t *loaded_wpath = lpw_dev_module_canonical_path(hm);
 if (!loaded_wpath) {
  snprintf(error, cap, "post-load candidate GetModuleFileNameW failed");
  return false;
 }
 HANDLE lh = CreateFileW(loaded_wpath, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
 free(loaded_wpath);
 if (lh == INVALID_HANDLE_VALUE) {
  snprintf(error, cap, "post-load candidate backing file unreadable");
  return false;
 }
 BY_HANDLE_FILE_INFORMATION lfi = {};
 bool got_fi = GetFileInformationByHandle(lh, &lfi) != 0;
 CloseHandle(lh);
 if (!got_fi || !lpw_dev_file_info_eq(lfi, lm->cand_fi)) {
  snprintf(error, cap, "post-load candidate file identity mismatch (loaded different file than inspected)");
  return false;
 }
 const uint8_t *base = (const uint8_t *)hm;
 const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)base;
 if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0) {
  snprintf(error, cap, "post-load candidate in-memory DOS header invalid");
  return false;
 }
 const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
 if (nt->Signature != IMAGE_NT_SIGNATURE ||
     nt->FileHeader.TimeDateStamp != lm->cand_timedatestamp ||
     nt->FileHeader.NumberOfSections != lm->cand_num_sections ||
     nt->OptionalHeader.SizeOfImage != lm->cand_size_of_image ||
     nt->OptionalHeader.AddressOfEntryPoint != lm->cand_entry_rva) {
  snprintf(error, cap, "post-load candidate in-memory PE64 header mismatch");
  return false;
 }
 if (lm->imports_lean_init_shared) {
  HMODULE rt_mod = nullptr;
  if (!GetModuleHandleExW(0, L"libInit_shared.dll", &rt_mod) || !rt_mod) {
   snprintf(error, cap, "post-load libInit_shared.dll mapping absent");
   return false;
  }
  bool rt_identity_ok = true;
  if (lm->rt_was_preloaded) {
   rt_identity_ok = (rt_mod == lm->preloaded_rt_mod);
  } else if (lm->has_rt_handle) {
   wchar_t *rt_loaded_wpath = lpw_dev_module_canonical_path(rt_mod);
   if (!rt_loaded_wpath) {
    rt_identity_ok = false;
   } else {
    HANDLE rlh = CreateFileW(rt_loaded_wpath, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    free(rt_loaded_wpath);
    if (rlh == INVALID_HANDLE_VALUE) {
     rt_identity_ok = false;
    } else {
     BY_HANDLE_FILE_INFORMATION rlfi = {};
     rt_identity_ok = (GetFileInformationByHandle(rlh, &rlfi) != 0 && lpw_dev_file_info_eq(rlfi, lm->rt_fi));
     CloseHandle(rlh);
    }
   }
  }
  const uint8_t *rbase = (const uint8_t *)rt_mod;
  const IMAGE_DOS_HEADER *rdos = (const IMAGE_DOS_HEADER *)rbase;
  bool rt_hdr_ok = false;
  if (rt_identity_ok && rdos->e_magic == IMAGE_DOS_SIGNATURE && rdos->e_lfanew > 0) {
   const IMAGE_NT_HEADERS64 *rnt = (const IMAGE_NT_HEADERS64 *)(rbase + rdos->e_lfanew);
   rt_hdr_ok = (rnt->Signature == IMAGE_NT_SIGNATURE &&
                rnt->FileHeader.TimeDateStamp == lm->rt_timedatestamp &&
                rnt->FileHeader.NumberOfSections == lm->rt_num_sections &&
                rnt->OptionalHeader.SizeOfImage == lm->rt_size_of_image &&
                rnt->OptionalHeader.AddressOfEntryPoint == lm->rt_entry_rva);
  }
  FreeLibrary(rt_mod);
  if (!rt_identity_ok) {
   snprintf(error, cap, "post-load libInit_shared.dll file/handle identity mismatch");
   return false;
  }
  if (!rt_hdr_ok) {
   snprintf(error, cap, "post-load libInit_shared.dll in-memory PE64 header mismatch");
   return false;
  }
 }
 return true;
}

static bool lpw_dev_load_locked_module(const LpDevLockedModule *lm, LpDevModule *out, char *error, size_t cap) {
 if (!lm || !lm->cand_load_utf8 || !out) {
  snprintf(error, cap, "invalid locked candidate module state");
  return false;
 }
 if (g_dev_between_inspect_and_load_hook) {
  g_dev_between_inspect_and_load_hook(lm->cand_final_wpath, lm->rt_final_wpath, g_dev_between_inspect_and_load_ctx);
 }
 if (!lp_dev_module_load(lm->cand_load_utf8, out, error, cap)) return false;
 if (!lpw_dev_verify_post_load_identity(lm, out, error, cap)) {
  lp_dev_module_discard_uninitialized(out);
  return false;
 }
 return true;
}

static bool lpw_dev_inspect_candidate_pe_tls(const char *path, char *error, size_t cap) {
 LpDevLockedModule locked = {};
 bool ok = lpw_dev_inspect_and_lock_candidate(path, &locked, error, cap);
 lpw_dev_release_locked_module(&locked);
 return ok;
}

static bool lpw_dev_load_module_checked(const char *path, LpDevModule *out, char *error, size_t cap) {
 LpDevLockedModule locked = {};
 if (!lpw_dev_inspect_and_lock_candidate(path, &locked, error, cap)) return false;
 bool ok = lpw_dev_load_locked_module(&locked, out, error, cap);
 lpw_dev_release_locked_module(&locked);
 return ok;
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

static bool host_hmr_is_native_view_node(const LpMirrorNode *node){
 if(!node || !node->element)return false;
 LpElementContentKind ck=LP_CONTENT_CONTAINER;
 return (lp_element_props_kind(node->element,&ck) && ck==LP_CONTENT_NATIVE_VIEW) ||
        lp_element_attr(node->element,"viewType")!=nullptr;
}

static bool host_has_native_views(const LpViewMirror *mirror){
 for(size_t i=0;i<mirror->bucket_cap;i++){
  if(host_hmr_is_native_view_node(mirror->buckets[i]))return true;
 }
 return false;
}

static bool host_hmr_copy_node_key(const LpMirrorNode *n, char *buf, size_t cap) {
 if (!n || !buf || cap < 2) return false;
 buf[0] = '\0';
 if (n->element) {
  const LpElementValue *lc = lp_element_value_at(lp_element_value_at(n->element, 10), 2);
  LpElementString ks = {};
  if (lp_element_value_string(lp_element_value_at(lc, 0), &ks) &&
      ks.data && ks.length > 0 && !memchr(ks.data, '\0', ks.length) && ks.length < cap) {
   memcpy(buf, ks.data, ks.length);
   buf[ks.length] = '\0';
   return true;
  }
 }
 const LpElementValue *a11y = lpw_a11y_for_mirror(n);
 const char *aid = nullptr;
 size_t alen = 0;
 if (a11y && lpw_a11y_opt_str(a11y, 0, &aid, &alen) && alen > 0 &&
     !memchr(aid, '\0', alen) && alen < cap) {
  memcpy(buf, aid, alen);
  buf[alen] = '\0';
  return true;
 }
 static const char *const kAttrs[] = {"id", "data-key", "key", "name", "aria-label"};
 if (n->element) {
  for (size_t i = 0; i < sizeof(kAttrs) / sizeof(kAttrs[0]); i++) {
   const char *k = lp_element_attr(n->element, kAttrs[i]);
   if ((!k || !*k) && n->style) k = lp_node_style_attr(n->style, kAttrs[i]);
   if (k && *k && strlen(k) < cap) {
    snprintf(buf, cap, "%s", k);
    return true;
   }
  }
 } else if (n->style) {
  for (size_t i = 0; i < sizeof(kAttrs) / sizeof(kAttrs[0]); i++) {
   const char *k = lp_node_style_attr(n->style, kAttrs[i]);
   if (k && *k && strlen(k) < cap) {
    snprintf(buf, cap, "%s", k);
    return true;
   }
  }
 }
 if (n->label && n->label_len > 0 && !memchr(n->label, '\0', n->label_len) && n->label_len < cap) {
  memcpy(buf, n->label, n->label_len);
  buf[n->label_len] = '\0';
  return true;
 }
 return false;
}

static size_t host_hmr_count_key(const LpViewMirror *mirror, const char *key) {
 if (!mirror || !key || !*key) return 0;
 size_t count = 0;
 char nk[512] = {};
 for (size_t i = 0; i < mirror->bucket_cap; i++) {
  const LpMirrorNode *n = mirror->buckets[i];
  if (!n) continue;
  if (host_hmr_copy_node_key(n, nk, sizeof(nk)) && strcmp(nk, key) == 0) count++;
 }
 return count;
}

static const LpMirrorNode *host_hmr_find_unique_by_key(const LpViewMirror *mirror, const char *key) {
 if (!mirror || !key || !*key) return nullptr;
 const LpMirrorNode *hit = nullptr;
 char nk[512] = {};
 for (size_t i = 0; i < mirror->bucket_cap; i++) {
  const LpMirrorNode *n = mirror->buckets[i];
  if (!n) continue;
  if (host_hmr_copy_node_key(n, nk, sizeof(nk)) && strcmp(nk, key) == 0) {
   if (hit) return nullptr;
   hit = n;
  }
 }
 return hit;
}

static int64_t host_hmr_resolve_node(const LpViewMirror *old_mirror, const LpViewMirror *new_mirror, int64_t old_id) {
 if (old_id < 0 || !old_mirror || !new_mirror) return -1;
 const LpMirrorNode *old_node = lp_mirror_get((LpViewMirror *)old_mirror, (uint32_t)old_id);
 if (!old_node) return -1;
 char old_key[512] = {};
 if (host_hmr_copy_node_key(old_node, old_key, sizeof(old_key))) {
  if (host_hmr_count_key(old_mirror, old_key) != 1) return -1;
  const LpMirrorNode *cand = host_hmr_find_unique_by_key(new_mirror, old_key);
  return (cand && cand->kind == old_node->kind) ? (int64_t)cand->id : -1;
 }
 const LpMirrorNode *same_id = lp_mirror_get((LpViewMirror *)new_mirror, (uint32_t)old_id);
 char cand_key[512] = {};
 if (same_id && same_id->kind == old_node->kind &&
     !host_hmr_copy_node_key(same_id, cand_key, sizeof(cand_key))) {
  return (int64_t)same_id->id;
 }
 return -1;
}

static size_t host_hmr_clamp_utf8_offset(const char *s, size_t offset) {
 if (!s) return 0;
 size_t len = strlen(s);
 if (offset >= len) return len;
 while (offset > 0 && (((unsigned char)s[offset]) & 0xC0u) == 0x80u) offset--;
 return offset;
}

/* Convert a Win32 EDIT UTF-16 code-unit index (where multiline EDIT stores CRLF)
 * into a canonical LF-normalized UTF-8 byte offset without splitting surrogate pairs. */
static size_t host_hmr_edit_wpos_to_utf8_byte(HWND hwnd, bool multiline, DWORD wpos, const char *lf_fallback) {
 if (!hwnd || !IsWindow(hwnd)) {
  return lf_fallback ? strlen(lf_fallback) : 0;
 }
 int wlen_i = GetWindowTextLengthW(hwnd);
 if (wlen_i <= 0) return 0;
 size_t wlen = (size_t)wlen_i;
 wchar_t *wbuf = (wchar_t *)calloc(wlen + 2u, sizeof(wchar_t));
 if (!wbuf) return lf_fallback ? strlen(lf_fallback) : 0;
 int got = GetWindowTextW(hwnd, wbuf, wlen_i + 1);
 size_t actual_wlen = got > 0 ? (size_t)got : 0;
 size_t clamped_w = (size_t)wpos < actual_wlen ? (size_t)wpos : actual_wlen;
 if (clamped_w > 0 && clamped_w < actual_wlen) {
  if (multiline && wbuf[clamped_w - 1] == L'\r' && wbuf[clamped_w] == L'\n') {
   clamped_w--;
  } else if (IS_LOW_SURROGATE(wbuf[clamped_w]) && IS_HIGH_SURROGATE(wbuf[clamped_w - 1])) {
   clamped_w--;
  }
 }
 if (clamped_w == 0) {
  free(wbuf);
  return 0;
 }
 size_t crlf_pairs = 0;
 if (multiline) {
  for (size_t i = 0; i + 1 < clamped_w; i++) {
   if (wbuf[i] == L'\r' && wbuf[i + 1] == L'\n') crlf_pairs++;
  }
 }
 int u8_bytes = WideCharToMultiByte(CP_UTF8, 0, wbuf, (int)clamped_w, nullptr, 0, nullptr, nullptr);
 free(wbuf);
 if (u8_bytes <= 0) return 0;
 size_t raw = (size_t)u8_bytes;
 size_t lf_off = raw >= crlf_pairs ? (raw - crlf_pairs) : 0;
 return lf_fallback ? host_hmr_clamp_utf8_offset(lf_fallback, lf_off) : lf_off;
}

/* Inverse mapping: canonical LF-normalized UTF-8 byte offset -> Win32 EDIT UTF-16 code-unit offset. */
static DWORD host_hmr_utf8_byte_to_edit_wpos(const char *lf_utf8, size_t byte_offset, bool multiline) {
 if (!lf_utf8 || !*lf_utf8 || byte_offset == 0) return 0;
 size_t clamped = host_hmr_clamp_utf8_offset(lf_utf8, byte_offset);
 if (clamped == 0) return 0;
 char *prefix = (char *)malloc(clamped + 1u);
 if (!prefix) return 0;
 memcpy(prefix, lf_utf8, clamped);
 prefix[clamped] = '\0';
 char *win_prefix = multiline ? lpw_lf_to_crlf(prefix) : prefix;
 if (multiline) free(prefix);
 if (!win_prefix) return 0;
 int wcount = MultiByteToWideChar(CP_UTF8, 0, win_prefix, -1, nullptr, 0);
 free(win_prefix);
 if (wcount <= 1) return 0;
 return (DWORD)(wcount - 1);
}

static bool host_hmr_input_is_multiline(const LpMirrorNode *mn) {
 if (!mn) return false;
 if (mn->element) {
  const LpElementValue *content = lp_element_value_at(mn->element, 0);
  uint32_t mode_tag = 0;
  if (lp_element_value_tag(lp_element_value_at(content, 4), &mode_tag)) {
   return mode_tag != 0u;
  }
 }
 return mn->style && ((mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 ||
                      mn->style->tag_kind == LP_TAG_KIND_TEXTAREA);
}

static const char *host_hmr_input_type_str(const LpMirrorNode *mn) {
 if (host_hmr_input_is_multiline(mn)) return "textarea";
 if (lpw_input_is_password(mn)) return "password";
 const char *t = (mn && mn->element) ? lp_element_attr(mn->element, "type") : nullptr;
 if ((!t || !*t) && mn && mn->style) t = lp_node_style_attr(mn->style, "type");
 return (t && *t) ? t : "text";
}

struct HostHmrWinDraft {
 uint32_t old_id;
 int64_t  target_id;
 char    *key;
 char    *input_type;
 char    *text;
 size_t   text_len;
 size_t   cursor_utf8;
 size_t   anchor_utf8;
 bool     multiline;
 bool     is_password;
 bool     focused;
};

struct HostHmrWinEditSlotMap {
 int64_t old_id;
 int64_t new_id;
 bool    has_sel;
 size_t  anchor_utf8;
 size_t  cursor_utf8;
};

static void host_hmr_free_drafts(HostHmrWinDraft *drafts, size_t count) {
 if (!drafts) return;
 for (size_t i = 0; i < count; i++) {
  if (drafts[i].text) {
   if (drafts[i].is_password && drafts[i].text_len > 0) {
    SecureZeroMemory(drafts[i].text, drafts[i].text_len);
   }
   free(drafts[i].text);
  }
  free(drafts[i].key);
  free(drafts[i].input_type);
 }
 free(drafts);
}

static bool host_hmr_validate_live_native_views(const HostApp *app, char *error, size_t cap) {
 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *mn = app->mirror.buckets[i];
  if (!host_hmr_is_native_view_node(mn)) continue;
  LpElementContentKind ck = LP_CONTENT_CONTAINER;
  const char *vt = lp_element_attr(mn->element, "viewType");
  if (!lp_element_props_kind(mn->element, &ck) || ck != LP_CONTENT_NATIVE_VIEW ||
      !vt || !*vt || !lp_element_native_properties(mn->element)) {
   snprintf(error, cap, "HMR refused: invalid live native-view properties");
   return false;
  }
  char key[512] = {};
  if (!host_hmr_copy_node_key(mn, key, sizeof(key)) || host_hmr_count_key(&app->mirror, key) != 1) {
   snprintf(error, cap, "HMR refused: mounted native-view requires a unique key");
   return false;
  }
 }
 for (size_t i = 0; i < app->native_hwnd_count; i++) {
  const MountedNativeHwnd *slot = &app->native_hwnds[i];
  const LpMirrorNode *mn = slot->node_id >= 0
   ? lp_mirror_get((LpViewMirror *)&app->mirror, (uint32_t)slot->node_id)
   : nullptr;
  const char *vt = (mn && mn->element) ? lp_element_attr(mn->element, "viewType") : nullptr;
  char key[512] = {};
  if (!mn || !vt || !slot->view_type || strcmp(vt, slot->view_type) != 0 ||
      !host_hmr_copy_node_key(mn, key, sizeof(key)) || host_hmr_count_key(&app->mirror, key) != 1) {
   snprintf(error, cap, "HMR refused: mounted native-view lost unique keyed identity");
   return false;
  }
 }
 return true;
}

static bool host_hmr_stage_native_views(const HostApp *app, const LpViewMirror *next_mirror,
                                        MountedNativeHwnd **out_staged, char *error, size_t cap) {
 *out_staged = nullptr;
 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *old_mn = app->mirror.buckets[i];
  if (!host_hmr_is_native_view_node(old_mn)) continue;
  const char *old_vt = lp_element_attr(old_mn->element, "viewType");
  char key[512] = {};
  if (!old_vt || !host_hmr_copy_node_key(old_mn, key, sizeof(key))) {
   snprintf(error, cap, "HMR native-view handoff refused: missing key");
   return false;
  }
  const LpMirrorNode *cand = host_hmr_find_unique_by_key(next_mirror, key);
  if (!cand || !cand->element) {
   snprintf(error, cap, "HMR native-view handoff refused: '%s' removed or ambiguous", key);
   return false;
  }
  LpElementContentKind ck = LP_CONTENT_CONTAINER;
  const char *cand_vt = lp_element_attr(cand->element, "viewType");
  if (!lp_element_props_kind(cand->element, &ck) || ck != LP_CONTENT_NATIVE_VIEW ||
      !cand_vt || strcmp(old_vt, cand_vt) != 0 || !lp_element_native_properties(cand->element)) {
   snprintf(error, cap, "HMR native-view handoff refused: '%s' changed viewType or kind", key);
   return false;
  }
 }
 for (size_t i = 0; i < next_mirror->bucket_cap; i++) {
  const LpMirrorNode *cand = next_mirror->buckets[i];
  if (!host_hmr_is_native_view_node(cand)) continue;
  LpElementContentKind ck = LP_CONTENT_CONTAINER;
  const char *vt = lp_element_attr(cand->element, "viewType");
  if (!lp_element_props_kind(cand->element, &ck) || ck != LP_CONTENT_NATIVE_VIEW ||
      !vt || !*vt || !lp_element_native_properties(cand->element)) {
   snprintf(error, cap, "HMR native-view handoff refused: invalid candidate native-view");
   return false;
  }
  char key[512] = {};
  if (!host_hmr_copy_node_key(cand, key, sizeof(key)) || host_hmr_count_key(next_mirror, key) != 1) {
   snprintf(error, cap, "HMR native-view handoff refused: candidate native-view requires a unique key");
   return false;
  }
 }
 if (app->native_hwnd_count == 0) return true;
 MountedNativeHwnd *staged = (MountedNativeHwnd *)calloc(app->native_hwnd_count, sizeof(MountedNativeHwnd));
 if (!staged) {
  snprintf(error, cap, "HMR native-view staging allocation failed");
  return false;
 }
 for (size_t i = 0; i < app->native_hwnd_count; i++) {
  const LpMirrorNode *old_mn = lp_mirror_get((LpViewMirror *)&app->mirror, (uint32_t)app->native_hwnds[i].node_id);
  char key[512] = {};
  const LpMirrorNode *cand = (old_mn && host_hmr_copy_node_key(old_mn, key, sizeof(key)))
   ? host_hmr_find_unique_by_key(next_mirror, key)
   : nullptr;
  if (!cand) {
   free(staged);
   snprintf(error, cap, "HMR native-view handoff refused: '%s' missing in candidate", key);
   return false;
  }
  for (size_t j = 0; j < i; j++) {
   if (staged[j].node_id == (int64_t)cand->id) {
    free(staged);
    snprintf(error, cap, "HMR native-view handoff refused: duplicate target node");
    return false;
   }
  }
  staged[i] = app->native_hwnds[i];
  staged[i].node_id = (int64_t)cand->id;
 }
 *out_staged = staged;
 return true;
}

static bool host_hmr_send_staging_input(HostApp *next, uint32_t serial, const char *text) {
 if (!next || next->terminal) return false;
 const char *s = text ? text : "";
 size_t slen = strlen(s);
 char err[256] = {};
 if (!lp_mirror_observe_input(&next->mirror, serial, next->generation,
                              (const uint8_t *)s, slen, err, sizeof(err))) {
  return false;
 }
 LpByteBuf b;
 lp_buf_init(&b);
 bool ok = lp_req2_encode_capture(next->epoch, next->next_seq, next->generation,
                                  serial, LP_CAPTURE_INPUT, 0u, 0u, s, slen, &b) &&
           host_dispatch_raw(next, b.data, b.len, false);
 lp_buf_free(&b);
 return ok;
}

static bool host_hmr_capture_drafts(HostApp *app, HostHmrWinDraft **out_drafts,
                                    size_t *out_count, char *error, size_t cap) {
 *out_drafts = nullptr;
 *out_count = 0;
 HostHmrWinDraft *list = nullptr;
 size_t count = 0, list_cap = 0;

 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *mn = app->mirror.buckets[i];
  if (!mn || mn->kind != LP_NODE_INPUT) continue;

  LpElementString committed = {};
  if (mn->element) {
   const LpElementValue *content = lp_element_value_at(mn->element, 0);
   lp_element_value_string(lp_element_value_at(content, 1), &committed);
  }
  const char *comm_ptr = committed.data ? (const char *)committed.data : "";
  size_t comm_len = committed.data ? committed.length : 0;

  bool multiline = host_hmr_input_is_multiline(mn);
  bool is_pw = !multiline && lpw_input_is_password(mn);
  char *owned_win_text = nullptr;
  const char *live = mn->value ? mn->value : "";
  size_t cursor_utf8 = 0, anchor_utf8 = 0;

  if (lpw_native_edit_is_mounted(app, (int64_t)mn->id)) {
   MountedNativeEdit *slot = lpw_native_edit_find(app, (int64_t)mn->id);
   if (slot && slot->hwnd) {
    owned_win_text = lpw_read_edit_utf8(slot->hwnd, slot->multiline);
    live = owned_win_text ? owned_win_text : "";
    DWORD sel_s = 0, sel_e = 0;
    SendMessageW(slot->hwnd, EM_GETSEL, (WPARAM)&sel_s, (LPARAM)&sel_e);
    size_t sb = host_hmr_edit_wpos_to_utf8_byte(slot->hwnd, slot->multiline, sel_s, live);
    size_t eb = host_hmr_edit_wpos_to_utf8_byte(slot->hwnd, slot->multiline, sel_e, live);
    if (app->edit_cursor_init && app->edit_node_id == (int64_t)mn->id &&
        app->edit_cursor == sb && app->edit_anchor == eb) {
     cursor_utf8 = sb;
     anchor_utf8 = eb;
    } else {
     anchor_utf8 = sb;
     cursor_utf8 = eb;
    }
   }
  } else {
   if (app->edit_cursor_init && app->edit_node_id == (int64_t)mn->id) {
    cursor_utf8 = host_hmr_clamp_utf8_offset(live, app->edit_cursor);
    anchor_utf8 = host_hmr_clamp_utf8_offset(live, app->edit_anchor);
   } else {
    cursor_utf8 = anchor_utf8 = strlen(live);
   }
  }

  size_t live_len = strlen(live);
  bool is_draft = (live_len != comm_len) || (live_len > 0 && memcmp(live, comm_ptr, live_len) != 0);
  if (!is_draft) {
   if (owned_win_text) {
    if (is_pw && live_len > 0) SecureZeroMemory(owned_win_text, live_len);
    free(owned_win_text);
   }
   continue;
  }

  if (!mn->enabled || lpw_input_is_read_only(mn) || !lpw_input_is_text_control(mn)) {
   if (owned_win_text) {
    if (is_pw && live_len > 0) SecureZeroMemory(owned_win_text, live_len);
    free(owned_win_text);
   }
   host_hmr_free_drafts(list, count);
   snprintf(error, cap, "HMR refused: unmigrated draft on disabled, readOnly, or non-text input");
   return false;
  }
  char key[512] = {};
  if (!host_hmr_copy_node_key(mn, key, sizeof(key)) || host_hmr_count_key(&app->mirror, key) != 1) {
   if (owned_win_text) {
    if (is_pw && live_len > 0) SecureZeroMemory(owned_win_text, live_len);
    free(owned_win_text);
   }
   host_hmr_free_drafts(list, count);
   snprintf(error, cap, "HMR refused: active input draft requires a unique key");
   return false;
  }

  if (count == list_cap) {
   size_t nc = list_cap ? list_cap * 2u : 4u;
   HostHmrWinDraft *grown = (HostHmrWinDraft *)realloc(list, nc * sizeof(HostHmrWinDraft));
   if (!grown) {
    if (owned_win_text) {
     if (is_pw && live_len > 0) SecureZeroMemory(owned_win_text, live_len);
     free(owned_win_text);
    }
    host_hmr_free_drafts(list, count);
    snprintf(error, cap, "HMR draft snapshot allocation failed");
    return false;
   }
   list = grown;
   list_cap = nc;
  }

  char *key_copy = _strdup(key);
  char *type_copy = _strdup(host_hmr_input_type_str(mn));
  char *text_copy = (char *)malloc(live_len + 1u);
  if (text_copy) {
   if (live_len > 0) memcpy(text_copy, live, live_len);
   text_copy[live_len] = '\0';
  }
  if (owned_win_text) {
   if (is_pw && live_len > 0) SecureZeroMemory(owned_win_text, live_len);
   free(owned_win_text);
  }
  if (!key_copy || !type_copy || !text_copy) {
   if (text_copy && is_pw && live_len > 0) SecureZeroMemory(text_copy, live_len);
   free(key_copy);
   free(type_copy);
   free(text_copy);
   host_hmr_free_drafts(list, count);
   snprintf(error, cap, "HMR draft copy allocation failed");
   return false;
  }

  HWND cur_focus = (!app->cfg.headless && app->hwnd) ? GetFocus() : nullptr;
  MountedNativeEdit *mslot = lpw_native_edit_find(app, (int64_t)mn->id);
  bool is_focused = (app->inter.focus_id == (int64_t)mn->id) ||
                    (mslot && mslot->hwnd && cur_focus == mslot->hwnd);

  HostHmrWinDraft entry = {};
  entry.old_id = mn->id;
  entry.target_id = -1;
  entry.key = key_copy;
  entry.input_type = type_copy;
  entry.text = text_copy;
  entry.text_len = live_len;
  entry.cursor_utf8 = host_hmr_clamp_utf8_offset(text_copy, cursor_utf8);
  entry.anchor_utf8 = host_hmr_clamp_utf8_offset(text_copy, anchor_utf8);
  entry.multiline = multiline;
  entry.is_password = is_pw;
  entry.focused = is_focused;
  list[count++] = entry;
 }

 *out_drafts = list;
 *out_count = count;
 return true;
}

static bool host_hmr_stage_drafts(HostApp *next, HostHmrWinDraft *drafts,
                                  size_t draft_count, char *error, size_t cap) {
 for (size_t i = 0; i < draft_count; i++) {
  HostHmrWinDraft *d = &drafts[i];
  const LpMirrorNode *cand = host_hmr_find_unique_by_key(&next->mirror, d->key);
  if (!cand) {
   snprintf(error, cap, "HMR input draft handoff refused: '%s' missing or ambiguous in candidate", d->key);
   return false;
  }
  for (size_t j = 0; j < i; j++) {
   if (drafts[j].target_id == (int64_t)cand->id) {
    snprintf(error, cap, "HMR input draft handoff refused: duplicate target for '%s'", d->key);
    return false;
   }
  }
  if (cand->kind != LP_NODE_INPUT || !cand->enabled || lpw_input_is_read_only(cand) ||
      !lpw_input_is_text_control(cand) ||
      host_hmr_input_is_multiline(cand) != d->multiline ||
      _stricmp(host_hmr_input_type_str(cand), d->input_type) != 0) {
   snprintf(error, cap, "HMR input draft handoff refused: '%s' changed kind, type, or editability", d->key);
   return false;
  }

  uint32_t target_id = cand->id;
  bool sent = host_hmr_send_staging_input(next, target_id, d->text);
  if (!sent || next->terminal || next->phase != LP_PHASE_IDLE ||
      next->readiness != LP_READY_ACCEPT_EXTERNAL) {
   snprintf(error, cap, "HMR input draft handoff refused: candidate rejected draft for '%s'", d->key);
   return false;
  }
  const LpMirrorNode *after = lp_mirror_get(&next->mirror, target_id);
  char after_key[512] = {};
  if (!after || !host_hmr_copy_node_key(after, after_key, sizeof(after_key)) ||
      strcmp(after_key, d->key) != 0) {
   after = host_hmr_find_unique_by_key(&next->mirror, d->key);
  }
  if (!after || after->kind != LP_NODE_INPUT || !after->enabled || lpw_input_is_read_only(after) ||
      host_hmr_input_is_multiline(after) != d->multiline ||
      _stricmp(host_hmr_input_type_str(after), d->input_type) != 0 ||
      !after->value || after->value_len != d->text_len ||
      (d->text_len > 0 && memcmp(after->value, d->text, d->text_len) != 0)) {
   snprintf(error, cap, "HMR input draft handoff refused: candidate altered or dropped draft for '%s'", d->key);
   return false;
  }
  d->target_id = (int64_t)after->id;
 }
 return true;
}

static HostHmrWinEditSlotMap *host_hmr_prepare_edit_slot_map(HostApp *app, const LpViewMirror *next_mirror) {
 if (!app || app->cfg.headless || !app->hwnd || app->native_edit_count == 0) return nullptr;
 HostHmrWinEditSlotMap *map = (HostHmrWinEditSlotMap *)calloc(app->native_edit_count, sizeof(HostHmrWinEditSlotMap));
 if (!map) return nullptr;
 for (size_t i = 0; i < app->native_edit_count; i++) {
  MountedNativeEdit *slot = &app->native_edits[i];
  map[i].old_id = slot->node_id;
  map[i].new_id = -1;
  if (slot->hwnd && IsWindow(slot->hwnd)) {
   char *live = lpw_read_edit_utf8(slot->hwnd, slot->multiline);
   DWORD sel_s = 0, sel_e = 0;
   SendMessageW(slot->hwnd, EM_GETSEL, (WPARAM)&sel_s, (LPARAM)&sel_e);
   map[i].anchor_utf8 = host_hmr_edit_wpos_to_utf8_byte(slot->hwnd, slot->multiline, sel_s, live ? live : "");
   map[i].cursor_utf8 = host_hmr_edit_wpos_to_utf8_byte(slot->hwnd, slot->multiline, sel_e, live ? live : "");
   map[i].has_sel = true;
   if (live) {
    if (slot->password && *live) SecureZeroMemory(live, strlen(live));
    free(live);
   }
  }
  int64_t mapped = host_hmr_resolve_node(&app->mirror, next_mirror, slot->node_id);
  if (mapped >= 0) {
   const LpMirrorNode *cand = lp_mirror_get((LpViewMirror *)next_mirror, (uint32_t)mapped);
   bool cand_multi = host_hmr_input_is_multiline(cand);
   bool cand_pw = !cand_multi && lpw_input_is_password(cand);
   if (!cand || cand->kind != LP_NODE_INPUT || !lpw_input_is_text_control(cand) ||
       cand_multi != slot->multiline || cand_pw != slot->password) {
    mapped = -1;
   }
   for (size_t j = 0; mapped >= 0 && j < i; j++) {
    if (map[j].new_id == mapped) { mapped = -1; break; }
   }
  }
  map[i].new_id = mapped;
 }
 return map;
}

static void host_hmr_rebind_edit_slots(HostApp *app, const HostHmrWinEditSlotMap *map) {
 if (!app || !map) return;
 for (size_t i = 0; i < app->native_edit_count; i++) {
  app->native_edits[i].node_id = map[i].new_id;
 }
}

static void host_hmr_restore_win_edit_state(HostApp *app, const HostHmrWinDraft *drafts,
                                            size_t draft_count, const HostHmrWinEditSlotMap *map) {
 if (!app || app->cfg.headless || !app->hwnd) return;
 if (app->inter.focus_id >= 0 && lpw_native_edit_is_mounted(app, app->inter.focus_id)) {
  lpw_native_edit_focus_node(app, app->inter.focus_id);
 } else {
  HWND cur_focus = GetFocus();
  if (!cur_focus || cur_focus != app->hwnd) SetFocus(app->hwnd);
 }
 if (map) {
  for (size_t i = 0; i < app->native_edit_count; i++) {
   if (map[i].new_id < 0 || !map[i].has_sel) continue;
   MountedNativeEdit *slot = lpw_native_edit_find(app, map[i].new_id);
   if (!slot || !slot->hwnd || !IsWindow(slot->hwnd)) continue;
   const LpMirrorNode *mn = lp_mirror_get(&app->mirror, (uint32_t)map[i].new_id);
   const char *val = (mn && mn->value) ? mn->value : "";
   DWORD ws = host_hmr_utf8_byte_to_edit_wpos(val, map[i].anchor_utf8 < map[i].cursor_utf8 ? map[i].anchor_utf8 : map[i].cursor_utf8, slot->multiline);
   DWORD we = host_hmr_utf8_byte_to_edit_wpos(val, map[i].anchor_utf8 < map[i].cursor_utf8 ? map[i].cursor_utf8 : map[i].anchor_utf8, slot->multiline);
   slot->syncing = true;
   SendMessageW(slot->hwnd, EM_SETSEL, (WPARAM)ws, (LPARAM)we);
   slot->syncing = false;
  }
 }
 for (size_t i = 0; i < draft_count; i++) {
  const HostHmrWinDraft *d = &drafts[i];
  if (d->target_id < 0) continue;
  MountedNativeEdit *slot = lpw_native_edit_find(app, d->target_id);
  if (!slot || !slot->hwnd || !IsWindow(slot->hwnd)) continue;
  const LpMirrorNode *mn = lp_mirror_get(&app->mirror, (uint32_t)d->target_id);
  const char *val = (mn && mn->value) ? mn->value : d->text;
  size_t lo = d->anchor_utf8 < d->cursor_utf8 ? d->anchor_utf8 : d->cursor_utf8;
  size_t hi = d->anchor_utf8 < d->cursor_utf8 ? d->cursor_utf8 : d->anchor_utf8;
  DWORD ws = host_hmr_utf8_byte_to_edit_wpos(val, lo, slot->multiline);
  DWORD we = host_hmr_utf8_byte_to_edit_wpos(val, hi, slot->multiline);
  slot->syncing = true;
  SendMessageW(slot->hwnd, EM_SETSEL, (WPARAM)ws, (LPARAM)we);
  slot->syncing = false;
  if (d->focused) {
   lpw_native_edit_focus_node(app, d->target_id);
  }
 }
}

static bool host_hmr_has_unmounted_native_views(const HostApp *app) {
 if (!app || app->cfg.headless || !app->hwnd) return false;
 for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
  const LpMirrorNode *m = app->mirror.buckets[i];
  if (!m || !m->element) continue;
  const char *type = lp_element_attr(m->element, "viewType");
  LpwNativeViewInfo info = {};
  if (!type || !lpw_lookup_native_view(type, &info) || !info.create_hwnd) continue;
  bool found = false;
  for (size_t j = 0; j < app->native_hwnd_count; j++) {
   if (app->native_hwnds[j].node_id == (int64_t)m->id &&
       app->native_hwnds[j].view_type &&
       strcmp(app->native_hwnds[j].view_type, type) == 0) {
    found = true;
    break;
   }
  }
  if (!found) return true;
 }
 return false;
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
 if(!host_hmr_validate_live_native_views(app,error,cap)){
  InterlockedExchange(&g_dev_admit_in_progress,0);
  return false;
 }
 if(app->epoch.reload==UINT32_MAX)HMR_REFUSE("reload epoch exhausted");
 if(dev_pinned_module_count>=LPW_DEV_MAX_PINNED_GENERATIONS)
  HMR_REFUSE("pinned native module budget exhausted (restart dev host)");

 HostHmrWinDraft *drafts=nullptr;
 size_t draft_count=0;
 if(!host_hmr_capture_drafts(app,&drafts,&draft_count,error,cap)){
  InterlockedExchange(&g_dev_admit_in_progress,0);
  return false;
 }
 /* Open, lock (FILE_SHARE_READ only), and fail-closed inspect PE64/TLS/CRT-callback/import/loaded-runtime
  * BEFORE checkpointing (hmr_save), LoadLibraryExW, or effect cancellation. Hold locks across hmr_save and load. */
 LpDevLockedModule locked={};
 if(!lpw_dev_inspect_and_lock_candidate(path,&locked,error,cap)){
  host_hmr_free_drafts(drafts,draft_count);
  InterlockedExchange(&g_dev_admit_in_progress,0);
  return false;
 }
 uint64_t bytes=((uint64_t)locked.cand_fi.nFileSizeHigh<<32)|locked.cand_fi.nFileSizeLow;
 const LpDevRuntimeApi *old=host_api(app);
 int32_t n=old->hmr_save(app->runtime_handle);
 if(n<0){host_hmr_free_drafts(drafts,draft_count);lpw_dev_release_locked_module(&locked);HMR_REFUSE("live canonical checkpoint refused");}
 uint8_t *checkpoint=(uint8_t *)malloc(n?(size_t)n:1);
 if(!checkpoint){host_hmr_free_drafts(drafts,draft_count);lpw_dev_release_locked_module(&locked);HMR_REFUSE("checkpoint allocation refused");}
 if(n){
  uintptr_t old_in=old->in_buf(app->runtime_handle);
  if(!old_in){free(checkpoint);host_hmr_free_drafts(drafts,draft_count);lpw_dev_release_locked_module(&locked);HMR_REFUSE("live input buffer unavailable");}
  memcpy(checkpoint,(const void *)old_in,(size_t)n);
 }
 LpDevModule module={};
 bool loaded=lpw_dev_load_locked_module(&locked,&module,error,cap);
 char *loaded_path_copy=loaded&&locked.cand_load_utf8?_strdup(locked.cand_load_utf8):nullptr;
 lpw_dev_release_locked_module(&locked);
 if(!loaded){free(loaded_path_copy);free(checkpoint);host_hmr_free_drafts(drafts,draft_count);InterlockedExchange(&g_dev_admit_in_progress,0);return false;}
 int staging_slot=(dev_active_slot==0)?1:0;
 if(!lpw_dev_worker_start(staging_slot,module,loaded_path_copy?loaded_path_copy:path)){
  free(loaded_path_copy);
  lp_dev_module_unload(&module);
  free(checkpoint);
  host_hmr_free_drafts(drafts,draft_count);
  HMR_REFUSE("failed to create candidate worker thread");
 }
 free(loaded_path_copy);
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
  next.phase==LP_PHASE_IDLE&&next.readiness==LP_READY_ACCEPT_EXTERNAL;
 char stage_err[256]={};
 MountedNativeHwnd *staged_native_hwnds=nullptr;
 if(ready && draft_count>0){
  ready=host_hmr_stage_drafts(&next,drafts,draft_count,stage_err,sizeof(stage_err));
 }
 if(ready){
  ready=host_hmr_stage_native_views(app,&next.mirror,&staged_native_hwnds,stage_err,sizeof(stage_err));
  if(ready){
   next.native_hwnds=staged_native_hwnds;
   next.native_hwnd_count=app->native_hwnd_count;
  }
 }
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
  free(staged_native_hwnds);
  free(preserved_scrolls);
  host_hmr_free_drafts(drafts,draft_count);
  lp_mirror_free(&next.mirror);lp_native_frame_release(next.frame);lp_native_stylesheet_release(next.styles);
  for(size_t i=0;i<next.queued_effect_count;i++)lp_effect_req_free(&next.queued_effects[i]);free(next.queued_effects);
  const char *why=staging_faulted?"staging worker died/timed out":(stage_err[0]?stage_err:(next.terminal_msg[0]?next.terminal_msg:"migration/init/frame/command admission"));
  snprintf(error,cap,"candidate refused: %.400s",why);
  InterlockedExchange(&g_dev_admit_in_progress,0);
  return false;
 }
 HostHmrWinEditSlotMap *slot_map=host_hmr_prepare_edit_slot_map(app,&next.mirror);
 host_cancel_generation_effects(app);
 int64_t prev_focus_id=app->inter.focus_id;
 int64_t next_edit_node=app->edit_cursor_init
  ? host_hmr_resolve_node(&app->mirror,&next.mirror,app->edit_node_id)
  : -1;
 size_t draft_cur_utf8=app->edit_cursor, draft_anc_utf8=app->edit_anchor;
 bool has_draft_cursor=false;
 for(size_t i=0;i<draft_count;i++){
  if(drafts[i].target_id>=0 && (next_edit_node==drafts[i].target_id || drafts[i].focused)){
   next_edit_node=drafts[i].target_id;
   draft_cur_utf8=drafts[i].cursor_utf8;
   draft_anc_utf8=drafts[i].anchor_utf8;
   has_draft_cursor=true;
   break;
  }
 }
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
 if(staged_native_hwnds){
  for(size_t i=0;i<app->native_hwnd_count;i++){
   app->native_hwnds[i].node_id=staged_native_hwnds[i].node_id;
   app->native_hwnds[i].props_generation=app->generation ^ 1u;
  }
  free(staged_native_hwnds);
 }
 if(slot_map){
  host_hmr_rebind_edit_slots(app,slot_map);
 } else {
  for(size_t i=0;i<app->native_edit_count;i++){
   int64_t mapped=host_hmr_resolve_node(&old_mirror,&app->mirror,app->native_edits[i].node_id);
   if(mapped>=0){
    for(size_t j=0;j<i;j++){
     if(app->native_edits[j].node_id==mapped){ mapped=-1; break; }
    }
   }
   app->native_edits[i].node_id=mapped;
  }
 }
 if(next_edit_node>=0){
  const LpMirrorNode *edit_mn=lp_mirror_get(&app->mirror,(uint32_t)next_edit_node);
  if(edit_mn&&edit_mn->kind==LP_NODE_INPUT){
   const char *val=edit_mn->value?edit_mn->value:"";
   app->edit_node_id=next_edit_node;
   app->edit_cursor=host_hmr_clamp_utf8_offset(val,has_draft_cursor?draft_cur_utf8:app->edit_cursor);
   app->edit_anchor=host_hmr_clamp_utf8_offset(val,has_draft_cursor?draft_anc_utf8:app->edit_anchor);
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
  if(host_hmr_has_unmounted_native_views(app)){
   host_relayout(app);
  } else {
   sync_native_hwnds(app);
   lpw_reconcile_native_edits(app);
  }
  host_hmr_restore_win_edit_state(app,drafts,draft_count,slot_map);
  if(app->inter.focus_id!=prev_focus_id){
   lpw_uia_notify_focus(app);
  }
 }
 free(slot_map);
 host_hmr_free_drafts(drafts,draft_count);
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
