/* Shared checked structural Terms and effect DataCodec values.
 * Resource bounds are admission limits, never truncation policies. */
#ifndef LAKEPORT_DATA_VALUE_H
#define LAKEPORT_DATA_VALUE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define LP_RAW_MAX_BYTES 2147483647u
#define LP_RAW_MAX_DEPTH 512u
#define LP_DATA_MAX_BYTES 1048576u
#define LP_DATA_MAX_DEPTH 32u
#define LP_DATA_MAX_NAT_BYTES 16u

typedef enum {
  LP_CODE_UNIT = 0,
  LP_CODE_BOOL = 1,
  LP_CODE_NAT = 2,
  LP_CODE_INT = 3,
  LP_CODE_STRING = 4,
  LP_CODE_BYTES = 5,
  LP_CODE_PROD = 6,
  LP_CODE_SUM = 7,
  LP_CODE_LIST = 8,
  LP_CODE_OPTION = 9,
  LP_CODE_HANDLE = 10,
  LP_CODE_NAMED = 11
} LpCodeTag;

typedef struct LpDataCode LpDataCode;
struct LpDataCode {
  LpCodeTag tag;
  LpDataCode *a;
  LpDataCode *b;
  uint8_t named_le[LP_DATA_MAX_NAT_BYTES];
  uint8_t named_len;
  uint8_t *named_bytes; /* standalone code: arbitrary-width canonical natural */
  size_t named_bytes_len;
};

typedef enum {
  LP_TERM_UNIT = 0,
  LP_TERM_BOOL_FALSE = 1,
  LP_TERM_BOOL_TRUE = 2,
  LP_TERM_NAT = 3,
  LP_TERM_INT_NONNEG = 4,
  LP_TERM_INT_NEG_M1 = 5,
  LP_TERM_STRING = 6,
  LP_TERM_BYTES = 7,
  LP_TERM_PAIR = 8,
  LP_TERM_LEFT = 9,
  LP_TERM_RIGHT = 10,
  LP_TERM_NIL = 11,
  LP_TERM_CONS = 12,
  LP_TERM_NONE = 13,
  LP_TERM_SOME = 14,
  LP_TERM_HANDLE = 15,
  LP_TERM_CTOR = 16
} LpTermTag;

typedef struct LpDataTerm LpDataTerm;
struct LpDataTerm {
  LpTermTag tag;
  uint8_t *nat_le;
  size_t nat_len;
  uint8_t *nat2_le;
  size_t nat2_len;
  uint8_t *blob;
  size_t blob_len;
  LpDataTerm *a;
  LpDataTerm *b;
  /* Handle fields when tag == LP_TERM_HANDLE */
  uint8_t h_nats[6][LP_DATA_MAX_NAT_BYTES];
  uint8_t h_lens[6];
  LpDataCode *h_code;
};

#endif
