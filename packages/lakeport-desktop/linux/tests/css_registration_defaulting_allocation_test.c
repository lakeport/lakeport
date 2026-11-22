/* Registered defaulting failures preserve destination and parent ownership.
 * Reuse the shared fault registry; expected values are pinned browser data. */
#define main checked_allocation_fixture_main
#include "css_checked_allocation_test.c"
#undef main
static void registration_sweep(const char *name,float width,bool automatic){
    LpNodeStyle record,inner_record;char *class_name,*inner_class;
    LpStyleQueryNode node=query(name,&record,&class_name);
    LpStyleQueryNode inner_node=query("good-tf-inherit",&inner_record,&inner_class);
    bool ended=false;size_t tested=0;
    for(size_t n=0;n<20000;n++){
        LpComputedStyle out,inner;destination(&out);destination(&inner);
        Snapshot before=capture(&out),parent_before=capture(&parent_style),root_before=capture(&root_style);
        size_t live_before=live_allocations();Collector c={0};
        c.nested=true;c.nested_node=&inner_node;c.nested_destination=&inner;
        LpCssDiagnosticOptions options={collect,&c,"graph-fault-sweep"};
        tracking=true;allocation_calls=0;fail_at=n;injected=false;
        LpCssComputeStatus status=lpcss_cascade_compute_checked(&sheet,&node,&parent_style,viewport,&out,&options);
        tracking=false;bool hit=injected;size_t calls=allocation_calls;char label[200];
        if(n&&hit){
            tested++;
            snprintf(label,sizeof(label),"%s allocation%zu: resource, exact graphs, no leak, reentrant isolation",name,n);
            CHECK(status==LP_CSS_COMPUTE_RESOURCE_FAILURE&&c.resource>0&&c.borrowed_strings>0&&
                unchanged(&before,&out)&&unchanged(&parent_before,&parent_style)&&unchanged(&root_before,&root_style)&&
                live_allocations()==live_before&&c.nested_fired&&c.nested_status==LP_CSS_COMPUTE_RESOURCE_FAILURE&&
                c.nested_preserved&&!registry_overflow,label);
        }else{
            snprintf(label,sizeof(label),"%s %s independent output and borrowed parent graphs",name,n?"terminal":"baseline");
            CHECK(status==LP_CSS_COMPUTE_OK&&(automatic?out.width.kind==LP_LEN_AUTO:px(out.width,width))&&
                unchanged(&parent_before,&parent_style)&&unchanged(&root_before,&root_style),label);
            if(!n)printf("# family=%s allocation-attempts=%zu\n",name,calls);
            else ended=true;
        }
        lp_computed_style_free(&out);lp_computed_style_free(&inner);
        if(ended)break;
    }
    CHECK(ended&&tested>0,"all reachable dependency allocations exhausted");
    printf("# family=%s faultpoints=%zu\n",name,tested);
}
int main(int argc,char **argv){
    if(argc!=3)return 2;
    size_t size=0;char error[256]={0};char *bytes=jm_read_file(argv[1],&size);
    if(!bytes||!lpcss_parse((const uint8_t*)bytes,size,&sheet,error,sizeof(error))){free(bytes);return 2;}
    free(bytes);viewport=lp_viewport_make(800,600,1,1,false);lp_computed_style_init(&root_style);
    unsigned rows=0;
    for(unsigned context=0;context<2;context++){
        char *classes[]={context?"parent-bad":"parent-good"};
        parent_record=(LpNodeStyle){.classes=classes,.class_count=1};
        parent_node=(LpStyleQueryNode){.tag_kind=LP_TAG_KIND_DIV,.record=&parent_record};
        parent_style=(LpComputedStyle){0};
        CHECK(lpcss_cascade_compute_checked(&sheet,&parent_node,NULL,viewport,&parent_style,NULL)==LP_CSS_COMPUTE_OK,
            "own independently computed valid/invalid parent");
        FILE *f=fopen(argv[2],"r");if(!f)return 2;char line[4096];
        while(fgets(line,sizeof(line),f)){
            char *fields[8];fields[0]=line;
            for(unsigned i=1;i<8;i++){char *tab=strchr(fields[i-1],'\t');if(!tab)return 2;*tab=0;fields[i]=tab+1;}
            if((!strncmp(fields[0],"bad-",4))!=(context!=0))continue;
            float width=strtof(fields[3],NULL);registration_sweep(fields[0],width,width==200);rows++;
        }
        fclose(f);lp_computed_style_free(&parent_style);
    }
    lp_computed_style_free(&root_style);lpcss_stylesheet_free(&sheet);
    CHECK(rows==84,"all independent browser subjects swept");
    CHECK(!registry_overflow&&live_allocations()==0,"all source and production allocations released");
    printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
