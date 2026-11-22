/* Compare stdout with Element.Structural/Request2 pure encoder output. */
#include "../lp2_wire_native.h"
#include <assert.h>
#include <stdio.h>
int main(void){
 LpPointerData p={.pointer_id=1,.x=-2,.y=3,.buttons=1,.pressure=5,.modifiers={false,true,false,false}};
 for(unsigned k=0;k<17;k++){
  LpElementEvent e={.kind=(LpElementEventKind)k};
  if(k>=1&&k<=4)e.data.pointer=p;
  if(k==5||k==6){e.data.key.key="λ";e.data.key.key_len=2;e.data.key.code="KeyL";e.data.key.code_len=4;}
  if(k==9){e.data.scroll.x=1;e.data.scroll.y=2;e.data.scroll.delta_x=-3;e.data.scroll.delta_y=4;}
  if(k>=10&&k<=13){e.data.touch.contacts=&p;e.data.touch.count=k==13?0:1;}
  if(k>=14){e.data.gesture.x=1;e.data.gesture.y=2;e.data.gesture.delta_x=3;e.data.gesture.delta_y=4;e.data.gesture.scale=100;}
  const uint32_t serial=5,generation=6;
  LpByteBuf b={0};assert(lp_req2_encode_element_capture((LpEpoch){1,2,3},4,generation,serial,&e,&b));
  for(size_t i=0;i<b.len;i++){printf(i?",%u":"%u",b.data[i]);}puts("");lp_buf_free(&b);
 }
}
