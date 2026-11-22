#include "../lp2_wire_native.h"
#include <assert.h>
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t number(char *text) {
  char *end=NULL;errno=0;unsigned long long value=strtoull(text,&end,10);
  assert(!errno&&end!=text&&!*end);return (uint64_t)value;
}
static unsigned nibble(char c) {
  if(c>='0'&&c<='9')return (unsigned)(c-'0');
  assert(c>='a'&&c<='f');return (unsigned)(c-'a'+10);
}
static unsigned char *unhex(const char *text,size_t *length) {
  size_t n=strlen(text);assert(!(n%2));*length=n/2;
  unsigned char *bytes=malloc(*length+1);assert(bytes);
  for(size_t i=0;i<*length;i++)bytes[i]=(unsigned char)(16*nibble(text[2*i])+nibble(text[2*i+1]));
  bytes[*length]=0;return bytes;
}
static void refused(uint64_t kind,uint64_t status,const char *body,size_t length) {
  LpByteBuf out={0};assert(lp_buf_push_u8(&out,42));
  uint8_t *prior=out.data;size_t capacity=out.cap;
  assert(!lp_codec_encode_effect_resp(kind,37,status,body,length,&out));
  assert(out.data==prior&&out.cap==capacity&&out.len==1&&out.data[0]==42);
  lp_buf_free(&out);
}
int main(int argc,char **argv) {
  assert(argc==2);FILE *input=fopen(argv[1],"rb");assert(input);
  char line[8192];size_t cases=0;
  while(fgets(line,sizeof line,input)) {
    size_t n=strlen(line);assert(n&&line[n-1]=='\n');line[n-1]=0;
    char *fields[5]={line};
    for(size_t i=1;i<5;i++){char *split=strchr(fields[i-1],'|');assert(split);*split=0;fields[i]=split+1;}
    assert(!strchr(fields[4],'|'));
    uint64_t kind=number(fields[0]),id=number(fields[1]),status=number(fields[2]);
    size_t body_length,expected_length;
    unsigned char *body=unhex(fields[3],&body_length),*expected=unhex(fields[4],&expected_length);
    LpByteBuf actual={0};
    assert(lp_codec_encode_effect_resp(kind,id,status,(const char *)body,body_length,&actual));
    assert(actual.len==expected_length&&!memcmp(actual.data,expected,expected_length));
    lp_buf_free(&actual);free(body);free(expected);cases++;
  }
  assert(!ferror(input)&&!fclose(input)&&cases==23);
  refused(2,0,"x",1);refused(2,2,"x",1);refused(2,5,"x",1);
  refused(2,6,"",0);refused(2,UINT64_MAX,"",0);
  refused(3,5,"key",3);refused(3,UINT64_MAX,"",0);
  for(uint64_t kind=5;kind<=6;kind++) {
    for(uint64_t status=0;status<=4;status++)refused(kind,status,"x",1);
    refused(kind,5,"",0);refused(kind,UINT64_MAX,"",0);
  }
  refused(4,1,"",0);refused(4,0,"x",1);refused(7,100,"",0);
  refused(9,1,"x",1);refused(14,1,"x",1);refused(16,1,"",0);
  refused(17,7,"",0);refused(0,0,"",0);refused(UINT64_MAX,0,"",0);
  refused(2,1,"\xc0\x80",2);refused(2,1,NULL,1);
  printf("PASS %zu actual Lean completion vectors; malformed statuses/bodies/UTF8 refuse atomically\n",cases);
}
