/* Reuse the existing allocation registry and owned-graph snapshots. The
 * dependency expectations below are independent browser/spec observations. */
#define main checked_allocation_fixture_main
#include "css_checked_allocation_test.c"
#undef main
static void graph_sweep(const char *name,float width,bool automatic){
    LpNodeStyle record,inner_record;char *class_name,*inner_class;
    LpStyleQueryNode node=query(name,&record,&class_name);
    LpStyleQueryNode inner_node=query("inherit-reference",&inner_record,&inner_class);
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
static void graph_bounds(void){
    for(size_t count=25;count<=26;count++){
        char keys[26][16],values[26][32];LpKeyVal vars[26];
        for(size_t i=0;i<count;i++){
            snprintf(keys[i],sizeof(keys[i]),"--d%zu",i);
            if(i+1<count)snprintf(values[i],sizeof(values[i]),"var(--d%zu)",i+1);
            else strcpy(values[i],"42px");
            vars[i]=(LpKeyVal){keys[i],values[i]};
        }
        LpNodeStyle record={.vars=vars,.var_count=count};
        LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=&parent_node};
        LpComputedStyle out;destination(&out);Snapshot before=capture(&out),parent_before=capture(&parent_style);
        size_t live_before=live_allocations();Collector c={0};LpCssDiagnosticOptions options={collect,&c,"graph-depth"};
        LpCssComputeStatus status=lpcss_cascade_compute_checked(&sheet,&node,&parent_style,viewport,&out,&options);
        if(count==25)CHECK(status==LP_CSS_COMPUTE_OK&&custom(&out,"--d0")&&!strcmp(custom(&out,"--d0"),"42px")&&
            unchanged(&parent_before,&parent_style),"25 active property contexts compute without an off-by-one refusal");
        else CHECK(status==LP_CSS_COMPUTE_RESOURCE_FAILURE&&c.resource>0&&!strcmp(c.copied[0],"--d25")&&
            unchanged(&before,&out)&&unchanged(&parent_before,&parent_style)&&live_allocations()==live_before,
            "26 active contexts explicitly refuse with exact source and preserved owning graphs");
        lp_computed_style_free(&out);
    }
    const size_t count=513,references=130;
    LpKeyVal *vars=calloc(count,sizeof(*vars));char (*keys)[16]=calloc(count,sizeof(*keys));
    size_t length=references*strlen("var(--e)");char *value=malloc(length+1);
    if(!vars||!keys||!value)exit(2);
    value[0]=0;for(size_t i=0;i<references;i++)strcat(value,"var(--e)");
    vars[0]=(LpKeyVal){"--e",""};
    for(size_t i=1;i<count;i++){snprintf(keys[i],sizeof(keys[i]),"--w%04zu",i);vars[i]=(LpKeyVal){keys[i],value};}
    LpNodeStyle record={.vars=vars,.var_count=count};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=&parent_node};
    LpComputedStyle out;destination(&out);Snapshot before=capture(&out),parent_before=capture(&parent_style);
    size_t live_before=live_allocations();Collector c={0};LpCssDiagnosticOptions options={collect,&c,"graph-work"};
    LpCssComputeStatus status=lpcss_cascade_compute_checked(&sheet,&node,&parent_style,viewport,&out,&options);
    CHECK(status==LP_CSS_COMPUTE_RESOURCE_FAILURE&&c.resource>0&&!strncmp(c.copied[0],"--w",3)&&
        unchanged(&before,&out)&&unchanged(&parent_before,&parent_style)&&live_allocations()==live_before,
        "aggregate dependency work limit refuses empty expansions without leaking or publishing");
    lp_computed_style_free(&out);free(value);free(keys);free(vars);
}
int main(int argc,char **argv){
    if(argc!=2)return 2;
    size_t size=0;char error[256]={0};char *bytes=jm_read_file(argv[1],&size);
    if(!bytes||!lpcss_parse((const uint8_t*)bytes,size,&sheet,error,sizeof(error))){free(bytes);return 2;}
    free(bytes);viewport=lp_viewport_make(800,600,1,1,false);
    lp_computed_style_init(&root_style);
    parent_node=(LpStyleQueryNode){.tag_kind=LP_TAG_KIND_DIV,.record=&parent_record};
    CHECK(lpcss_cascade_compute_checked(&sheet,&parent_node,NULL,viewport,&parent_style,NULL)==LP_CSS_COMPUTE_OK,
        "parent computed custom properties are independently owned");
    const struct {const char *name;float width;bool automatic;} cases[]={
        {"invalid-reference",21,false},{"invalid-reference-reordered",21,false},{"initial-reference",22,false},
        {"initial-shadows-inherited",23,false},{"inherit-reference",13,false},{"unset-reference",13,false},
        {"unused-self-fallback",24,false},{"unrelated-cycle",26,false},{"cycle-reference-fallback",28,false},
        {"bridge-cycle",99,false},{"plain-cycle",31,false},{"nested-fallback",32,false},
        {"comment-reference",33,false},{"case-sensitive",35,false},{"inherited-computed",13,false},
        {"inherited-dependency",13,false},{"boundary",0,true},{"empty-valid",0,true}
    };
    for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++)graph_sweep(cases[i].name,cases[i].width,cases[i].automatic);
    graph_bounds();
    lp_computed_style_free(&parent_style);lp_computed_style_free(&root_style);lpcss_stylesheet_free(&sheet);
    CHECK(!registry_overflow&&live_allocations()==0,"all fixture and production allocations released");
    printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
