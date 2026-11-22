/* Evaluate each retained rule's declarations in an unconditional synthetic rule.
 * This deliberately does NOT test its original selector/guards or certify support.
 * Registration defaults, keyframes and inherited root variables remain available.
 * Output is JSONL; original rules are never mutated or freed through shallow views.
 * Usage: css_rule_diagnostics_audit stylesheet.lpcss
 */
#include "lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *stage;
    uint32_t original_rule;
    size_t events;
} Audit;

static void string_json(const char *s) {
    if (!s) { fputs("null", stdout); return; }
    putchar('"');
    for (const unsigned char *p=(const unsigned char *)s; *p; p++) {
        if (*p=='"' || *p=='\\') { putchar('\\'); putchar(*p); }
        else if (*p<32) printf("\\u%04x", *p);
        else putchar(*p);
    }
    putchar('"');
}

static void diagnostic(const LpCssDiagnostic *d, void *opaque) {
    Audit *a=opaque;
    a->events++;
    fputs("{\"kind\":\"diagnostic\",\"stage\":", stdout); string_json(a->stage);
    fputs(",\"originalRule\":", stdout);
    if (a->original_rule==UINT32_MAX) fputs("null", stdout);
    else printf("%u", a->original_rule);
    printf(",\"evaluationSource\":{\"kind\":%d,\"container\":%u,\"section\":%u,\"declaration\":%u}",
           d->source.kind,d->source.container_index,d->source.section_index,d->source.declaration_index);
    fputs(",\"code\":", stdout); string_json(lpcss_diagnostic_code_name(d->code));
    printf(",\"phase\":%d,\"conditionsEvaluatedInSyntheticContext\":%s",d->phase,d->conditions_evaluated?"true":"false");
    fputs(",\"originalProperty\":", stdout); string_json(d->original_property);
    fputs(",\"originalValue\":", stdout); string_json(d->original_value);
    fputs(",\"property\":", stdout); string_json(d->property);
    fputs(",\"value\":", stdout); string_json(d->value);
    fputs("}\n", stdout);
}

static bool load(const char *path, LpCssStylesheet *sheet) {
    FILE *f=fopen(path,"rb");
    if (!f) return false;
    if (fseek(f,0,SEEK_END)) { fclose(f); return false; }
    long size=ftell(f);
    if (size<=0 || fseek(f,0,SEEK_SET)) { fclose(f); return false; }
    unsigned char *bytes=malloc((size_t)size);
    if (!bytes) { fclose(f); return false; }
    bool ok=fread(bytes,1,(size_t)size,f)==(size_t)size;
    fclose(f);
    char error[256]={0};
    if (ok) ok=lpcss_parse(bytes,(size_t)size,sheet,error,sizeof(error));
    if (!ok) fprintf(stderr,"stylesheet read/decode failed: %s\n",error);
    free(bytes);
    return ok;
}

int main(int argc, char **argv) {
    if (argc!=2) { fprintf(stderr,"usage: css_rule_diagnostics_audit stylesheet.lpcss\n"); return 2; }
    LpCssStylesheet sheet={0};
    if (!load(argv[1],&sheet)) return 2;
    fputs("{\"kind\":\"scope\",\"schema\":\"lakeport.isolated-rule-diagnostics/1\","
          "\"originalSelectorsAndGuardsEvaluated\":false,\"absenceOfDiagnostic\":\"unclassified\","
          "\"layoutPaintAndPlatformAdoptionTested\":false}\n",stdout);
    LpViewport vp=lp_viewport_make(800,600,1,1,false);
    vp.media_environment=LP_MEDIA_DESKTOP_DEFAULT;
    LpStyleQueryNode root={.tag_kind=LP_TAG_KIND_DOCUMENT};
    LpComputedStyle parent={0};
    Audit root_audit={.stage="original-sheet-root-environment",.original_rule=UINT32_MAX};
    LpCssDiagnosticOptions options={.sink=diagnostic,.context=&root_audit,.target="shared-c-isolated-audit"};
    LpCssComputeStatus root_status=lpcss_cascade_compute_checked(&sheet,&root,NULL,vp,&parent,&options);
    printf("{\"kind\":\"root\",\"status\":%d,\"diagnostics\":%zu}\n",root_status,root_audit.events);
    if (root_status!=LP_CSS_COMPUTE_OK) { lp_computed_style_free(&parent); lpcss_stylesheet_free(&sheet); return 1; }
    size_t declarations=0, events=0, failures=0;
    for (uint32_t i=0;i<sheet.rule_count;i++) {
        const LpCssRule *original=&sheet.rules[i];
        LpCssCompound universal={.tag_match=0xff};
        LpCssRule rule={.layer_order=UINT16_MAX,.chain=&universal,.chain_len=1,
                       .decls=original->decls,.decl_count=original->decl_count};
        LpCssStylesheet view=sheet;
        view.rules=&rule; view.rule_count=1;
        view.has_before_rules=false; view.has_after_rules=false; view.has_placeholder_rules=false;
        LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.style_parent=&root};
        LpComputedStyle style={0};
        Audit audit={.stage="isolated-rule",.original_rule=i};
        options.context=&audit;
        LpCssComputeStatus status=lpcss_cascade_compute_checked(&view,&node,&parent,vp,&style,&options);
        printf("{\"kind\":\"rule\",\"originalRule\":%u,\"declarations\":%u,\"status\":%d,\"diagnostics\":%zu,"
               "\"absenceOfDiagnostic\":\"unclassified\",\"originalSelectorsAndGuardsEvaluated\":false}\n",
               i,original->decl_count,status,audit.events);
        declarations+=original->decl_count; events+=audit.events;
        if (status!=LP_CSS_COMPUTE_OK) failures++;
        lp_computed_style_free(&style);
        /* Only the owning original sheet is freed; view borrows all data. */
    }
    printf("{\"kind\":\"summary\",\"rules\":%u,\"declarations\":%zu,\"diagnostics\":%zu,\"computeRefusals\":%zu}\n",
           sheet.rule_count,declarations,events,failures);
    lp_computed_style_free(&parent);
    lpcss_stylesheet_free(&sheet);
    return ferror(stdout)?2:failures?1:0;
}
