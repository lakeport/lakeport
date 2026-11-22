#ifndef LAKEPORT_ELEMENT_VALUE_H
#define LAKEPORT_ELEMENT_VALUE_H
#include "data_value.h"
#ifdef __cplusplus
extern "C" {
#endif
/* Normalized discriminated DTO tree. Lists/records are flat vectors; content,
 * native values and policies are vectors headed by LP_ELEMENT_TAG (registry
 * numeric). Absence LP_ELEMENT_NONE differs from present empty
 * LP_ELEMENT_STRING. Integer magnitudes are arbitrary precision canonical
 * little endian; negative means -(magnitude+1). All returned nodes/spans owned.
 * const input Terms and DTO views borrowed for the call only. No JSON
 * parsing/serialization. Free only API-owned trees. Output slots must be
 * initialized NULL or own an API result. Success replaces and frees prior
 * output; every failure leaves prior output untouched. Contexts are call-local;
 * returned trees own their storage independently. Distinct contexts are
 * reentrant. Clone and validation accept unmodified API-owned DTOs, not
 * arbitrary trees. */
typedef enum {
  LP_ELEMENT_NONE,
  LP_ELEMENT_UNIT,
  LP_ELEMENT_BOOL,
  LP_ELEMENT_TAG,
  LP_ELEMENT_INTEGER,
  LP_ELEMENT_STRING,
  LP_ELEMENT_VECTOR
} LpElementValueKind;
typedef struct LpElementValue LpElementValue;
struct LpElementValue {
  LpElementValueKind kind;
  union {
    bool boolean;
    uint32_t tag;
    struct {
      unsigned char *ptr;
      size_t len;
      bool negative;
    } span;
    struct {
      LpElementValue **items;
      size_t count;
    } vector;
  } as;
};
typedef struct {
  size_t attempts, fail_at;
  const char *error;
} LpElementDecodeContext;

typedef struct {
  const unsigned char *data;
  size_t length;
} LpElementString;

typedef enum {
  LP_CONTENT_CONTAINER,
  LP_CONTENT_BUTTON,
  LP_CONTENT_INPUT,
  LP_CONTENT_IMAGE,
  LP_CONTENT_SVG,
  LP_CONTENT_NATIVE_VIEW,
  LP_CONTENT_TEXT,
  LP_CONTENT_LINK,
  LP_CONTENT_SELECT,
  LP_CONTENT_OPTION,
  LP_CONTENT_OPTGROUP,
  LP_CONTENT_LABEL,
  LP_CONTENT_FORM,
  LP_CONTENT_DIALOG,
  LP_CONTENT_HR
} LpElementContentKind;

/* Borrowed, length-bearing projections. Invalid kind/index returns NULL/false.
 * A present empty string remains distinct from absence. */
const LpElementValue *lp_element_value_at(const LpElementValue *, size_t);
bool lp_element_value_string(const LpElementValue *, LpElementString *);
bool lp_element_value_tag(const LpElementValue *, uint32_t *);
bool lp_element_string_equals(LpElementString, LpElementString);
bool lp_element_props_kind(const LpElementValue *, LpElementContentKind *);
bool lp_element_props_subscribed(const LpElementValue *, uint32_t event_kind);
bool lp_element_props_allows_children(const LpElementValue *);
const LpElementValue *lp_element_props_a11y(const LpElementValue *);
bool lp_element_router_title(const LpElementValue *, LpElementString *);
/* fail_at=0 disables injection; otherwise fail precisely that allocation. */
void lp_element_value_free(LpElementValue *);
bool lp_element_value_clone(LpElementDecodeContext *, const LpElementValue *,
                            LpElementValue **);
bool lp_element_props_decode(LpElementDecodeContext *, const LpDataTerm *,
                             LpElementValue **);
bool lp_element_native_decode(LpElementDecodeContext *, const LpDataTerm *,
                              LpElementValue **);
bool lp_element_event_decode(LpElementDecodeContext *, const LpDataTerm *,
                             LpElementValue **);
bool lp_element_policy_decode(LpElementDecodeContext *, const LpDataTerm *,
                              LpElementValue **);
/* Validate full committed witness plus mount compatibility and node existence.
 * Precondition: inputs are unmodified successful decoder results of the named
 * type (props/props/policy); arbitrary hand-built DTOs are not accepted views.
 * Borrowed decoded DTO inputs; no mutation or platform setters. */
bool lp_element_update_validate(LpElementDecodeContext *,
                                const LpElementValue *old_props,
                                const LpElementValue *new_props,
                                const LpElementValue *policy, bool node_exists);
#ifdef __cplusplus
}
#endif
#endif
