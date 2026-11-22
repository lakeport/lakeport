#include "../lp2_wire_native.h"
#include "complete_element_fixture.h"
#include <stdio.h>

static LpElementValue *decode_props(LpDataTerm *term) {
  LpElementDecodeContext context = {0};
  LpElementValue *value = NULL;
  assert(lp_element_props_decode(&context, term, &value));
  tf(term);
  return value;
}
static LpElementValue *decode_policy(LpDataTerm *term) {
  LpElementDecodeContext context = {0};
  LpElementValue *value = NULL;
  assert(lp_element_policy_decode(&context, term, &value));
  tf(term);
  return value;
}
static LpDataTerm *input_with(const char *value, unsigned mode) {
  return ct(3, 2, R(s(value), unit(), none(), s("placeholder"), nat(mode)));
}
static void install(LpViewMirror *mirror, LpReplyOp *ops, size_t count,
                    bool expected) {
  LpReplyMessage reply = {0};
  reply.ops = ops;
  reply.op_count = count;
  char error[128] = {0};
  assert(lp_mirror_install_reply(mirror, &reply, false, error, sizeof error) ==
         expected);
  if (!expected)
    assert(error[0]);
}
static void assert_roots(LpViewMirror *mirror, const uint32_t *ids,
                         size_t count) {
  uint32_t *actual = NULL;
  assert(lp_mirror_roots(mirror, &actual) == count);
  assert(!count || !memcmp(actual, ids, count * sizeof(*ids)));
  free(actual);
}
static void input_policy(void) {
  LpViewMirror mirror;
  lp_mirror_init(&mirror);
  LpReplyOp create = {
      .kind = LP_OP_CREATE_ELEMENT,
      .id = 3,
      .element = decode_props(props(input_with("committed", 0), none()))};
  install(&mirror, &create, 1, true);
  LpMirrorNode *node = lp_mirror_get(&mirror, 3);
  assert(node && node->value_len == 9 && !memcmp(node->value, "committed", 9));
  free(node->value);
  node->value = malloc(9);
  assert(node->value);
  memcpy(node->value, "physical", 9);
  node->value_len = 8;
  LpReplyOp update = {.kind = LP_OP_SET_ELEMENT,
                      .id = 3,
                      .element =
                          decode_props(props(input_with("server", 0), none())),
                      .value_write = decode_policy(ct(5, 0, unit()))};
  install(&mirror, &update, 1, true);
  node = lp_mirror_get(&mirror, 3);
  assert(node->value_len == 8 && !memcmp(node->value, "physical", 8));
  LpElementString committed;
  assert(lp_element_value_string(
      lp_element_value_at(lp_element_value_at(node->element, 0), 1),
      &committed));
  assert(committed.length == 6 && !memcmp(committed.data, "server", 6));
  lp_element_value_free(update.value_write);
  update.value_write = decode_policy(ct(5, 1, s("mismatch")));
  LpElementValue *before = node->element;
  install(&mirror, &update, 1, false);
  assert(lp_mirror_get(&mirror, 3)->element == before);
  lp_element_value_free(update.value_write);
  update.value_write = decode_policy(ct(5, 1, s("server")));
  install(&mirror, &update, 1, true);
  node = lp_mirror_get(&mirror, 3);
  assert(node->value_len == 6 && !memcmp(node->value, "server", 6));
  /* A changed input mode requires a semantic remount, never a silent replace.
   */
  lp_element_value_free(update.element);
  update.element = decode_props(props(input_with("server", 1), none()));
  before = node->element;
  install(&mirror, &update, 1, false);
  assert(lp_mirror_get(&mirror, 3)->element == before);
  /* A failed later operation discards an earlier valid staged change. */
  lp_element_value_free(update.element);
  update.element = decode_props(props(input_with("later", 0), none()));
  lp_element_value_free(update.value_write);
  update.value_write = decode_policy(ct(5, 1, s("later")));
  LpReplyOp batch[] = {
      update,
      {.kind = LP_OP_PLACE, .id = 3, .has_parent = true, .parent = 999}};
  install(&mirror, batch, 2, false);
  node = lp_mirror_get(&mirror, 3);
  assert(node->element == before && node->value_len == 6 &&
         !memcmp(node->value, "server", 6));
  lp_element_value_free(create.element);
  lp_element_value_free(update.element);
  lp_element_value_free(update.value_write);
  lp_mirror_free(&mirror);
}
static void roots_sparse_and_cycles(void) {
  LpViewMirror mirror;
  lp_mirror_init(&mirror);
  LpElementValue *div = decode_props(props(ct(3, 0, nat(0)), none()));
  LpReplyOp creates[] = {{.kind = LP_OP_CREATE_ELEMENT, .id = UINT32_MAX, .element = div},
                         {.kind = LP_OP_CREATE_ELEMENT, .id = 7, .element = div},
                         {.kind = LP_OP_CREATE_ELEMENT, .id = 0, .element = div}};
  install(&mirror, creates, 3, true);
  lp_element_value_free(div);
  assert(mirror.bucket_cap == 16);
  assert_roots(&mirror, (uint32_t[]){UINT32_MAX, 7, 0}, 3);
  LpReplyOp op = {.kind = LP_OP_PLACE, .id = 0, .index = 0};
  install(&mirror, &op, 1, true);
  assert_roots(&mirror, (uint32_t[]){0, UINT32_MAX, 7}, 3);
  op = (LpReplyOp){.kind = LP_OP_PLACE,
                   .id = 7,
                   .has_parent = true,
                   .parent = UINT32_MAX,
                   .index = 0};
  install(&mirror, &op, 1, true);
  op = (LpReplyOp){.kind = LP_OP_PLACE,
                   .id = UINT32_MAX,
                   .has_parent = true,
                   .parent = 7,
                   .index = 0};
  install(&mirror, &op, 1, false);
  assert_roots(&mirror, (uint32_t[]){0, UINT32_MAX}, 2);
  assert(lp_mirror_get(&mirror, UINT32_MAX)->children[0] == 7);
  /* Parent/self and post-detach placement bounds reject without mutation. */
  op = (LpReplyOp){.kind = LP_OP_PLACE,
                   .id = 7,
                   .has_parent = true,
                   .parent = 7,
                   .index = 0};
  install(&mirror, &op, 1, false);
  op = (LpReplyOp){.kind = LP_OP_PLACE,
                   .id = 7,
                   .has_parent = true,
                   .parent = UINT32_MAX,
                   .index = 1};
  install(&mirror, &op, 1, false);
  assert(lp_mirror_get(&mirror, UINT32_MAX)->child_count == 1);
  op = (LpReplyOp){.kind = LP_OP_REMOVE, .id = UINT32_MAX};
  install(&mirror, &op, 1, true);
  assert(!lp_mirror_get(&mirror, UINT32_MAX) && !lp_mirror_get(&mirror, 7));
  assert(lp_mirror_get(&mirror, 0) && mirror.count == 1);
  assert_roots(&mirror, (uint32_t[]){0}, 1);
  lp_mirror_free(&mirror);
}
static void deep_removal_and_hash_churn(void) {
  LpViewMirror mirror;
  lp_mirror_init(&mirror);
  char error[128];
  const uint32_t count = 6000;
  LpElementValue *div = decode_props(props(ct(3, 0, nat(0)), none()));
  for (uint32_t i = 0; i < count; ++i) {
    LpReplyOp create = {.kind = LP_OP_CREATE_ELEMENT, .element = div,
                        .id = UINT32_MAX - i * 65537u};
    assert(lp_mirror_apply_op(&mirror, &create, error, sizeof error));
    if (i) {
      LpReplyOp place = {.kind = LP_OP_PLACE,
                         .id = create.id,
                         .has_parent = true,
                         .parent = UINT32_MAX - (i - 1) * 65537u};
      assert(lp_mirror_apply_op(&mirror, &place, error, sizeof error));
    }
  }
  lp_element_value_free(div);
  assert(mirror.count == count && mirror.root_count == 1);
  LpReplyOp remove = {.kind = LP_OP_REMOVE, .id = UINT32_MAX};
  assert(lp_mirror_apply_op(&mirror, &remove, error, sizeof error));
  assert(mirror.count == 0 && mirror.root_count == 0);
  for (uint32_t i = 0; i < count; ++i)
    assert(!lp_mirror_get(&mirror, UINT32_MAX - i * 65537u));
  lp_mirror_free(&mirror);
}
static void allocation_rollback(void) {
  LpViewMirror mirror;
  lp_mirror_init(&mirror);
  LpReplyOp create = {.kind = LP_OP_CREATE_ELEMENT,
                      .id = 9,
                      .element =
                          decode_props(props(input_with("before", 0), none()))};
  install(&mirror, &create, 1, true);
  LpReplyOp update = {.kind = LP_OP_SET_ELEMENT,
                      .id = 9,
                      .element =
                          decode_props(props(input_with("after", 0), none())),
                      .value_write = decode_policy(ct(5, 1, s("after")))};
  char error[128];
  LpReplyMessage reply = {.ops = &update, .op_count = 1};
  LpViewMirror probe = {0};
  assert(lp_mirror_clone(&probe, &mirror, error, sizeof error));
  lp_wire_test_fail_allocation(0);
  assert(lp_mirror_install_reply(&probe, &reply, false, error, sizeof error));
  size_t count = lp_wire_test_allocation_attempts();
  lp_mirror_free(&probe);
  LpMirrorNode *prior = lp_mirror_get(&mirror, 9);
  LpMirrorNode **buckets = mirror.buckets;
  uint32_t *roots = mirror.root_ids;
  for (size_t i = 1; i <= count; ++i) {
    lp_wire_test_fail_allocation(i);
    assert(
        !lp_mirror_install_reply(&mirror, &reply, false, error, sizeof error));
    assert(lp_mirror_get(&mirror, 9) == prior && mirror.buckets == buckets &&
           mirror.root_ids == roots && mirror.root_count == 1 &&
           mirror.count == 1);
    assert(prior->value_len == 6 && !memcmp(prior->value, "before", 6));
  }
  lp_wire_test_fail_allocation(0);
  printf("transaction allocation sweep: %zu failure points\n", count);
  lp_element_value_free(create.element);
  lp_element_value_free(update.element);
  lp_element_value_free(update.value_write);
  lp_mirror_free(&mirror);
}
static void wide_touch_request(void) {
  const size_t count = 10001;
  LpPointerData *contacts = calloc(count, sizeof(*contacts));
  assert(contacts);
  for (size_t i = 0; i < count; ++i) {
    contacts[i].pointer_id = i;
    contacts[i].x = (int64_t)i;
    contacts[i].y = -(int64_t)i;
    contacts[i].pressure = 1000;
  }
  LpElementEvent event = {.kind = LP_EVENT_TOUCH_MOVE};
  event.data.touch.contacts = contacts;
  event.data.touch.count = count;
  LpByteBuf bytes = {0};
  assert(lp_req2_encode_element_capture((LpEpoch){1, 2, 3}, 4, 5, 6, &event,
                                        &bytes));
  LpRawFrame frame = {0};
  char error[128];
  assert(lp_raw_decode(bytes.data, bytes.len, &frame, error, sizeof error));
  assert(frame.schema_version == 3 && frame.record_count == 1);
  LpElementDecodeContext context = {0};
  LpElementValue *decoded = NULL;
  assert(lp_element_event_decode(&context, frame.records[0].payload, &decoded));
  const LpElementValue *points = lp_element_value_at(decoded, 1);
  assert(points->as.vector.count == count);
  const LpElementValue *last = lp_element_value_at(points, count - 1);
  const LpElementValue *id = lp_element_value_at(last, 0);
  assert(id->kind == LP_ELEMENT_INTEGER && id->as.span.len == 2 &&
         id->as.span.ptr[0] == 0x10 && id->as.span.ptr[1] == 0x27);
  lp_element_value_free(decoded);
  lp_raw_frame_free(&frame);
  lp_buf_free(&bytes);
  free(contacts);
}
static LpElementValue *router_props(const char *url) {
  LpDataTerm *p=props(ct(3,0,nat(0)),none()),*field=p->a;
  for(size_t i=0;i<4;++i)field=field->b;
  tf(field->a);field->a=url?some(R(s(url),node(LP_TERM_BOOL_TRUE))):none();
  return decode_props(p);
}
static void router_registry(void) {
  LpViewMirror mirror={0};
  LpReplyOp creates[]={{.kind=LP_OP_CREATE_ELEMENT,.id=17,.element=router_props("/a?q=1#x")},
    {.kind=LP_OP_CREATE_ELEMENT,.id=12,.element=router_props("/b")}};
  install(&mirror,creates,2,true);
  assert(mirror.router_count==2&&mirror.router_ids[0]==17&&mirror.router_ids[1]==12);
  LpReplyOp update={.kind=LP_OP_SET_ELEMENT,.id=17,.element=router_props(NULL),.value_write=decode_policy(ct(5,0,unit()))};
  install(&mirror,&update,1,true);
  assert(mirror.router_count==1&&mirror.router_ids[0]==12);
  lp_element_value_free(update.element);update.element=router_props("/c");
  install(&mirror,&update,1,true);
  assert(mirror.router_count==2&&mirror.router_ids[0]==12&&mirror.router_ids[1]==17);
  LpReplyOp move={.kind=LP_OP_PLACE,.id=17,.has_parent=true,.parent=12};
  install(&mirror,&move,1,true);
  LpViewMirror copy={0};char error[128];assert(lp_mirror_clone(&copy,&mirror,error,sizeof error));
  assert(copy.router_count==2&&copy.router_ids[0]==12&&copy.router_ids[1]==17);
  lp_mirror_free(&copy);
  LpReplyOp remove={.kind=LP_OP_REMOVE,.id=12};install(&mirror,&remove,1,true);
  assert(mirror.router_count==0&&mirror.count==0);
  lp_element_value_free(creates[0].element);lp_element_value_free(creates[1].element);
  lp_element_value_free(update.element);lp_element_value_free(update.value_write);lp_mirror_free(&mirror);
}
int main(void) {
  input_policy();
  roots_sparse_and_cycles();
  deep_removal_and_hash_churn();
  allocation_rollback();
  wide_touch_request();
  router_registry();
  puts("PASS complete mirror policy, transactional rollback, ordered roots, "
       "sparse IDs, cycles and deep removal");
  return 0;
}
