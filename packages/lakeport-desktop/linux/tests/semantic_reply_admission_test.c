#include "../lp2_wire_native.h"
#include "../../../lakeport-host/native/web_host.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static unsigned checks;
/* Raw authoring deliberately bypasses semantic admission, so invalid specimens
 * reach the actual public decoder. Each test controls its expected verdict. */
static void encode(uint32_t h[18], bool op, unsigned commands,
                   uint32_t command_commit, uint32_t first_index, bool app_info,
                   LpByteBuf *bytes) {
  uint32_t id = 17, info[] = {0, 0};
  uint32_t images[2][3] = {{command_commit, first_index, 0},
                            {command_commit, first_index + 1, 0}};
  LpSpanStr label = {"hello", 5};
  LpRawRecord r[5] = {{.tag=LP_TAG_HEADER, .numbers=h, .num_count=18}};
  size_t count = 1;
  if (op) r[count++] = (LpRawRecord){.tag=LP_TAG_CREATE_TEXT,
    .numbers=&id, .num_count=1, .texts=&label, .text_count=1};
  assert(commands <= 2);
  for (unsigned i = 0; i < commands; ++i)
    r[count++] = (LpRawRecord){.tag=LP_TAG_PRESENTED,
      .numbers=images[i], .num_count=3};
  if (app_info) r[count++] = (LpRawRecord){.tag=LP_TAG_APP_INFO,
    .numbers=info, .num_count=2};
  assert(lp_raw_encode(LP_SCHEMA_VERSION, r, count, bytes));
}

static void verdict(uint32_t h[18], bool op, unsigned commands,
                    uint32_t commit, uint32_t index, bool app_info,
                    bool expected) {
  LpByteBuf bytes = {0}; LpReplyMessage reply; char err[128] = {0};
  encode(h, op, commands, commit, index, app_info, &bytes);
  bool accepted = lp_reply2_decode(bytes.data, bytes.len, &reply, err, sizeof err);
  assert(accepted == expected);
  if (!accepted) {
    LpReplyMessage empty = {0};
    assert(!memcmp(&reply, &empty, sizeof reply));
    assert(!strcmp(err, "Reply2.invalidHeader"));
  }
  lp_reply2_free(&reply); lp_buf_free(&bytes); ++checks;
}

static void transactional_refusal(void) {
  uint32_t h[18] = {3,0,42,1,1,1,1,1,2,0,0,0,0,0,0,0,1,0};
  LpByteBuf bytes = {0}; char err[128]; LpEpoch epoch = {42,1,1};
  LpWebHost *host = lp_web_host_new(); assert(host);
  encode(h, true, 0, 0, 0, false, &bytes);
  assert(lp_web_host_accept(host, bytes.data, bytes.len, NULL, 0, false,
                            epoch, 0, err, sizeof err));
  lp_buf_free(&bytes);
  const LpReplyMessage *old_reply = lp_web_host_reply(host);
  const LpViewMirror *old_mirror = lp_web_host_mirror(host);
  const LpMirrorNode *old_node = lp_mirror_get(old_mirror, 17);
  assert(old_node && old_node->value_len == 5);
  h[7] = 2; h[0] = 0; h[8] = 1; h[10] = 1; h[11] = 1; h[12] = 1;
  encode(h, true, 0, 0, 0, false, &bytes);
  assert(!lp_web_host_accept(host, bytes.data, bytes.len, NULL, 0, false,
                             epoch, 1, err, sizeof err));
  assert(lp_web_host_reply(host) == old_reply);
  assert(lp_web_host_mirror(host) == old_mirror);
  assert(lp_mirror_get(old_mirror,17) == old_node);
  assert(old_node->value_len == 5 && !memcmp(old_node->value,"hello",5));
  lp_buf_free(&bytes); lp_web_host_free(host); ++checks;
}

int main(void) {
  uint32_t h[18] = {3,0,42,1,1,1,1,1,2,0,0,0,0,0,0,0,1,0};
  verdict(h,true,0,0,0,false,true); /* remount without held payload */
  verdict(h,false,0,0,0,true,true); /* arbitrary initial app descriptor */
  h[0]=1; verdict(h,true,0,0,0,false,false); /* wrong committed phase */
  h[8]=1; verdict(h,true,0,0,0,false,false); /* missing held */
  h[10]=1;h[11]=1; verdict(h,true,0,0,0,false,true);
  h[11]=2; verdict(h,true,0,0,0,false,false);h[11]=1;
  h[9]=2; verdict(h,true,0,0,0,false,false);h[9]=0;
  h[12]=1; verdict(h,true,0,0,0,false,true);
  h[9]=1; verdict(h,true,0,0,0,false,false);h[9]=0;
  h[0]=0; verdict(h,true,0,0,0,false,false); /* corrective nonempty held */
  h[12]=0; verdict(h,true,0,0,0,false,true);
  verdict(h,false,0,0,0,false,false); /* correction requires ops */
  h[8]=0;h[10]=h[11]=0;
  verdict(h,false,0,0,0,false,true);
  verdict(h,true,0,0,0,false,false); /* idle noCommit cannot carry ops */
  h[13]=1;h[14]=1; verdict(h,false,0,0,0,false,false);
  h[0]=4;h[8]=3; verdict(h,false,0,0,0,false,true);
  verdict(h,true,0,0,0,false,false);
  h[13]=h[14]=0;h[0]=2;h[8]=0;h[9]=1;
  verdict(h,false,2,1,0,false,true);
  verdict(h,false,2,1,1,false,false);
  verdict(h,false,1,2,0,false,false);
  verdict(h,false,1,1,0,true,false);
  verdict(h,true,1,1,0,false,false);
  h[9]=0; verdict(h,false,1,1,0,false,false);
  h[6]=0; verdict(h,false,1,0,0,false,false);
  verdict(h,false,0,0,0,true,true);
  h[0]=1;h[6]=UINT32_MAX;h[8]=1;h[9]=UINT32_MAX-1;
  h[10]=1;h[11]=UINT32_MAX;h[12]=UINT32_MAX;
  verdict(h,true,0,0,0,false,true);
  h[9]=UINT32_MAX;verdict(h,true,0,0,0,false,false);
  h[12]=0;verdict(h,true,0,0,0,false,true);
  h[0]=2;h[8]=0;h[10]=h[11]=0;
  verdict(h,false,2,UINT32_MAX,0,false,true);
  verdict(h,false,1,UINT32_MAX,UINT32_MAX,false,false);
  h[6]=UINT32_MAX-1;verdict(h,false,0,0,0,false,false);
  transactional_refusal();
  printf("semantic Reply2 admission: %u checks passed\n", checks);
  return 0;
}
