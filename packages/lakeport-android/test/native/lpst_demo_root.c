/* Explicitly synthetic C transport/session fixture. Produces canonical schema3
 * complete semantic props; never compiled-Lean application evidence. */
#include <lean/lean.h>
#include "../../../lakeport-host/native/data_value.h"
#include "../../../lakeport-desktop/linux/lp2_wire_native.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define EPOCH_OWNER 42u
#define EPOCH_LIFETIME 1u
#define EPOCH_RELOAD 1u
#define MAX_NODES 8192u
#define MAX_TASKS 512u

enum { KIND_UNDECODED = 1, KIND_REFUSED = 2, KIND_INSTALLED = 3 };
enum {
    T_CAPTURE = 0x2400, T_ACK = 0x2401, T_NAMED = 0x2404, T_DRAIN = 0x2405, T_INIT = 0x2407, T_REJECTX = 0x2500,
    T_HEADER = 0x2600, T_CREATE_TEXT = 0x2610, 
    AUTHOR_CONTAINER = 1, T_REMOVE = 0x2614, T_PLACE = 0x2615, T_SET_TEXT = 0x2616, 
    AUTHOR_INPUT_WRITE = 2, T_PRESENTED = 0x2620, T_SNAP_HEADER = 0x2700, T_SNAP_IMAGE = 0x2701
};
enum { TAG_DIV = 0, TAG_SPAN = 1, TAG_HEADER = 2, TAG_SECTION = 3, TAG_MAIN = 4, TAG_ASIDE = 5, TAG_H1 = 8,
       TAG_H2 = 9, TAG_P = 11, TAG_BUTTON = 12, TAG_INPUT = 13 };
enum { OUT_NOCOMMIT = 0, OUT_COMMITTED = 1, OUT_PRESENTED = 2 };
enum { NOCOMMIT_DENIED = 0, NOCOMMIT_NO_HANDLER = 1, NOCOMMIT_OBSERVATION = 2 };
enum { PHASE_IDLE = 0, PHASE_AWAIT_ACK = 1 };
enum { RJ_TRANSPORT = 0, RJ_REFUSED = 1, RJ_CAPACITY = 9, RJ_REQUEST_DECODE = 10 };
enum { TR_EPOCH = 1, TR_SEQUENCE = 2, TR_BUSY = 8, TR_WRONG_PHASE = 10, TR_WRONG_ACK_PHASE = 11,
       TR_WRONG_ACK_GEN = 12, TR_WRONG_ACK_COMMIT = 13 };
enum { RF_ROUTE_WRONG_CODE = 3, RF_ROUTE_UNKNOWN = 4 };

/* ------------------------------------------------------------------------------------------ buffers */
typedef struct {
    uint8_t *p;
    size_t n, cap;
} buf_t;

static void bput(buf_t *b, const void *src, size_t k) {
    if (b->n + k > b->cap) {
        size_t c = b->cap ? b->cap : 512;
        while (c < b->n + k) c *= 2;
        uint8_t *q = (uint8_t *)realloc(b->p, c);
        if (q == NULL) abort(); /* test stub: OOM is fatal */
        b->p = q;
        b->cap = c;
    }
    if (k) memcpy(b->p + b->n, src, k);
    b->n += k;
}
static void bu8(buf_t *b, uint32_t v) {
    uint8_t x = (uint8_t)v;
    bput(b, &x, 1);
}
static void bu32(buf_t *b, uint32_t v) {
    uint8_t x[4] = {(uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24)};
    bput(b, x, 4);
}
static void bfree(buf_t *b) {
    free(b->p);
    memset(b, 0, sizeof *b);
}
static uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

/* Raw-frame record list (the 16-byte frame header is written by frame_of). */
typedef struct {
    buf_t b;
    uint32_t count;
} recs_t;

static void rec(recs_t *r, uint32_t tag, const uint32_t *nums, uint32_t nn, const char *const *texts, uint32_t nt) {
    LpSpanStr *ts=calloc(nt+1,sizeof *ts);
    if(!ts)abort();
    for(uint32_t i=0;i<nt;i++){ts[i].str=(char*)texts[i];ts[i].len=strlen(texts[i]);}
    LpRawRecord record={.tag=tag,.numbers=(uint32_t*)nums,.num_count=nn,.texts=ts,.text_count=nt};
    LpByteBuf bytes;lp_buf_init(&bytes);
    if(!lp_raw_encode(LP_SCHEMA_VERSION,&record,1,&bytes))abort();
    bput(&r->b,bytes.data+16,bytes.len-16);lp_buf_free(&bytes);free(ts);r->count++;
}

/* Record whose numbers end with a Pack: head..., byteLen, ceil(len/4) little-endian words (zero padded). */
static void rec_packed(recs_t *r, uint32_t tag, const uint32_t *head, uint32_t nh, const uint8_t *bytes, uint32_t len) {
    uint32_t words=(len+3u)/4u;
    uint32_t *nums=calloc((size_t)nh+1+words,sizeof *nums);if(!nums)abort();
    memcpy(nums,head,nh*sizeof *nums);nums[nh]=len;
    for(uint32_t i=0;i<len;i++)nums[nh+1+i/4]|=(uint32_t)bytes[i]<<(8*(i%4));
    rec(r,tag,nums,nh+1+words,NULL,0);free(nums);
}

static void frame_of(buf_t *out, const recs_t *const *parts, int n) {
    uint32_t total = 0;
    int i;
    for (i = 0; i < n; i++) total += parts[i]->count;
    bu32(out, 0x5452504Cu); /* LPRT */
    bu32(out, LP_FRAME_VERSION);
    bu32(out, LP_SCHEMA_VERSION);
    bu32(out, total);
    for (i = 0; i < n; i++) bput(out, parts[i]->b.p, parts[i]->b.n);
}

static void rejectx(buf_t *out, uint32_t kind, uint32_t code, uint32_t a, uint32_t b) {
    recs_t r;
    const recs_t *parts[1];
    uint32_t n[6] = {kind, code, a, b, 0, 0};
    memset(&r, 0, sizeof r);
    rec(&r, T_REJECTX, n, 6, NULL, 0);
    parts[0] = &r;
    frame_of(out, parts, 1);
    bfree(&r.b);
}

/* ------------------------------------------------------------------------------------------ DataCodec */
static void nat_blob(buf_t *b, uint64_t v) {
    uint8_t m[8];
    uint32_t k = 0;
    while (v) {
        m[k++] = (uint8_t)(v & 0xffu);
        v >>= 8;
    }
    bu32(b, k);
    bput(b, m, k);
}

/* (.nat, .nat rev) under module epoch 0 */
static void save_command(buf_t *b, uint32_t rev) {
    bu32(b, 0x5444504Cu); /* LPDT */
    bu32(b, 1);
    bu32(b, 0); /* module epoch 0: empty magnitude */
    bu8(b, 2);  /* code nat */
    bu8(b, 3);  /* term nat */
    nat_blob(b, rev);
}

typedef struct {
    const uint8_t *p;
    size_t n, off;
    int bad;
} cur_t;
static uint32_t cu8(cur_t *c) {
    if (c->off + 1 > c->n) { c->bad = 1; return 0; }
    return c->p[c->off++];
}
static uint32_t cu32(cur_t *c) {
    uint32_t v;
    if (c->off + 4 > c->n) { c->bad = 1; return 0; }
    v = rd32(c->p + c->off);
    c->off += 4;
    return v;
}
static uint64_t cnat(cur_t *c) {
    uint32_t len = cu32(c), i;
    uint64_t v = 0;
    if (c->bad || len > 8 || c->off + len > c->n || (len && c->p[c->off + len - 1] == 0)) { c->bad = 1; return 0; }
    for (i = len; i > 0; i--) v = (v << 8) | c->p[c->off + i - 1];
    c->off += len;
    return v;
}
/* Strict decode of a DataCodec payload whose code is `expect_code` (bytes) and whose term is nat or pair nat nat. */
static int decode_nat_payload(const uint8_t *p, size_t n, uint64_t *out) {
    cur_t c = {p, n, 0, 0};
    if (cu32(&c) != 0x5444504Cu || cu32(&c) != 1u || cnat(&c) != 0 || c.bad) return 0;
    if (cu8(&c) != 2u || cu8(&c) != 3u) return 0;
    *out = cnat(&c);
    return !c.bad && c.off == n;
}
static int decode_pair_payload(const uint8_t *p, size_t n, uint64_t *a, uint64_t *b) {
    cur_t c = {p, n, 0, 0};
    if (cu32(&c) != 0x5444504Cu || cu32(&c) != 1u || cnat(&c) != 0 || c.bad) return 0;
    if (cu8(&c) != 6u || cu8(&c) != 2u || cu8(&c) != 2u) return 0; /* code prod nat nat */
    if (cu8(&c) != 8u || cu8(&c) != 3u) return 0;                  /* term pair (nat ...) */
    *a = cnat(&c);
    if (cu8(&c) != 3u) return 0;
    *b = cnat(&c);
    return !c.bad && c.off == n;
}

/* ------------------------------------------------------------------------------------------ app state */
typedef struct {
    uint32_t id, card, title, meta, details;
    uint8_t column, priority, alive, pad;
    char text[96];
} task_t;

typedef struct {
    uint32_t next_id, gen, commit, released, next_seq;
    uint8_t phase, started, field_error, drawer_open;
    uint32_t rev, saved_rev;
    uint32_t app, topbar, brand, summary, status, composer, field, add, board, col[3], col_title[3];
    uint32_t backdrop, drawer, drawer_title, drawer_field, drawer_close, open_task;
    uint32_t pending_commit, pending_rev;
    uint8_t pending;
    char field_value[256];
    uint16_t nchild[MAX_NODES];
    task_t tasks[MAX_TASKS];
    uint32_t ntasks, next_task;
} state_t;

static state_t S;
static int g_initialized;
static const char *const PRIORITY[3] = {"low", "medium", "high"};
static const char *const STATUS[3] = {"todo", "doing", "done"};
static const char *const COLUMN_TITLE[3] = {"To Do", "In Progress", "Done"};

typedef struct {
    recs_t *ops;
} out_t;

static uint32_t new_id(void) { return S.next_id++; }

/* Synthetic authoring state: complete props, never an LPST wire side channel. */
typedef struct { int kind,tag,enabled,styled,created; char *value,*label,*error,*cls,*placeholder; uint32_t flags,drag,drop,parent,index; int pending_place; const char **vars,**attrs; int nv,na; } fixture_node;
static fixture_node F[MAX_NODES];
static void clear_pairs(const char ***pairs,int n){for(int i=0;i<n*2;i++)free((void*)(*pairs)[i]);free(*pairs);*pairs=NULL;}
static void clear_fixture(uint32_t id){fixture_node *f=&F[id];free(f->value);free(f->label);free(f->error);free(f->cls);free(f->placeholder);clear_pairs(&f->vars,f->nv);clear_pairs(&f->attrs,f->na);memset(f,0,sizeof *f);}

static LpDataTerm arena[4096]; static size_t used;
static LpDataTerm *term(int tag){LpDataTerm *t=&arena[used++];if(used>=4096)abort();memset(t,0,sizeof *t);t->tag=tag;return t;}
static LpDataTerm *number(uint32_t v){LpDataTerm *t=term(LP_TERM_NAT);t->nat_le=calloc(4,1);while(v){t->nat_le[t->nat_len++]=v;v>>=8;}return t;}
static LpDataTerm *str(const char *v){LpDataTerm *t=term(LP_TERM_STRING);t->blob=(uint8_t*)(v?v:"");t->blob_len=strlen((char*)t->blob);return t;}
static LpDataTerm *pair(LpDataTerm *a,LpDataTerm *b){LpDataTerm *t=term(LP_TERM_PAIR);t->a=a;t->b=b;return t;}
static LpDataTerm *ctor(uint32_t type,uint32_t tag,LpDataTerm *a){LpDataTerm *t=term(LP_TERM_CTOR),*x=number(type),*y=number(tag);t->nat_le=x->nat_le;t->nat_len=x->nat_len;x->nat_le=NULL;t->nat2_le=y->nat_le;t->nat2_len=y->nat_len;y->nat_le=NULL;t->a=a;return t;}
static LpDataTerm *record(LpDataTerm **v,int n){LpDataTerm *t=term(0);while(n)t=pair(v[--n],t);return t;}
static LpDataTerm *strings(const char **v,int n){if(!n)return ctor(1,0,term(0));if(n==1)return ctor(1,1,pair(str(v[0]),str(v[1])));int half=n/2;return ctor(1,2,pair(strings(v,half),strings(v+2*half,n-half)));}
static LpDataTerm *bindings(int start,int n){if(!n)return ctor(1,0,term(0));if(n==1){LpDataTerm *v[]={number(start),term(0)};return ctor(1,1,record(v,2));}int half=n/2;return ctor(1,2,pair(bindings(start,half),bindings(start+half,n-half)));}
static LpDataTerm *optional(int yes,LpDataTerm *v){LpDataTerm *t=term(yes?LP_TERM_SOME:LP_TERM_NONE);if(yes)t->a=v;return t;}
static void emit_props(out_t *o,uint32_t id,int write_value){
 fixture_node *f=&F[id];used=0;
 LpDataTerm *content;
 if(f->kind==2){LpDataTerm *v[]={str(f->value),term(0),optional(f->error!=NULL,str(f->error)),str(f->placeholder),number(0)};content=ctor(3,2,record(v,5));}
 else if(f->kind==1)content=ctor(3,1,term(0));
 else if(f->kind==6){int tag=f->tag==TAG_H1?1:f->tag==TAG_H2?2:f->tag==TAG_P?4:0;LpDataTerm *v[]={number(tag),str(f->value)};content=ctor(3,6,pair(v[0],v[1]));}
 else content=ctor(3,0,number(f->tag));
 LpDataTerm *pv[]={str(f->cls),strings(f->vars,f->nv),strings(f->attrs,f->na)};
 LpDataTerm *events=bindings(0,3);
 LpDataTerm *v[]={content,str(f->label),term(f->enabled?2:1),events,term(13),term(13),record(pv,3),optional(f->flags&1,number(f->drag)),optional(f->flags&2,number(f->drop))};
 LpDataTerm *props=ctor(4,0,record(v,9));
 LpDataTerm *policy=f->kind==2&&write_value?ctor(5,1,str(f->value)):ctor(5,0,term(0));
 LpRawRecord r={.tag=f->created?0x261b:0x261a,.numbers=&id,.num_count=1,.payload=f->created?pair(props,policy):props};f->created=1;
 LpByteBuf b;lp_buf_init(&b);if(!lp_raw_encode(LP_SCHEMA_VERSION,&r,1,&b))abort();bput(&o->ops->b,b.data+16,b.len-16);o->ops->count++;lp_buf_free(&b);
 for(size_t i=0;i<used;i++){free(arena[i].nat_le);free(arena[i].nat2_le);}
}
static void save_text(char **out,const char *value){free(*out);*out=value?strdup(value):NULL;}
static void op1(out_t *o, uint32_t tag, uint32_t id) {
    uint32_t n[1] = {id};
    if(tag==AUTHOR_CONTAINER){clear_fixture(id);F[id].kind=0;F[id].enabled=1;}else rec(o->ops,tag,n,1,NULL,0);
}
static void op_text(out_t *o, uint32_t tag, uint32_t id, const char *v) {
    if(tag==T_CREATE_TEXT){clear_fixture(id);F[id].kind=6;F[id].enabled=1;} save_text(&F[id].value,v);if(F[id].created)emit_props(o,id,tag==AUTHOR_INPUT_WRITE);
}
static void op_button(out_t *o, uint32_t id, int enabled, const char *label) {
    uint32_t n[2] = {id, enabled ? 1u : 0u};
    const char *t[1] = {label};
    (void)n;(void)t;
    clear_fixture(id);F[id].kind=1;F[id].enabled=enabled;save_text(&F[id].label,label);
}
static void op_input(out_t *o, uint32_t id, const char *label, const char *err, const char *value) {
    uint32_t n[3] = {id, 1, err ? 1u : 0u};
    const char *t[3] = {label, err ? err : "", value};
    (void)n;(void)t;
    clear_fixture(id);F[id].kind=2;F[id].enabled=1;save_text(&F[id].label,label);save_text(&F[id].error,err);save_text(&F[id].value,value);
}
static void op_input_meta(out_t *o, uint32_t id, const char *label, const char *err) {
    save_text(&F[id].label,label);save_text(&F[id].error,err);if(F[id].styled)emit_props(o,id,0);
}
/* Appends id as the last child of parent (0 = root). */
static void op_place(out_t *o, uint32_t id, uint32_t parent) {
    uint32_t n[4] = {id, parent ? 1u : 0u, parent, parent ? S.nchild[parent] : 0u};
    if(F[id].created)rec(o->ops,T_PLACE,n,4,NULL,0);else {F[id].pending_place=1;F[id].parent=parent;F[id].index=n[3];}
    if (parent) S.nchild[parent]++;
}

static void complete_presentation(out_t *o, uint32_t id, uint32_t tag, uint32_t flags, uint32_t drag, uint32_t drop, const char *cls,
                      const char *placeholder, int nv, const char *const *vars, int na, const char *const *attrs) {
    fixture_node *f=&F[id];f->tag=tag;f->flags=flags;f->drag=drag;f->drop=drop;save_text(&f->cls,cls);save_text(&f->placeholder,placeholder);
    clear_pairs(&f->vars,f->nv);clear_pairs(&f->attrs,f->na);
    f->vars=calloc((size_t)nv*2+1,sizeof(char*));f->attrs=calloc((size_t)na*2+1,sizeof(char*));f->nv=nv;f->na=na;
    for(int i=0;i<nv*2;i++){f->vars[i]=strdup(vars[i]);}
    for(int i=0;i<na*2;i++){f->attrs[i]=strdup(attrs[i]);}
    f->styled=1;emit_props(o,id,0);if(f->pending_place){uint32_t n[]={id,f->parent?1u:0u,f->parent,f->index};rec(o->ops,T_PLACE,n,4,NULL,0);f->pending_place=0;}
}
static void forget_presentation(out_t *o,uint32_t id){(void)o;F[id].styled=0;}
static void presentation(out_t *o, uint32_t id, uint32_t tag, const char *cls) { complete_presentation(o, id, tag, 0, 0, 0, cls, "", 0, NULL, 0, NULL); }

static void card_style(out_t *o, const task_t *t) {
    const char *attrs[4] = {"priority", PRIORITY[t->priority], "status", STATUS[t->column]};
    const char *vars[2] = {"--badge", "#dc2626"};
    complete_presentation(o, t->card, TAG_DIV, 1u /* draggable */, t->id, 0, "card", "", t->priority == 2 ? 1 : 0, vars, 2, attrs);
}

static void summary_text(char *dst, size_t cap) {
    uint32_t c[3] = {0, 0, 0}, i;
    for (i = 0; i < S.ntasks; i++) if (S.tasks[i].alive) c[S.tasks[i].column]++;
    snprintf(dst, cap, "%u To Do \xc2\xb7 %u In Progress \xc2\xb7 %u Done", c[0], c[1], c[2]);
}
static const char *status_text(void) { return S.rev > S.saved_rev ? "Saving changes\xe2\x80\xa6" : "All changes saved"; }

static void emit_card(out_t *o, task_t *t) {
    char meta[64];
    t->card = new_id();
    t->title = new_id();
    t->meta = new_id();
    t->details = new_id();
    op1(o, AUTHOR_CONTAINER, t->card);
    op_place(o, t->card, S.col[t->column]);
    card_style(o, t);
    op_text(o, T_CREATE_TEXT, t->title, t->text);
    op_place(o, t->title, t->card);
    presentation(o, t->title, TAG_P, "card-title");
    snprintf(meta, sizeof meta, "%s priority", t->priority == 2 ? "High" : t->priority == 1 ? "Medium" : "Low");
    op_text(o, T_CREATE_TEXT, t->meta, meta);
    op_place(o, t->meta, t->card);
    presentation(o, t->meta, TAG_SPAN, "card-meta");
    op_button(o, t->details, 1, "Details");
    op_place(o, t->details, t->card);
    presentation(o, t->details, TAG_BUTTON, "btn btn-ghost");
}

static task_t *add_task(const char *title, uint8_t column, uint8_t priority) {
    task_t *t;
    if (S.ntasks >= MAX_TASKS) return NULL;
    t = &S.tasks[S.ntasks++];
    memset(t, 0, sizeof *t);
    t->id = S.next_task++;
    t->column = column;
    t->priority = priority;
    t->alive = 1;
    snprintf(t->text, sizeof t->text, "%s", title);
    return t;
}

static void build_initial(out_t *o) {
    char sum[96];
    const char *ph = "Add a new task\xe2\x80\xa6";
    int c;
    uint32_t i;
    S.app = new_id();
    op1(o, AUTHOR_CONTAINER, S.app);
    op_place(o, S.app, 0);
    presentation(o, S.app, TAG_DIV, "app");
    S.topbar = new_id();
    op1(o, AUTHOR_CONTAINER, S.topbar);
    op_place(o, S.topbar, S.app);
    presentation(o, S.topbar, TAG_HEADER, "topbar");
    S.brand = new_id();
    op_text(o, T_CREATE_TEXT, S.brand, "Workspace Board");
    op_place(o, S.brand, S.topbar);
    presentation(o, S.brand, TAG_H1, "brand");
    S.summary = new_id();
    summary_text(sum, sizeof sum);
    op_text(o, T_CREATE_TEXT, S.summary, sum);
    op_place(o, S.summary, S.topbar);
    presentation(o, S.summary, TAG_SPAN, "summary");
    S.status = new_id();
    op_text(o, T_CREATE_TEXT, S.status, status_text());
    op_place(o, S.status, S.topbar);
    presentation(o, S.status, TAG_SPAN, "summary muted");
    S.composer = new_id();
    op1(o, AUTHOR_CONTAINER, S.composer);
    op_place(o, S.composer, S.app);
    presentation(o, S.composer, TAG_SECTION, "composer");
    S.field = new_id();
    op_input(o, S.field, "New task title", NULL, "");
    op_place(o, S.field, S.composer);
    complete_presentation(o, S.field, TAG_INPUT, 0, 0, 0, "field", ph, 0, NULL, 0, NULL);
    S.add = new_id();
    op_button(o, S.add, 1, "Add Task");
    op_place(o, S.add, S.composer);
    presentation(o, S.add, TAG_BUTTON, "btn");
    S.board = new_id();
    op1(o, AUTHOR_CONTAINER, S.board);
    op_place(o, S.board, S.app);
    presentation(o, S.board, TAG_MAIN, "board");
    for (c = 0; c < 3; c++) {
        S.col[c] = new_id();
        op1(o, AUTHOR_CONTAINER, S.col[c]);
        op_place(o, S.col[c], S.board);
        complete_presentation(o, S.col[c], TAG_SECTION, 2u /* dropTarget */, 0, (uint32_t)c + 1u, "column", "", 0, NULL, 0, NULL);
        S.col_title[c] = new_id();
        op_text(o, T_CREATE_TEXT, S.col_title[c], COLUMN_TITLE[c]);
        op_place(o, S.col_title[c], S.col[c]);
        presentation(o, S.col_title[c], TAG_H2, "column-title");
    }
    for (i = 0; i < S.ntasks; i++) emit_card(o, &S.tasks[i]);
}

static void refresh_summary(out_t *o) {
    char sum[96];
    summary_text(sum, sizeof sum);
    op_text(o, T_SET_TEXT, S.summary, sum);
    op_text(o, T_SET_TEXT, S.status, status_text());
}

static task_t *task_by_id(uint64_t id) {
    uint32_t i;
    for (i = 0; i < S.ntasks; i++) if (S.tasks[i].alive && S.tasks[i].id == id) return &S.tasks[i];
    return NULL;
}
static task_t *task_by_details(uint32_t node) {
    uint32_t i;
    for (i = 0; i < S.ntasks; i++) if (S.tasks[i].alive && S.tasks[i].details == node) return &S.tasks[i];
    return NULL;
}

static void open_drawer(out_t *o, task_t *t) {
    S.backdrop = new_id();
    op1(o, AUTHOR_CONTAINER, S.backdrop);
    op_place(o, S.backdrop, S.app);
    presentation(o, S.backdrop, TAG_DIV, "backdrop");
    S.drawer = new_id();
    op1(o, AUTHOR_CONTAINER, S.drawer);
    op_place(o, S.drawer, S.app);
    presentation(o, S.drawer, TAG_ASIDE, "drawer");
    S.drawer_title = new_id();
    op_text(o, T_CREATE_TEXT, S.drawer_title, "Task details");
    op_place(o, S.drawer_title, S.drawer);
    presentation(o, S.drawer_title, TAG_H2, "drawer-title");
    S.drawer_field = new_id();
    op_input(o, S.drawer_field, "Task title", NULL, t->text);
    op_place(o, S.drawer_field, S.drawer);
    complete_presentation(o, S.drawer_field, TAG_INPUT, 0, 0, 0, "field", "Task title", 0, NULL, 0, NULL);
    S.drawer_close = new_id();
    op_button(o, S.drawer_close, 1, "Close");
    op_place(o, S.drawer_close, S.drawer);
    presentation(o, S.drawer_close, TAG_BUTTON, "btn");
    S.drawer_open = 1;
    S.open_task = t->id;
}

static void close_drawer(out_t *o) {
    op1(o, T_REMOVE, S.backdrop);
    op1(o, T_REMOVE, S.drawer);
    S.nchild[S.app] = (uint16_t)(S.nchild[S.app] - 2u);
    /* Explicit REMOVE_NODE_STYLE records for the removed subtree (the host also drops them with the nodes). */
    forget_presentation(o, S.backdrop);
    forget_presentation(o, S.drawer);
    forget_presentation(o, S.drawer_title);
    forget_presentation(o, S.drawer_field);
    forget_presentation(o, S.drawer_close);
    S.drawer_open = 0;
    S.open_task = 0;
}

/* ------------------------------------------------------------------------------------------ requests */
typedef struct {
    uint32_t tag, nn, nt;
    const uint8_t *nums;
    const uint8_t *text;
    uint32_t textlen;
} req_t;

static uint32_t rn(const req_t *r, uint32_t i) { return rd32(r->nums + 4u * i); }

static int parse_req(const uint8_t *p, size_t n, req_t *r) {
    static LpRawFrame frame;
    lp_raw_frame_free(&frame);memset(r,0,sizeof *r);
    if(!lp_raw_decode(p,n,&frame,NULL,0)||frame.schema_version!=LP_SCHEMA_VERSION||frame.record_count!=1)return 0;
    LpRawRecord *record=&frame.records[0];r->tag=record->tag;r->nn=(uint32_t)record->num_count;r->nt=(uint32_t)record->text_count;
    r->nums=(const uint8_t*)record->numbers;
    if(record->text_count){r->text=(const uint8_t*)record->texts[0].str;r->textlen=(uint32_t)record->texts[0].len;}
    return r->nn>=5&&rn(r,4)==0;
}

typedef struct {
    uint32_t outcome, reason;
    int commit;      /* a committed reply: gen/commit advance, phase awaitAck */
    int save;        /* request a held save command */
    int presented;   /* release the pending held command (ack) */
} result_t;

static uint32_t handle(const uint8_t *p, size_t n, uint32_t pubCap, uint32_t heldCap, buf_t *pub, buf_t *held) {
    req_t r;
    recs_t ops, hdr, pres, snap;
    buf_t frame;
    out_t o;
    result_t res;
    state_t saved;
    uint32_t seq;
    const recs_t *parts[3];
    memset(&ops, 0, sizeof ops);
    memset(&hdr, 0, sizeof hdr);
    memset(&pres, 0, sizeof pres);
    memset(&snap, 0, sizeof snap);
    memset(&frame, 0, sizeof frame);
    memset(&res, 0, sizeof res);
    if (!parse_req(p, n, &r)) {
        rejectx(pub, RJ_REQUEST_DECODE, 8 /* invalidRecord */, 0, 0);
        return KIND_UNDECODED;
    }
    if (rn(&r, 0) != EPOCH_OWNER || rn(&r, 1) != EPOCH_LIFETIME || rn(&r, 2) != EPOCH_RELOAD) {
        rejectx(pub, RJ_TRANSPORT, TR_EPOCH, 0, 0);
        return KIND_REFUSED;
    }
    seq = rn(&r, 3);
    if (seq != S.next_seq) {
        rejectx(pub, RJ_TRANSPORT, TR_SEQUENCE, 0, 0);
        return KIND_REFUSED;
    }
    memcpy(&saved, &S, sizeof S);
    o.ops = &ops;
    if (r.tag == T_INIT && r.nn == 5) {
        if (S.started) goto wrong_phase;
        S.started = 1;
        build_initial(&o);
        res.outcome = OUT_COMMITTED;
        res.commit = 1;
    } else if (!S.started) {
        goto wrong_phase;
    } else if (r.tag == T_ACK && r.nn == 7) {
        if (S.phase != PHASE_AWAIT_ACK) { memcpy(&S, &saved, sizeof S); rejectx(pub, RJ_TRANSPORT, TR_WRONG_ACK_PHASE, 0, 0); return KIND_REFUSED; }
        if (rn(&r, 5) != S.gen) { memcpy(&S, &saved, sizeof S); rejectx(pub, RJ_TRANSPORT, TR_WRONG_ACK_GEN, 0, 0); return KIND_REFUSED; }
        if (rn(&r, 6) != S.commit) { memcpy(&S, &saved, sizeof S); rejectx(pub, RJ_TRANSPORT, TR_WRONG_ACK_COMMIT, 0, 0); return KIND_REFUSED; }
        S.phase = PHASE_IDLE;
        S.released = S.commit;
        res.outcome = OUT_PRESENTED;
        res.presented = S.pending;
    } else if (S.phase != PHASE_IDLE) {
        memcpy(&S, &saved, sizeof S);
        rejectx(pub, RJ_TRANSPORT, TR_BUSY, 0, 0);
        return KIND_REFUSED;
    } else if (r.tag == T_CAPTURE && r.nn == 10 && r.nt == 1) {
        uint32_t serial = rn(&r, 6), kind = rn(&r, 7);
        task_t *t;
        res.outcome = OUT_COMMITTED;
        res.commit = 1;
        if (kind == 0 && serial == S.add) {
            if (S.field_value[0] == 0) {
                if (!S.field_error) {
                    S.field_error = 1;
                    op_input_meta(&o, S.field, "New task title", "Please enter a task title");
                }
            } else if ((t = add_task(S.field_value, 0, 1)) != NULL) {
                emit_card(&o, t);
                S.field_value[0] = 0;
                op_text(&o, AUTHOR_INPUT_WRITE, S.field, "");
                S.rev++;
                res.save = 1;
                refresh_summary(&o);
            }
        } else if (kind == 0 && S.drawer_open && serial == S.drawer_close) {
            close_drawer(&o);
        } else if (kind == 0 && (t = task_by_details(serial)) != NULL) {
            if (S.drawer_open) close_drawer(&o);
            open_drawer(&o, t);
        } else if (kind == 1 && serial == S.field) {
            size_t len = r.textlen < sizeof S.field_value - 1 ? r.textlen : sizeof S.field_value - 1;
            memcpy(S.field_value, r.text, len);
            S.field_value[len] = 0;
            save_text(&F[S.field].value,S.field_value);
            if (S.field_error && len > 0) {
                S.field_error = 0;
            }
            op_input_meta(&o, S.field, "New task title", S.field_error ? "Please enter a task title" : NULL);
        } else if (kind == 1 && S.drawer_open && serial == S.drawer_field && (t = task_by_id(S.open_task)) != NULL) {
            size_t len = r.textlen < sizeof t->text - 1 ? r.textlen : sizeof t->text - 1;
            memcpy(t->text, r.text, len);
            t->text[len] = 0;
            op_text(&o, T_SET_TEXT, t->title, t->text);
            S.rev++;
            res.save = 1;
            op_text(&o, T_SET_TEXT, S.status, status_text());
        } else {
            res.outcome = OUT_NOCOMMIT;
            res.reason = NOCOMMIT_NO_HANDLER;
            res.commit = 0;
        }
    } else if (r.tag == T_NAMED && r.nn >= 7) {
        uint32_t id = rn(&r, 5), len = rn(&r, 6);
        const uint8_t *bytes = r.nums + 4u * 7u;
        uint64_t a = 0, b = 0;
        if ((uint64_t)(len + 3u) / 4u != (uint64_t)(r.nn - 7u)) goto wrong_code;
        if (id == 1) {
            if (!decode_nat_payload(bytes, len, &a) || a > S.rev) goto wrong_code;
            res.outcome = OUT_COMMITTED;
            res.commit = 1;
            if (a > S.saved_rev) S.saved_rev = (uint32_t)a;
            op_text(&o, T_SET_TEXT, S.status, status_text());
        } else if (id == 2) {
            task_t *t;
            if (!decode_pair_payload(bytes, len, &a, &b) || b < 1 || b > 3 || (t = task_by_id(a)) == NULL) goto wrong_code;
            if (t->column == (uint8_t)(b - 1)) {
                res.outcome = OUT_NOCOMMIT;
                res.reason = NOCOMMIT_OBSERVATION;
            } else {
                S.nchild[S.col[t->column]]--;
                t->column = (uint8_t)(b - 1);
                op_place(&o, t->card, S.col[t->column]);
                card_style(&o, t);
                S.rev++;
                res.save = 1;
                refresh_summary(&o);
                res.outcome = OUT_COMMITTED;
                res.commit = 1;
            }
        } else {
            memcpy(&S, &saved, sizeof S);
                rejectx(pub, RJ_REFUSED, RF_ROUTE_UNKNOWN, 0, 0);
            return KIND_REFUSED;
        }
    } else {
        goto wrong_phase;
    }

    /* ---- assemble the installed frame ---- */
    if (res.commit) {
        S.gen++;
        S.commit++;
        S.phase = PHASE_AWAIT_ACK;
    }
    S.next_seq = seq + 1u;
    {
        /* Every awaiting acknowledgement delivery holds a summary, including zero commands. */
        uint32_t held_present = S.phase == PHASE_AWAIT_ACK, held_commit = held_present ? S.commit : 0;
        buf_t cmd;
        memset(&cmd, 0, sizeof cmd);
        if (res.save) {
            save_command(&cmd, S.rev);
            held_present = 1;
            held_commit = S.commit;
            S.pending = 1;
            S.pending_commit = S.commit;
            S.pending_rev = S.rev;
            {
                uint32_t sh[9] = {EPOCH_OWNER, EPOCH_LIFETIME, EPOCH_RELOAD, seq, S.gen, S.commit, S.commit, 1, (uint32_t)cmd.n};
                const recs_t *sp[1];
                rec(&snap, T_SNAP_HEADER, sh, 9, NULL, 0);
                rec_packed(&snap, T_SNAP_IMAGE, NULL, 0, cmd.p, (uint32_t)cmd.n);
                sp[0] = &snap;
                frame_of(held, sp, 1);
            }
        }
        if (held_present && !res.save) {
            uint32_t sh[9] = {EPOCH_OWNER, EPOCH_LIFETIME, EPOCH_RELOAD, seq, S.gen, S.commit, S.commit, 0, 0};
            const recs_t *sp[1];
            rec(&snap, T_SNAP_HEADER, sh, 9, NULL, 0);
            sp[0] = &snap;
            frame_of(held, sp, 1);
        }
        if (res.presented) {
            buf_t img;
            uint32_t ph[2] = {S.pending_commit, 0};
            memset(&img, 0, sizeof img);
            save_command(&img, S.pending_rev);
            rec_packed(&pres, T_PRESENTED, ph, 2, img.p, (uint32_t)img.n);
            bfree(&img);
            S.pending = 0;
        }
        {
            uint32_t h[18] = {res.outcome, res.reason, EPOCH_OWNER, EPOCH_LIFETIME, EPOCH_RELOAD, S.gen, S.commit,
                              S.next_seq, S.phase, S.released, held_present, held_commit, res.save ? 1u : 0u,
                              0, 0, 0, 1, 0};
            rec(&hdr, T_HEADER, h, 18, NULL, 0);
        }
        bfree(&cmd);
    }
    parts[0] = &hdr;
    parts[1] = &ops;
    parts[2] = &pres;
    frame_of(&frame, parts, 3);
    if (frame.n > pubCap || held->n > heldCap) {
        uint32_t need_pub = (uint32_t)(frame.n), need_held = (uint32_t)held->n;
        memcpy(&S, &saved, sizeof S); /* do not advance: the host grows and retries the same request */
        bfree(held);
        rejectx(pub, RJ_CAPACITY, 0, need_pub, need_held);
        bfree(&frame);
        bfree(&ops.b);
        bfree(&hdr.b);
        bfree(&pres.b);
        bfree(&snap.b);
        return KIND_REFUSED;
    }
    bput(pub, frame.p, frame.n);
    bfree(&frame);
    bfree(&ops.b);
    bfree(&hdr.b);
    bfree(&pres.b);
    bfree(&snap.b);
    return KIND_INSTALLED;

wrong_code:
    memcpy(&S, &saved, sizeof S);
    bfree(&ops.b);
    rejectx(pub, RJ_REFUSED, RF_ROUTE_WRONG_CODE, 0, 0);
    return KIND_REFUSED;
wrong_phase:
    memcpy(&S, &saved, sizeof S);
    bfree(&ops.b);
    rejectx(pub, RJ_TRANSPORT, TR_WRONG_PHASE, 0, 0);
    return KIND_REFUSED;
}

/* ------------------------------------------------------------------------------------------ root ABI */
static lean_object *mk_bytes(const buf_t *b) {
    lean_object *a = lean_alloc_sarray(1, b->n, b->n);
    if (b->n) memcpy(lean_sarray_cptr(a), b->p, b->n);
    return a;
}

lean_object *initialize_LpstDemoRoot(uint8_t builtin);
lean_object *lakeport_create(lean_object *unit);
lean_object *lakeport_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap);

lean_object *initialize_LpstDemoRoot(uint8_t builtin) {
    (void)builtin;
    g_initialized = 1;
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *lakeport_create(lean_object *unit) {
    lean_object *ctx, *ok;
    (void)unit; /* lean_box(0): scalar, nothing to release */
    for(uint32_t id=0;id<MAX_NODES;id++)clear_fixture(id);
    memset(&S, 0, sizeof S);
    S.next_id = 1;
    S.next_task = 101;
    add_task("Prepare customer demo", 0, 2);
    add_task("Book dentist", 0, 0);
    add_task("Water plants", 0, 1);
    add_task("Write release notes", 1, 1);
    add_task("Fix login bug", 1, 2);
    add_task("Plan sprint", 2, 0);
    add_task("Update docs", 2, 0);
    ctx = lean_alloc_ctor(0, 0, sizeof(uint64_t)); /* opaque context token; state lives in this stub */
    lean_ctor_set_uint64(ctx, 0, (uint64_t)0x4c50535444454d4full);
    ok = lean_alloc_ctor(1, 1, 0); /* Except.ok ctx */
    lean_ctor_set(ok, 0, ctx);
    return ok;
}

lean_object *lakeport_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap) {
    buf_t pub, held;
    uint32_t kind;
    lean_object *st;
    memset(&pub, 0, sizeof pub);
    memset(&held, 0, sizeof held);
    kind = handle(lean_sarray_cptr(req), lean_sarray_size(req), publicCap, heldCap, &pub, &held);
    lean_dec(req);
    st = lean_alloc_ctor(0, 3, 1); /* Stepped: next, pub, held, uint8 kind */
    lean_ctor_set(st, 0, ctx);     /* refused/undecoded: the exact prior context; installed: same opaque token */
    lean_ctor_set(st, 1, mk_bytes(&pub));
    lean_ctor_set(st, 2, mk_bytes(&held));
    lean_ctor_set_uint8(st, sizeof(void *) * 3, (uint8_t)kind);
    bfree(&pub);
    bfree(&held);
    return st;
}
