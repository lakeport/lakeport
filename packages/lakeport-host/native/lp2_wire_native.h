/*
 * Lakeport Desktop (Linux C11) — Wire2, structural DataCodec values, and
 * ViewMirror
 *
 * Canonical C11 native implementation of:
 *   - LPRT RawFrame (magic 0x5452504C, version 2, schema 3)
 *   - 32-bit LE word Pack
 *   - Request2 encoder (initialize, typed element capture/edit, ack, named,
 * drain, retire)
 *   - Reply2 decoder (0x2600 header, 0x2610..0x261b ops, 0x2620 presented,
 * 0x2630 metadata, 0x2640 appInfo)
 *   - Snapshot held frame decoder (0x2700 header, 0x2701 released command
 * blobs)
 *   - RejectX 0x2500 refusal decoder (capacity grow-and-retry)
 *   - LPDT v1 DataCodec encoder/decoder (moduleEpoch = 0 & moduleEpoch = 1
 * Typed Host Effects)
 *   - ViewMirror with a derived CSS query projection
 */
#ifndef LAKEPORT_LP2_WIRE_NATIVE_H
#define LAKEPORT_LP2_WIRE_NATIVE_H

#include "data_value.h"
#include "element_value.h"
#include "json_mini.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifdef LP_WIRE_TEST_HOOKS
void lp_wire_test_fail_allocation(size_t at);
size_t lp_wire_test_allocation_attempts(void);
#endif

/* ---- Wire2 Magic & Tags
 * ---------------------------------------------------------------------- */
#define LP_RAW_MAGIC 0x5452504Cu /* "LPRT" */
#define LP_FRAME_VERSION 2u
#define LP_SCHEMA_VERSION 3u
#define LP_REJECTX_BYTES 56u

#define LP_DATA_MAGIC 0x5444504Cu /* "LPDT" */
#define LP_DATA_VERSION 1u

#define LP_TAG_CAPTURE 0x2400u
#define LP_TAG_ACK 0x2401u
#define LP_TAG_PRES_FAILED 0x2402u
#define LP_TAG_RECOVER 0x2403u
#define LP_TAG_NAMED 0x2404u
#define LP_TAG_DRAIN 0x2405u
#define LP_TAG_RETIRE 0x2406u
#define LP_TAG_INITIALIZE 0x2407u

#define LP_TAG_REJECTX 0x2500u

#define LP_TAG_HEADER 0x2600u
#define LP_TAG_CREATE_TEXT 0x2610u
#define LP_TAG_REMOVE 0x2614u
#define LP_TAG_PLACE 0x2615u
#define LP_TAG_SET_TEXT 0x2616u
#define LP_TAG_CREATE_ELEMENT 0x261au
#define LP_TAG_SET_ELEMENT 0x261bu
#define LP_TAG_PRESENTED 0x2620u
#define LP_TAG_METADATA 0x2630u
#define LP_TAG_APP_INFO 0x2640u

#define LP_TAG_SNAP_HEADER 0x2700u
#define LP_TAG_SNAP_IMAGE 0x2701u

/* Inbound Named Message IDs */
#define LP_NAMED_SAVE_ACK 1u
#define LP_NAMED_DRAG_DROP 2u
#define LP_NAMED_NAVIGATE 3u
#define LP_NAMED_BACK 4u
#define LP_NAMED_EFFECT_RESP 5u

/* Capture Event Kinds */
#define LP_CAPTURE_CLICK 0u
#define LP_CAPTURE_INPUT 1u

/* Interaction flags in the derived CSS query view. */
#define LP_LPST_FLAG_DRAGGABLE 1u
#define LP_LPST_FLAG_DROP_TARGET 2u
#define LP_LPST_FLAG_MULTILINE 4u

/* ---- Byte Buffer Helper
 * ---------------------------------------------------------------------- */
typedef struct {
  uint8_t *data;
  size_t len;
  size_t cap;
} LpByteBuf;

void lp_buf_init(LpByteBuf *b);
void lp_buf_free(LpByteBuf *b);
bool lp_buf_reserve(LpByteBuf *b, size_t extra);
bool lp_buf_push_u8(LpByteBuf *b, uint8_t v);
bool lp_buf_push_u16(LpByteBuf *b, uint16_t v);
bool lp_buf_push_u32(LpByteBuf *b, uint32_t v);
bool lp_buf_push_bytes(LpByteBuf *b, const uint8_t *src, size_t n);

/* Strict UTF-8 check (rejects surrogates, overlongs, > U+10FFFF) */
bool lp_utf8_valid(const uint8_t *s, size_t len);

/* ---- Epoch
 * -----------------------------------------------------------------------------------
 */
typedef struct {
  uint32_t owner;
  uint32_t lifetime;
  uint32_t reload;
} LpEpoch;

static inline bool lp_epoch_eq(LpEpoch a, LpEpoch b) {
  return a.owner == b.owner && a.lifetime == b.lifetime && a.reload == b.reload;
}

/* ---- RawFrame (LPRT)
 * ------------------------------------------------------------------------- */
typedef struct {
  char *str;
  size_t len;
} LpSpanStr;

typedef struct LpDataCode LpDataCode;
typedef struct LpDataTerm LpDataTerm;
typedef struct {
  uint32_t tag;
  uint32_t *numbers;
  size_t num_count;
  LpSpanStr *texts;
  size_t text_count;
  LpDataTerm *payload; /* owned by decoded frame; borrowed during encode */
} LpRawRecord;

typedef struct {
  uint32_t schema_version;
  LpRawRecord *records;
  size_t record_count;
} LpRawFrame;

void lp_raw_frame_free(LpRawFrame *f);
bool lp_raw_decode(const uint8_t *bytes, size_t len, LpRawFrame *out, char *err,
                   size_t err_cap);
bool lp_raw_encode(uint32_t schema_version, const LpRawRecord *records,
                   size_t count, LpByteBuf *out);
int64_t lp_raw_frame_extent(const uint8_t *bytes, size_t len);

/* ---- Request2 Encoders
 * ----------------------------------------------------------------------- */
bool lp_req2_encode_initialize(LpEpoch ep, uint32_t seq, LpByteBuf *out);
bool lp_req2_encode_drain(LpEpoch ep, uint32_t seq, LpByteBuf *out);
bool lp_req2_encode_retire(LpEpoch ep, uint32_t seq, LpByteBuf *out);
bool lp_req2_encode_ack(LpEpoch ep, uint32_t seq, uint32_t generation,
                        uint32_t commit, LpByteBuf *out);
bool lp_req2_encode_capture(LpEpoch ep, uint32_t seq, uint32_t captured_gen,
                            uint32_t serial, uint32_t kind, uint32_t comp_seq,
                            uint32_t origin, const char *text, size_t text_len,
                            LpByteBuf *out);
bool lp_req2_encode_named(LpEpoch ep, uint32_t seq, uint32_t message_id,
                          const uint8_t *payload, size_t payload_len,
                          LpByteBuf *out);

/* ---- Reply2 Decoder
 * -------------------------------------------------------------------------- */
typedef enum {
  LP_OUTCOME_NO_COMMIT = 0,
  LP_OUTCOME_COMMITTED = 1,
  LP_OUTCOME_PRESENTED = 2,
  LP_OUTCOME_REMOUNTING = 3,
  LP_OUTCOME_RETIRED = 4
} LpOutcome;

typedef enum {
  LP_PHASE_IDLE = 0,
  LP_PHASE_AWAIT_ACK = 1,
  LP_PHASE_AWAIT_REMOUNT_ACK = 2,
  LP_PHASE_RETIRED = 3
} LpPhase;

typedef enum {
  LP_READY_ACCEPT_EXTERNAL = 0,
  LP_READY_DRAIN_OBSERVER = 1,
  LP_READY_HALTED = 2
} LpReadiness;

typedef struct {
  bool present;
  uint32_t commit_id;
  uint32_t count;
} LpSummary;

typedef struct {
  LpOutcome outcome;
  uint32_t no_commit_reason;
  LpEpoch epoch;
  uint32_t generation;
  uint32_t host_delivery_commit;
  uint32_t next_transport_seq;
  LpPhase phase;
  uint32_t released_through;
  LpSummary held;
  LpSummary undispatched;
  bool input_consumed;
  LpReadiness readiness;
} LpReplyHeader;

typedef enum {
  LP_OP_CREATE_TEXT = 0,
  LP_OP_REMOVE,
  LP_OP_PLACE,
  LP_OP_SET_TEXT,
  LP_OP_CREATE_ELEMENT,
  LP_OP_SET_ELEMENT
} LpOpKind;

/* Canonical semantic operation name; NULL for an invalid enum value. */
const char *lp_op_kind_name(LpOpKind kind);

typedef struct {
  LpElementValue *element; /* owned complete committed semantic props */
  LpElementValue
      *value_write; /* setElement only: checked preserve/write witness */
  LpOpKind kind;
  uint32_t id;
  bool enabled;
  bool has_parent;
  uint32_t parent;
  uint32_t index;
  char *label;
  size_t label_len; /* UTF-8 bytes, including embedded NUL; pointer has a
                       trailing sentinel. */
  char *value;
  size_t value_len;
  char *error;
  size_t error_len; /* error == NULL and length 0 means absent; non-NULL length
                       0 means present-empty. */
} LpReplyOp;

typedef struct {
  uint32_t commit_id;
  uint32_t index;
  uint8_t *bytes;
  size_t len;
} LpPresented;

/* Enums follow canonical Reply2 codes. */
typedef enum { LP_METADATA_APP = 0, LP_METADATA_LEGACY = 1 } LpMetadataKind;
typedef enum {
  LP_DISPOSITION_EXTERNAL,
  LP_DISPOSITION_OBSERVER,
  LP_DISPOSITION_ADMIN_CONSUMED,
  LP_DISPOSITION_SKIPPED,
  LP_DISPOSITION_REJECTED,
  LP_DISPOSITION_DEFERRED,
  LP_DISPOSITION_HALTED,
  LP_DISPOSITION_HOST_REJECTED
} LpDisposition;
typedef enum {
  LP_LEGACY_ACCEPTED,
  LP_LEGACY_DENIED,
  LP_LEGACY_NO_HANDLER
} LpLegacyMetadata;
typedef enum {
  LP_SUBJECT_NONE,
  LP_SUBJECT_OLD_LIVE,
  LP_SUBJECT_TENTATIVE
} LpDiagnosticSubject;
typedef enum {
  LP_DIAGNOSTIC_DOMAIN,
  LP_DIAGNOSTIC_SUBSCRIPTION,
  LP_DIAGNOSTIC_REJECTED,
  LP_DIAGNOSTIC_SEMANTIC,
  LP_DIAGNOSTIC_FUEL,
  LP_DIAGNOSTIC_SCHEMA,
  LP_DIAGNOSTIC_INVALID_VIEW,
  LP_DIAGNOSTIC_RESOURCE
} LpDiagnosticCategory;
typedef enum { LP_APP_PUBLIC_ONLY, LP_APP_COORDINATOR } LpAppMode;
typedef struct {
  uint32_t graph_epoch, module_epoch, namespace_id, owner, index, generation;
  LpDataCode *output_code;
} LpOldLive;
typedef struct {
  LpDiagnosticCategory category;
  uint32_t detail, step;
  LpDiagnosticSubject subject; /* 0 none, 1 oldLive, 2 tentative */
  uint32_t tentative_index;
  LpOldLive old_live;
} LpDiagnostic;
typedef struct {
  LpMetadataKind kind; /* 0 app, 1 legacy */
  LpDisposition disposition;
  LpLegacyMetadata legacy;
  bool has_diagnostic;
  LpDiagnostic diagnostic;
} LpReplyMetadata;
typedef struct {
  LpAppMode mode; /* 0 publicOnly, 1 coordinator */
  uint8_t *descriptor;
  size_t descriptor_len;
} LpReplyAppInfo;

typedef struct {
  LpReplyHeader header;
  LpReplyOp *ops;
  size_t op_count;
  LpPresented *presented;
  size_t presented_count;
  bool has_metadata;
  bool has_app_info;
  LpReplyMetadata metadata;
  LpReplyAppInfo app_info;
} LpReplyMessage;

void lp_reply2_free(LpReplyMessage *m);
/* Optional C-string-only platform preflight, before mirror/header publication.
 */
/* Borrowed, unmodified decoded props only. Native business properties remain
 * length-bearing. On refusal field receives a static diagnostic label. */
bool lp_props_require_c_strings(const LpElementValue *,const char **field);
bool lp_reply_require_c_strings(const LpReplyMessage *, char *err,
                                size_t err_cap);
/* Parses once, then admits the same semantic header/command invariants as
 * Reply2.check. A successful result is suitable for subsequent transactional
 * host admission; raw structural frames alone are not semantic messages. */
bool lp_reply2_decode(const uint8_t *bytes, size_t len, LpReplyMessage *out,
                      char *err, size_t err_cap);

/* ---- Snapshot (Held) Decoder
 * ----------------------------------------------------------------- */
typedef struct {
  uint8_t *bytes;
  size_t len;
} LpBlob;

typedef struct {
  LpEpoch host_epoch;
  uint32_t request_seq;
  uint32_t generation;
  uint32_t presentation_commit;
  uint32_t app_commit;
  uint32_t count;
  uint32_t image_bytes;
  LpBlob *images;
  size_t image_count;
} LpSnapshot;

void lp_snapshot_free(LpSnapshot *s);
bool lp_snapshot_decode(const uint8_t *bytes, size_t len, LpSnapshot *out,
                        char *err, size_t err_cap);
/* Validate decoded packet metadata before installing any host state. NULL means
 * absent snapshot; a present empty snapshot still binds its presentation clock.
 * app_commit belongs to the application and is independent of presentation. */
bool lp_reply_validate_binding(const LpReplyMessage *, const LpSnapshot *,
                               LpEpoch expected, uint32_t request_seq,
                               char *err, size_t err_cap);

/* ---- RejectX (0x2500) Decoder
 * ---------------------------------------------------------------- */
typedef struct {
  uint32_t kind; /* 9 == capacity */
  uint32_t code;
  uint32_t need_public; /* field a when kind == 9 */
  uint32_t need_held;   /* field b when kind == 9 */
  bool is_capacity;
} LpRejectX;

bool lp_rejectx_decode(const uint8_t *bytes, size_t len, LpRejectX *out,
                       char *err, size_t err_cap);
/* True iff raw Wire2 request bytes carry a single LP_TAG_DRAIN record. */
bool lp_request2_is_drain(const uint8_t *bytes, size_t len);
/* Format a human-readable refusal explanation into buf (NUL-terminated).
 * For commandTooMany (kind 4) and commandTotalTooLarge (kind 7), names the
 * exact StyledApp.profile.* field, default, override syntax, and docs slug. */
size_t lp_rejectx_describe(const LpRejectX *rx, bool is_drain, char *buf,
                           size_t cap);

/* ---- Read-only CSS query projection of complete semantic props
 * ------------------------------ */
typedef struct {
  char *key;
  char *val;
} LpKeyVal;

typedef struct {
  uint32_t node_id;
  uint8_t tag_kind;
  uint8_t flags;
  uint32_t drag_payload_id;
  uint32_t drop_zone_id;
  char *class_name;
  char *placeholder;
  size_t class_name_len, placeholder_len;
  char **classes;
  size_t class_count;
  LpKeyVal *vars;
  size_t var_count;
  LpKeyVal *attrs;
  size_t attr_count;
} LpNodeStyle;

void lp_node_style_free(LpNodeStyle *s);
const char *lp_node_style_attr(const LpNodeStyle *s, const char *name);
bool lp_node_style_has_class(const LpNodeStyle *s, const char *cls);
LpNodeStyle *lp_node_style_project(uint32_t node_id,
                                   const LpElementValue *props);

/* ---- LPDT v1 DataCodec & Typed Host Effects
 * -------------------------------------------------- */

typedef struct {
  uint8_t module_epoch_le[LP_DATA_MAX_NAT_BYTES];
  uint8_t module_epoch_len;
  LpDataCode *code;
  LpDataTerm *term;
} LpDataPayload;

void lp_data_code_free(LpDataCode *code);
bool lp_data_code_decode(const uint8_t *bytes, size_t len, LpDataCode **out,
                         char *err, size_t err_cap);

void lp_data_payload_free(LpDataPayload *p);
bool lp_data_decode(const uint8_t *bytes, size_t len, LpDataPayload *out,
                    char *err, size_t err_cap);
/* Validates canonical magnitudes, UTF-8, depth<=32, natural widths<=16 and
 * complete LPDT size<=1 MiB before publication. Appends atomically: every
 * failure preserves the caller's initialized output buffer exactly. */
bool lp_data_encode(const LpDataPayload *p, LpByteBuf *out, char *err,
                    size_t err_cap);
bool lp_nat_to_u64(const uint8_t *le, size_t len, uint64_t *out);
uint8_t lp_u64_to_nat(uint64_t v, uint8_t out_le[LP_DATA_MAX_NAT_BYTES]);

/* High-level moduleEpoch = 0 codecs */
bool lp_codec_peek_module_epoch(const uint8_t *bytes, size_t len,
                                uint64_t *out_epoch);
bool lp_codec_decode_save_cmd(const uint8_t *bytes, size_t len,
                              uint64_t *out_rev);
bool lp_codec_encode_save_ack(uint64_t rev, LpByteBuf *out);
bool lp_codec_encode_drag_drop(uint64_t drag_payload_id, uint64_t drop_zone_id,
                               LpByteBuf *out);
bool lp_codec_encode_navigate(const char *url, LpByteBuf *out);
bool lp_codec_encode_back(LpByteBuf *out);

/* High-level moduleEpoch = 1 Typed Host Effects (LakeportEffects) */
typedef struct {
  uint64_t op_tag; /* 1=httpGet, 2=httpPost, 3=kvGet, 4=kvSet, 5=kvDelete,
                      6=sleepMs, 7=clipboardWrite, 8=haptic */
  uint64_t req_id;
  char *arg1;
  char *arg2;
  /* Exact UTF-8 byte spans; trailing NUL is convenience, not a length.
   * Legacy aggregate initializers leave metadata UNKNOWN, not known-empty.
   * Internal layout change: rebuild all native consumers together. */
  size_t arg1_len;
  size_t arg2_len;
  bool arg_lengths_known;
} LpEffectReq;

void lp_effect_req_free(LpEffectReq *r);
/* Deep-copy known spans, including embedded NUL. Unknown/invalid metadata,
 * overflow or allocation failure returns false with zeroed out. out must not
 * own allocations or alias src; self-clone rejects without modifying src.
 * Successful copies own their buffers and are released by lp_effect_req_free.
 */
bool lp_effect_req_clone(LpEffectReq *out, const LpEffectReq *src);
bool lp_codec_decode_effect_req(const uint8_t *bytes, size_t len,
                                LpEffectReq *out);
typedef enum {
  LP_COMMAND_EFFECT, LP_COMMAND_SAVE, LP_COMMAND_MALFORMED,
  LP_COMMAND_UNSUPPORTED, LP_COMMAND_UNREPRESENTABLE, LP_COMMAND_INVALID_EFFECT
} LpCommandAdmission;
bool lp_effect_req_native_admissible(const LpEffectReq *r);
LpCommandAdmission lp_codec_classify_command(const uint8_t *, size_t,
                                             LpEffectReq *, uint64_t *);
/* Atomic, exact UTF-8 span including NUL; complete encoded frame <= EffectLimit
 * (1 MiB). KV/clipboard/haptic typed status/body rules are checked before
 * encoding. The Lean decoder admits compound response payload semantics. */
bool lp_codec_encode_effect_resp(uint64_t kind_tag, uint64_t req_id,
                                 uint64_t status_or_found, const char *payload,
                                 size_t payload_len, LpByteBuf *out);

#include "element_event.h"
const char *lp_element_event_name(LpElementEventKind kind);
bool lp_req2_encode_element_capture(LpEpoch epoch, uint32_t seq,
                                    uint32_t generation, uint32_t serial,
                                    const LpElementEvent *event,
                                    LpByteBuf *out);
const char *lp_element_attr(const LpElementValue *props, const char *name);
const LpElementValue *lp_element_native_properties(const LpElementValue *props);
/* ---- ViewMirror -------------------------------------------------------------
 */
typedef enum {
  LP_NODE_GROUP = 0,
  LP_NODE_TEXT = 1,
  LP_NODE_BUTTON = 2,
  LP_NODE_INPUT = 3
} LpMirrorNodeKind;

typedef struct LpMirrorNode {
  uint32_t id;
  LpMirrorNodeKind kind;
  uint32_t born_generation, last_value_write_generation;
  bool has_parent;
  uint32_t parent_id;
  uint32_t *children;
  size_t child_count;
  size_t child_cap;
  bool enabled;
  char *label;
  size_t label_len; /* UTF-8 bytes, including embedded NUL; pointer has a
                       trailing sentinel. */
  char *value;
  size_t value_len;
  char *error;
  size_t error_len;
  LpElementValue *element; /* owned complete committed props */
  LpNodeStyle
      *style; /* immutable derived CSS query cache, rebuilt from element */
} LpMirrorNode;

typedef struct {
  uint32_t generation;
  LpMirrorNode **buckets;
  size_t bucket_cap;
  size_t count;
  uint32_t
      *root_ids; /* semantic root order, including explicit root placements */
  size_t root_count, root_cap;
  uint32_t *router_ids; /* typed derived index, insertion order; no per-commit node scan */
  size_t router_count, router_cap;
  uint64_t revision; /* monotonic process-unique structural/content mutation revision */
} LpViewMirror;

bool lp_mirror_clone(LpViewMirror *out, const LpViewMirror *src, char *err,
                     size_t err_cap);
bool lp_mirror_install_reply(LpViewMirror *m, const LpReplyMessage *r,
                             bool reset, char *err, size_t err_cap);
void lp_mirror_init(LpViewMirror *m);
void lp_mirror_free(LpViewMirror *m);
void lp_mirror_reset(LpViewMirror *m);
LpMirrorNode *lp_mirror_get(const LpViewMirror *m, uint32_t id);
bool lp_mirror_apply_op(LpViewMirror *m, const LpReplyOp *op, char *err,
                        size_t err_cap);

/* Collects root node IDs in semantic placement order;
 * caller frees *out_ids */
size_t lp_mirror_roots(const LpViewMirror *m, uint32_t **out_ids);

/* Host observation updates physical text only; bytes may alias the old value. */
bool lp_mirror_observe_input(LpViewMirror *, uint32_t, uint32_t, const uint8_t *, size_t, char *, size_t);

#ifdef __cplusplus
}
#endif


#endif /* LAKEPORT_LP2_WIRE_NATIVE_H */

