#ifndef LAKEPORT_APPLE_NATIVE_MODEL_H
#define LAKEPORT_APPLE_NATIVE_MODEL_H
#include "../../../../lakeport-host/native/native_style_engine.h"
#include "../../../../lakeport-desktop/linux/layout_native.h"
#ifdef __cplusplus
extern "C" {
#endif
/* Shared C codec, canonical mirror and owning frames. No Swift semantic/style
 * decoder is involved. Model operations stay on their creating owner thread. */
typedef struct LpAppleModel LpAppleModel;
typedef struct LpAppleStyleCandidate LpAppleStyleCandidate;
typedef struct {
    LpEpoch epoch;
    uint32_t next_sequence,generation,commit,phase,readiness;
    uint64_t revision;
    bool accepted,request_pending;
} LpAppleClock;
LpAppleModel *lpam_create(LpEpoch,const LpNativeHostCallbacks *,LpViewport,
                         const uint8_t *stylesheet,size_t stylesheet_length,
                         LpNativeError *);
/* New protocol/semantic context; only immutable measurement configuration is
 * shared. It has no accepted mirror, frame, requests or command history. */
LpAppleModel *lpam_candidate(const LpAppleModel *,uint32_t reload,
                            const uint8_t *stylesheet,size_t length,LpNativeError *);
void lpam_free(LpAppleModel *);
bool lpam_clock(const LpAppleModel *,LpAppleClock *);
bool lpam_prepare_initialize(LpAppleModel *);
bool lpam_prepare_ack(LpAppleModel *);
bool lpam_prepare_drain(LpAppleModel *);
bool lpam_prepare_element(LpAppleModel *,uint32_t serial,const LpElementEvent *);
bool lpam_prepare_input(LpAppleModel *,uint32_t serial,const uint8_t *,size_t);
/* Current typed text capture: kind1=input,2=start,3=update,4=end;
 * sequence and origin are checked by the actual Lean renderer protocol. */
bool lpam_prepare_text_capture(LpAppleModel *,uint32_t serial,uint32_t kind,
                              uint32_t sequence,uint32_t origin,const uint8_t *,size_t);
bool lpam_prepare_named(LpAppleModel *,uint32_t message,const uint8_t *,size_t);
/* Pure transport admission using the actual shared request encoder. Does not
 * touch a live request/model/Lean context. 1=fits, 0=permanent input-budget
 * refusal, -1=temporary encoding/allocation failure. All request header numbers
 * are fixed-width words, so the size does not depend on the future sequence. */
int32_t lpam_named_response_fits(const uint8_t *,size_t,uint32_t input_capacity);
bool lpam_retry_capacity(LpAppleModel *);
/* Only before runtime entry or after the runtime's C preflight refusal. */
bool lpam_cancel_unexecuted_request(LpAppleModel *);
const uint8_t *lpam_request_bytes(const LpAppleModel *,size_t *length);
bool lpam_accept(LpAppleModel *,int32_t status,const uint8_t *,size_t,const uint8_t *,size_t,
                 char *error,size_t error_capacity);
bool lpam_reject(const LpAppleModel *,LpRejectX *);
size_t lpam_command_count(const LpAppleModel *);
const uint8_t *lpam_command(const LpAppleModel *,size_t index,size_t *length,
                            uint32_t *commit,uint32_t *command_index);
bool lpam_has_held_commands(const LpAppleModel *);
size_t lpam_held_command_count(const LpAppleModel *);
const uint8_t *lpam_held_command(const LpAppleModel *,size_t index,size_t *length);
bool lpam_has_native_views(const LpAppleModel *);
bool lpam_has_input_drafts(const LpAppleModel *);
bool lpam_frame_node_hmr_key(const LpNativeFrame *,int64_t node_id,
                             char *key_out,size_t key_capacity,bool *out_unique);
bool lpam_validate_live_native_views(const LpAppleModel *,char *error,size_t error_capacity);
bool lpam_stage_replacement_state(const LpAppleModel *old_model,LpAppleModel *cand_model,
                                  char *error,size_t error_capacity);
bool lpam_validate_live_input_drafts(const LpAppleModel *,char *error,size_t error_capacity);
size_t lpam_collect_mirror_draft_ids(const LpAppleModel *,uint32_t *out_ids,size_t max_ids);
bool lpam_inspect_input_control(const LpAppleModel *,uint32_t node_id,
                                char *key_out,size_t key_capacity,
                                const uint8_t **committed_out,size_t *committed_len,
                                const uint8_t **mirror_out,size_t *mirror_len,
                                bool *multiline_out,bool *password_out,
                                char *type_out,size_t type_capacity,
                                char *error,size_t error_capacity);
bool lpam_prepare_draft_target(const LpAppleModel *cand_model,const char *key,
                               bool expected_multiline,const char *expected_type,
                               uint32_t *target_id_out,char *error,size_t error_capacity);
bool lpam_verify_draft_applied(const LpAppleModel *cand_model,const char *key,
                               const uint8_t *expected_bytes,size_t expected_len,
                               bool expected_multiline,const char *expected_type,
                               char *error,size_t error_capacity);
LpNativeStatus lpam_build_frame(LpAppleModel *,double sample_time_ms,LpNativeMotionPolicy,LpNativeError *);
/* Each success transfers one retained frame reference to the caller. */
LpNativeFrame *lpam_acquire_frame(const LpAppleModel *);
LpAppleStyleCandidate *lpam_prepare_styles(LpAppleModel *,const uint8_t *,size_t,
                                          double,LpNativeMotionPolicy,LpNativeError *);
LpNativeFrame *lpam_acquire_style_frame(const LpAppleStyleCandidate *);
bool lpam_commit_styles(LpAppleModel *,LpAppleStyleCandidate *);
void lpam_free_styles(LpAppleStyleCandidate *);
/* Re-layout has the same prepare/commit path; it never changes a Lean context. */
LpAppleStyleCandidate *lpam_prepare_viewport(LpAppleModel *,LpViewport,
                                            double,LpNativeMotionPolicy,LpNativeError *);
/* Hybrid native-control state: hover/active/focus/drag, scroll offsets, and
 * registered <native-view> mount IDs fed into the canonical ABI5 C11 frame. */
bool lpam_set_interaction(LpAppleModel *,int64_t hover_id,int64_t active_id,
                          int64_t focus_id,int64_t dragging_id,int64_t drop_over_id);
bool lpam_set_scroll(LpAppleModel *,int64_t node_id,float scroll_x,float scroll_y);
bool lpam_clear_scrolls(LpAppleModel *);
bool lpam_set_native_mounts(LpAppleModel *,const uint32_t *ids,size_t count);
LpAppleStyleCandidate *lpam_prepare_relayout(LpAppleModel *,double,LpNativeMotionPolicy,LpNativeError *);
#ifdef __cplusplus
}
#endif
#endif
