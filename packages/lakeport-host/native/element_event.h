#ifndef LAKEPORT_ELEMENT_EVENT_H
#define LAKEPORT_ELEMENT_EVENT_H
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
/* Ordinals and payloads match Core.Element and Element.Structural.eventToTerm. */
typedef enum {
 LP_EVENT_CLICK, LP_EVENT_POINTER_DOWN, LP_EVENT_POINTER_MOVE, LP_EVENT_POINTER_UP,
 LP_EVENT_POINTER_CANCEL, LP_EVENT_KEY_DOWN, LP_EVENT_KEY_UP, LP_EVENT_FOCUS,
 LP_EVENT_BLUR, LP_EVENT_SCROLL, LP_EVENT_TOUCH_START, LP_EVENT_TOUCH_MOVE,
 LP_EVENT_TOUCH_END, LP_EVENT_TOUCH_CANCEL, LP_EVENT_PAN, LP_EVENT_PINCH, LP_EVENT_SWIPE,
 LP_EVENT_CHANGE, LP_EVENT_SUBMIT, LP_EVENT_CLOSE
} LpElementEventKind;
typedef struct { bool shift, control, alt, meta; } LpModifiers;
typedef struct { uint64_t pointer_id; int64_t x,y; uint64_t buttons,pressure; LpModifiers modifiers; } LpPointerData;
typedef struct LpElementEvent {
 LpElementEventKind kind;
 union {
  LpPointerData pointer;
  struct { const char *key,*code; size_t key_len,code_len; bool repeat; LpModifiers modifiers; } key;
  struct { int64_t x,y,delta_x,delta_y; } scroll;
  struct { const LpPointerData *contacts; size_t count; } touch;
  struct { int64_t x,y,delta_x,delta_y; uint64_t scale; } gesture;
  struct { const char *value; size_t value_len; } change;
 } data;
} LpElementEvent;
#endif
