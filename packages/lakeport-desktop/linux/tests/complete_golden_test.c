/* Fresh Lean schema3 vectors exercise the actual private op parser as well as
 * public Raw/event decoding. No test-side semantic decoder is substituted. */
#include "../lp2_wire_native.c"
#include <assert.h>
#include <stdio.h>
static void expect_string(const LpElementValue *v,const char *s,size_t len) {
    LpElementString value;assert(lp_element_value_string(v,&value));
    assert(value.length==len&&(!len||!memcmp(value.data,s,len)));
}
static void common_props(const LpElementValue *p) {
    assert(p->as.vector.count==9);
    expect_string(lp_element_value_at(p,1),"label",5);
    assert(!lp_element_value_at(p,2)->as.boolean);
    assert(lp_element_props_subscribed(p,0)&&lp_element_props_subscribed(p,1));
    const LpElementValue *bindings=lp_element_value_at(p,3);
    assert(bindings->as.vector.count==2);
    assert(lp_element_value_at(bindings,0)->as.tag==0&&lp_element_value_at(bindings,1)->as.tag==1);
    const LpElementValue *router=lp_element_value_at(p,4);
    expect_string(lp_element_value_at(router,0),"/a?q=\xce\xbb#b",9);
    assert(lp_element_value_at(router,1)->as.boolean);
    const LpElementValue *flip=lp_element_value_at(p,5);
    expect_string(lp_element_value_at(flip,0),"flip",4);
    assert(lp_element_value_at(flip,1)->as.span.len==2&&lp_element_value_at(flip,1)->as.span.ptr[0]==65&&lp_element_value_at(flip,1)->as.span.ptr[1]==1);
    assert(lp_element_value_at(flip,2)->as.tag==4);
    const LpElementValue *presentation=lp_element_value_at(p,6);
    expect_string(lp_element_value_at(presentation,0),"exact class",11);
    const LpElementValue *vars=lp_element_value_at(presentation,1),*attrs=lp_element_value_at(presentation,2);
    assert(vars->as.vector.count==2&&attrs->as.vector.count==2);
    for(size_t i=0;i<2;++i) {
        expect_string(lp_element_value_at(lp_element_value_at(vars,i),0),"--a",3);
        expect_string(lp_element_value_at(lp_element_value_at(attrs,i),0),"x",1);
    }
    expect_string(lp_element_value_at(lp_element_value_at(vars,0),1),"1",1);
    expect_string(lp_element_value_at(lp_element_value_at(vars,1),1),"2",1);
    expect_string(lp_element_value_at(lp_element_value_at(attrs,0),1),"",0);
    expect_string(lp_element_value_at(lp_element_value_at(attrs,1),1),"nul\0\xce\xbb",6);
    assert(lp_element_value_at(p,7)->as.tag==UINT32_MAX&&lp_element_value_at(p,8)->as.tag==0);
}
static void nested_native(const LpElementValue *value) {
    assert(lp_element_value_at(value,0)->as.tag==5);
    const LpElementValue *fields=lp_element_value_at(value,1);
    assert(fields->as.vector.count==2);
    for(size_t i=0;i<2;++i)expect_string(lp_element_value_at(lp_element_value_at(fields,i),0),"dup",3);
    const LpElementValue *integer=lp_element_value_at(lp_element_value_at(fields,0),1);
    assert(lp_element_value_at(integer,0)->as.tag==2);
    const LpElementValue *number=lp_element_value_at(integer,1);
    static const unsigned char expected[]={0x14,0x97,0xf6,0x42,0,0,0,0x40,0x59,0x73,7};
    assert(number->kind==LP_ELEMENT_INTEGER&&number->as.span.negative&&number->as.span.len==sizeof expected&&!memcmp(number->as.span.ptr,expected,sizeof expected));
    const LpElementValue *array=lp_element_value_at(lp_element_value_at(fields,1),1);
    assert(lp_element_value_at(array,0)->as.tag==4);
    const LpElementValue *items=lp_element_value_at(array,1);
    assert(items->as.vector.count==2);
    assert(lp_element_value_at(lp_element_value_at(items,0),0)->as.tag==3);
    expect_string(lp_element_value_at(lp_element_value_at(items,0),1),"nul\0\xce\xbb",6);
    assert(lp_element_value_at(lp_element_value_at(items,1),0)->as.tag==0);
}
static void event_vector(unsigned kind,const uint8_t *bytes,size_t length,const LpDataTerm *payload) {
    assert(kind<17);
    LpElementDecodeContext context={0};LpElementValue *value=NULL;
    assert(lp_element_event_decode(&context,payload,&value));
    assert(lp_element_value_at(value,0)->as.tag==kind);
    LpPointerData pointer={.pointer_id=1,.x=-2,.y=3,.buttons=1,.pressure=5,.modifiers={.control=true}};
    LpElementEvent event={.kind=(LpElementEventKind)kind};
    if(kind>=1&&kind<=4)event.data.pointer=pointer;
    else if(kind==5||kind==6) {event.data.key.key="\xce\xbb";event.data.key.key_len=2;event.data.key.code="KeyL";event.data.key.code_len=4;}
    else if(kind==9) {event.data.scroll.x=1;event.data.scroll.y=2;event.data.scroll.delta_x=-3;event.data.scroll.delta_y=4;}
    else if(kind>=10&&kind<=13) {event.data.touch.contacts=&pointer;event.data.touch.count=kind==13?0:1;}
    else if(kind>=14) {event.data.gesture.x=1;event.data.gesture.y=2;event.data.gesture.delta_x=3;event.data.gesture.delta_y=4;event.data.gesture.scale=100;}
    LpByteBuf actual={0};
    /* Lean Request.elementCapture's arguments are serial5,capturedGen6. */
    assert(lp_req2_encode_element_capture((LpEpoch){1,2,3},4,6,5,&event,&actual));
    assert(actual.len==length&&!memcmp(actual.data,bytes,length));
    lp_buf_free(&actual);lp_element_value_free(value);
}
int main(int argc,char **argv) {
    assert(argc==3);FILE *file=fopen(argv[1],"rb");assert(file);
    assert(!fseek(file,0,SEEK_END));long extent=ftell(file);assert(extent>0&&extent<=LP_RAW_MAX_BYTES);
    rewind(file);uint8_t *bytes=malloc((size_t)extent);assert(bytes);
    assert(fread(bytes,1,(size_t)extent,file)==(size_t)extent);assert(!fclose(file));
    LpRawFrame frame={0};char error[128];assert(lp_raw_decode(bytes,(size_t)extent,&frame,error,sizeof error));
    assert(frame.schema_version==3&&frame.record_count==1);
    unsigned index,op_index;
    if(sscanf(argv[2],"event-%u",&index)==1) event_vector(index,bytes,(size_t)extent,frame.records[0].payload);
    else {
        LpReplyMessage reply={0};reply.ops=calloc(1,sizeof(*reply.ops));assert(reply.ops);reply.op_count=1;
        assert(parse_reply_op(&frame.records[0],reply.ops));
        const LpReplyOp *op=reply.ops;common_props(op->element);
        LpElementContentKind kind;assert(lp_element_props_kind(op->element,&kind));
        const LpElementValue *content=lp_element_value_at(op->element,0);
        if(sscanf(argv[2],"content-%u-op-%u",&index,&op_index)==2) {
            assert(index<23&&op_index<2);
            unsigned expected=index<12?LP_CONTENT_CONTAINER:index<17?LP_CONTENT_TEXT:
                index==17?LP_CONTENT_BUTTON:index<20?LP_CONTENT_INPUT:index==20?LP_CONTENT_IMAGE:index==21?LP_CONTENT_SVG:LP_CONTENT_NATIVE_VIEW;
            assert((unsigned)kind==expected);
            if(index<12)assert(lp_element_value_at(content,1)->as.tag==index);
            if(index>=12&&index<17) {assert(lp_element_value_at(content,1)->as.tag==index-12);expect_string(lp_element_value_at(content,2),"atomic\xce\xbb",8);}
            if(index==18) {expect_string(lp_element_value_at(content,1),"value",5);expect_string(lp_element_value_at(content,2),"",0);expect_string(lp_element_value_at(content,3),"placeholder",11);assert(lp_element_value_at(content,4)->as.tag==0);}
            if(index==19) {expect_string(lp_element_value_at(content,1),"multiline\n",10);assert(lp_element_value_at(content,2)->kind==LP_ELEMENT_NONE&&lp_element_value_at(content,4)->as.tag==1);}
            if(index==20) {const LpElementValue *image=lp_element_value_at(content,1);expect_string(lp_element_value_at(image,3),"100%",4);expect_string(lp_element_value_at(image,4),"auto",4);}
            if(index==21)assert(!strcmp(lp_element_attr(op->element,"d"),"M1 1"));
            if(index==22) {
                const LpElementValue *properties=lp_element_native_properties(op->element);
                assert(properties->as.vector.count==2);
                for(size_t i=0;i<2;++i)expect_string(lp_element_value_at(lp_element_value_at(properties,i),0),"nested",6);
                nested_native(lp_element_value_at(lp_element_value_at(properties,0),1));
                assert(lp_element_value_at(lp_element_value_at(lp_element_value_at(properties,1),1),0)->as.tag==0);
            }
            if(op_index)assert(op->value_write&&lp_element_value_at(op->value_write,0)->as.tag==0);
            else assert(!op->value_write);
        } else if(!strcmp(argv[2],"setElement-write")) {
            assert(kind==LP_CONTENT_INPUT);expect_string(lp_element_value_at(content,1),"committed",9);
            assert(lp_element_value_at(op->value_write,0)->as.tag==1);expect_string(lp_element_value_at(op->value_write,1),"committed",9);
        } else if(!strcmp(argv[2],"wide-native-1000")) {
            assert(kind==LP_CONTENT_NATIVE_VIEW);
            const LpElementValue *record=lp_element_value_at(content,1),*properties=lp_element_value_at(record,1);
            assert(properties->as.vector.count==1000);
            for(size_t i=0;i<1000;++i) {
                expect_string(lp_element_value_at(lp_element_value_at(properties,i),0),"dup",3);
                nested_native(lp_element_value_at(lp_element_value_at(properties,i),1));
            }
        } else assert(false);
        lp_reply2_free(&reply);
    }
    lp_raw_frame_free(&frame);free(bytes);return 0;
}
