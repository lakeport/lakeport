/* Independent doc236 wire vectors and represented-f32 media boundaries.
 * Input is an actual legacy producer's single unconditional rule. Tests append
 * the extension directly, independently of the new encoder under test.
 */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned checks, failures;
static void check(bool ok,const char *label) {
    checks++; if(!ok) failures++;
    printf("%s %u - %s\n",ok?"ok":"not ok",checks,label);
}
static void u32(unsigned char *p,uint32_t v) {
    for(unsigned i=0;i<4;i++) p[i]=(unsigned char)(v>>(8*i));
}
static void f32(unsigned char *p,float f) {
    uint32_t v; memcpy(&v,&f,4); u32(p,v);
}
static unsigned char *base;
static size_t base_size;
static bool parse_record(uint32_t mask,float loh,float hih,float loa,float hia,
                         int length_delta,LpCssStylesheet *sheet) {
    unsigned char *bytes=calloc(base_size+21,1);
    if(!bytes) exit(2);
    memcpy(bytes,base,base_size); bytes[6]|=64;
    unsigned char *record=bytes+base_size;
    u32(record,mask);f32(record+4,loh);f32(record+8,hih);
    f32(record+12,loa);f32(record+16,hia);
    char error[256]={0};
    size_t size=base_size+20;
    if(length_delta<0)size-=(size_t)(-length_delta);else size+=(size_t)length_delta;
    bool ok=lpcss_parse(bytes,size,sheet,error,sizeof(error));
    free(bytes); return ok;
}
static void valid(uint32_t mask,float loh,float hih,float loa,float hia,
                  float w,float h,bool expected,const char *label) {
    LpCssStylesheet sheet={0};
    bool ok=parse_record(mask,loh,hih,loa,hia,0,&sheet);
    check(ok,"valid extension record accepted");
    if(ok) {
        check(sheet.rule_count==1&&sheet.rules[0].ext_media_flags==mask,"mask transported without narrowing");
        check(lpcss_media_matches(&sheet.rules[0],lp_viewport_make(w,h,1,1,false))==expected,label);
    }
    lpcss_stylesheet_free(&sheet);
}
static void invalid(uint32_t mask,float loh,float hih,float loa,float hia,
                    int delta,const char *label) {
    LpCssStylesheet sheet={0};
    check(!parse_record(mask,loh,hih,loa,hia,delta,&sheet),label);
    lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv) {
    if(argc!=2) return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long n=ftell(f);if(n<24||fseek(f,0,SEEK_SET))return 2;
    base_size=(size_t)n;base=malloc(base_size);if(!base)return 2;
    if(fread(base,1,base_size,f)!=base_size)return 2;
    fclose(f);
    LpCssStylesheet legacy={0};char error[256]={0};
    bool ok=lpcss_parse(base,base_size,&legacy,error,sizeof(error));
    check(ok&&legacy.rule_count==1,"actual legacy producer asset still parses");
    if(!ok||legacy.rule_count!=1)return 2;
    check(legacy.rules[0].ext_media_flags==0,"old asset extension defaults empty");
    lpcss_stylesheet_free(&legacy);
    valid(0,0,0,0,0,100,200,true,"zero extension is unconditional");
    valid(1,700,0,0,0,375,700,true,"inclusive minimum height boundary");
    valid(1|256,700,0,0,0,375,700,false,"strict minimum excludes exact height");
    valid(1|256,700,0,0,0,375,nextafterf(700,INFINITY),true,"strict minimum admits next representable height");
    valid(2,0,700,0,0,375,700,true,"inclusive maximum height boundary");
    valid(2|512,0,700,0,0,375,700,false,"strict maximum excludes exact height");
    valid(2|512,0,700,0,0,375,nextafterf(700,-INFINITY),true,"strict maximum admits next representable height");
    valid(1,-20,0,0,0,0,0,true,"negative minimum height is valid and satisfied");
    valid(2,0,-20,0,0,0,0,false,"negative maximum height is valid and unsatisfied");
    valid(4,0,0,0,0,100,100,true,"square is portrait");
    valid(8,0,0,0,0,100,100,false,"square is not landscape");
    valid(8,0,0,0,0,200,100,true,"landscape uses width greater than height");
    valid(12,0,0,0,0,0,0,false,"contradictory orientations never match");
    valid(3,200,100,0,0,100,150,false,"contradictory height bounds never match");
    valid(16,0,0,1.5f,0,150,100,true,"inclusive minimum aspect boundary");
    valid(16|1024,0,0,1.5f,0,150,100,false,"strict minimum aspect excludes equality");
    valid(32|2048,0,0,0,1.5f,150,100,false,"strict maximum aspect excludes equality");
    valid(32,0,0,0,1.5f,150,100,true,"inclusive maximum aspect boundary");
    valid(16,0,0,1.5f,0,nextafterf(150,-INFINITY),100,false,"minimum aspect has no arbitrary tolerance");
    valid(32,0,0,0,1.5f,nextafterf(150,INFINITY),100,false,"maximum aspect has no arbitrary tolerance");
    valid(16,0,0,2,0,100,0,true,"positive width zero height exceeds finite minimum");
    valid(32,0,0,0,2,100,0,false,"positive width zero height exceeds finite maximum");
    valid(48,0,0,2,2,0,0,true,"zero viewport uses inclusive cross-product convention");
    valid(16|1024,0,0,2,0,0,0,false,"zero viewport strict minimum is false");
    valid(32|2048,0,0,0,2,0,0,false,"zero viewport strict maximum is false");
    valid(48,0,0,3,2,0,0,false,"contradictory aspects do not revive at zero viewport");
    invalid(4096,0,0,0,0,0,"unknown extension mask refused");
    const uint32_t strict[]={64,128,256,512,1024,2048};
    for(size_t i=0;i<sizeof(strict)/sizeof(strict[0]);i++)
        invalid(strict[i],0,0,0,0,0,"strict bit without corresponding bound refused");
    invalid(0,1,0,0,0,0,"absent minimum height must have zero payload");
    invalid(0,0,1,0,0,0,"absent maximum height must have zero payload");
    invalid(0,0,0,1,0,0,"absent minimum aspect must have zero payload");
    invalid(0,0,0,0,1,0,"absent maximum aspect must have zero payload");
    invalid(1,NAN,0,0,0,0,"NaN height refused");
    invalid(2,0,INFINITY,0,0,0,"infinite height refused");
    invalid(16,0,0,-1,0,0,"negative aspect refused");
    invalid(32,0,0,0,INFINITY,0,"infinite aspect refused");
    invalid(0,0,0,0,0,-1,"truncated table refused");
    invalid(0,0,0,0,0,1,"trailing byte refused");
    size_t rule_offset=24;
    uint32_t strings=(uint32_t)base[8]|((uint32_t)base[9]<<8)|((uint32_t)base[10]<<16)|((uint32_t)base[11]<<24);
    for(uint32_t i=0;i<strings;i++) {
        if(rule_offset+2>base_size)return 2;
        size_t length=(size_t)base[rule_offset]|((size_t)base[rule_offset+1]<<8);
        rule_offset+=2+length;
    }
    if(rule_offset+20>base_size)return 2;
    unsigned char original_meta[9];memcpy(original_meta,base+rule_offset+10,9);
    base[rule_offset+10]=LP_MEDIA_MIN_WIDTH;f32(base+rule_offset+11,100);
    valid(64,0,0,0,0,100,100,false,"strict width wire excludes equality");
    valid(64,0,0,0,0,nextafterf(100,INFINITY),100,true,"strict width wire admits next f32");
    base[rule_offset+10]=LP_MEDIA_MAX_WIDTH;f32(base+rule_offset+11,0);f32(base+rule_offset+15,100);
    valid(128,0,0,0,0,100,100,false,"strict maximum width wire excludes equality");
    valid(128,0,0,0,0,nextafterf(100,-INFINITY),100,true,"strict maximum width wire admits next f32");
    memcpy(base+rule_offset+10,original_meta,9);
    LpCssRule rule={.media_flags=LP_MEDIA_MIN_WIDTH,.min_width_px=100,.ext_media_flags=64};
    check(!lpcss_media_matches(&rule,lp_viewport_make(100,100,1,1,false)),"strict width excludes equality");
    check(lpcss_media_matches(&rule,lp_viewport_make(nextafterf(100,INFINITY),100,1,1,false)),"strict width admits next f32, no0.02px offset");
    rule.media_flags=LP_MEDIA_MAX_WIDTH;rule.max_width_px=100;rule.ext_media_flags=128;
    check(!lpcss_media_matches(&rule,lp_viewport_make(100,100,1,1,false)),"strict maximum width excludes equality");
    check(lpcss_media_matches(&rule,lp_viewport_make(nextafterf(100,-INFINITY),100,1,1,false)),"strict maximum width admits next f32");
    free(base);printf("1..%u\n",checks);return failures?1:0;
}
