/* Included once after the existing dependency-free CSS colour/length helpers.
 * Precision values never pass through ARGB8 during conversion/interpolation. */
#include "lp_color_gradient.h"
#define LPCG_PI 3.14159265358979323846
typedef struct {uint64_t remaining;} LpcgWork;
static bool lpcg_charge(LpcgWork *work,uint64_t units){
 if(!work)return true;
 if(work->remaining<units)return false;
 work->remaining-=units;return true;
}
static double lpcg_clamp(double v,double lo,double hi){return fmax(lo,fmin(hi,v));}
LpColorValue lp_color_value_from_argb(uint32_t c){LpColorValue v={{((c>>16)&255)/255.,((c>>8)&255)/255.,(c&255)/255.},(c>>24)/255.,LP_COLOR_SRGB,0,true};return v;}
static bool lpcg_polar(LpColorSpace s){return s==LP_COLOR_OKLCH||s==LP_COLOR_LCH;}
static bool lpcg_lab(LpColorSpace s){return s==LP_COLOR_LAB||s==LP_COLOR_LCH;}
static bool lpcg_oklab(LpColorSpace s){return s==LP_COLOR_OKLAB||s==LP_COLOR_OKLCH;}
static unsigned lpcg_component_group(LpColorSpace space){
 return space==LP_COLOR_SRGB||space==LP_COLOR_LINEAR_SRGB||space==LP_COLOR_P3?0:lpcg_polar(space)?2:1;
}
LpValueStatus lp_color_value_convert(const LpColorValue *v,LpColorSpace space,LpColorValue *out){
 if(!v||!out||v->space<LP_COLOR_SRGB||v->space>LP_COLOR_P3||space<LP_COLOR_SRGB||space>LP_COLOR_P3||(v->missing&~15u))return LP_VALUE_INVALID;
 for(int i=0;i<3;i++)if(!isfinite(v->c[i]))return LP_VALUE_INVALID;
 if(!isfinite(v->alpha))return LP_VALUE_INVALID;
 LpColorValue result=*v;if(v->space==space){*out=result;return LP_VALUE_OK;}
 double c[3],rgb[3];for(int i=0;i<3;i++)c[i]=(v->missing&(1u<<i))?0:v->c[i];
 if(lpcg_polar(v->space)){double h=c[2]*LPCG_PI/180,ch=c[1];c[1]=ch*cos(h);c[2]=ch*sin(h);}
 if(lpcg_lab(v->space))color_lab_rgb(c,rgb);
 else if(lpcg_oklab(v->space))color_oklab_rgb(c,rgb);
 else if(v->space==LP_COLOR_LINEAR_SRGB)for(int i=0;i<3;i++)rgb[i]=color_gamma(c[i]);
 else if(v->space==LP_COLOR_P3){
  double r=color_linear(c[0]),g=color_linear(c[1]),b=color_linear(c[2]);
  rgb[0]=color_gamma(1.2249401763*r-.2249401763*g);rgb[1]=color_gamma(-.0420569547*r+1.0420569547*g);rgb[2]=color_gamma(-.0196375546*r-.0786360456*g+1.0982736001*b);
 }else memcpy(rgb,c,sizeof(rgb));
 if(lpcg_lab(space))color_rgb_lab(rgb,c);
 else if(lpcg_oklab(space))color_rgb_oklab(rgb,c);
 else if(space==LP_COLOR_LINEAR_SRGB)for(int i=0;i<3;i++)c[i]=color_linear(rgb[i]);
 else if(space==LP_COLOR_P3){
  double r=color_linear(rgb[0]),g=color_linear(rgb[1]),b=color_linear(rgb[2]);
  c[0]=color_gamma(.8224619687*r+.1775380313*g);c[1]=color_gamma(.0331941989*r+.9668058011*g);c[2]=color_gamma(.0170826307*r+.0723974407*g+.9105199286*b);
 }else memcpy(c,rgb,sizeof(c));
 if(lpcg_polar(space)){double chroma=hypot(c[1],c[2]);c[2]=atan2(c[2],c[1])*180/LPCG_PI;if(c[2]<0)c[2]+=360;c[1]=chroma;}
 for(int i=0;i<3;i++)if(!isfinite(c[i]))return LP_VALUE_RESOURCE;
 memcpy(result.c,c,sizeof(c));result.space=space;result.missing=v->missing&8;
 /* CSS Color4 §13.4: carry individual analogous axes, then carry the
  * remaining analogous set only when every source member is missing. */
 static const uint8_t categories[3][3]={{0,1,2},{3,4,5},{3,6,7}}; /* RGB; L,a,b; L,C,H */
 unsigned source_group=lpcg_component_group(v->space),target_group=lpcg_component_group(space);
 unsigned source_remaining=7,target_remaining=7;
 for(unsigned i=0;i<3;i++)for(unsigned j=0;j<3;j++)if(categories[source_group][i]==categories[target_group][j]){
  source_remaining&=~(1u<<i);target_remaining&=~(1u<<j);
  if(v->missing&(1u<<i))result.missing|=(uint8_t)(1u<<j);
 }
 if(source_remaining&&(v->missing&source_remaining)==source_remaining)result.missing|=(uint8_t)target_remaining;
 if(lpcg_polar(space)&&result.c[1]<=(space==LP_COLOR_OKLCH?.000004:.0015)){
  result.missing|=4;if(result.c[1]>0)result.c[1]=0;
 }
 *out=result;
 return LP_VALUE_OK;
}
static LpValueStatus lpcg_interpolation_color(const LpColorValue *value,LpColorSpace space,LpColorValue *out){
 LpColorValue source=*value;
 /* Authored powerless hues act normally in their own space. Conversion for
  * interpolation makes them missing before analogous-component carry. */
 if(source.space!=space&&lpcg_polar(source.space)&&source.c[1]<=(source.space==LP_COLOR_OKLCH?.000004:.0015)){
  source.missing|=4;if(source.c[1]>0)source.c[1]=0;
 }
 return lp_color_value_convert(&source,space,out);
}
static LpValueStatus lpcg_interpolate(const LpColorValue *a,const LpColorValue *b,LpColorSpace space,int hue,double t,LpColorValue *out){
 LpColorValue x,y;LpValueStatus status=lpcg_interpolation_color(a,space,&x);if(status!=LP_VALUE_OK)return status;status=lpcg_interpolation_color(b,space,&y);if(status!=LP_VALUE_OK)return status;
 double av[4]={x.c[0],x.c[1],x.c[2],x.alpha},bv[4]={y.c[0],y.c[1],y.c[2],y.alpha};uint8_t both=x.missing&y.missing;
 for(int i=0;i<4;i++){if(x.missing&(1u<<i))av[i]=(y.missing&(1u<<i))?0:bv[i];if(y.missing&(1u<<i))bv[i]=av[i];}
 if(lpcg_polar(space)){
  double d=bv[2]-av[2];
  if(hue==0){if(d>180)av[2]+=360;else if(d< -180)bv[2]+=360;}
  else if(hue==1){if(d>0&&d<180)av[2]+=360;else if(d<=0&&d> -180)bv[2]+=360;}
  else if(hue==2&&d<0)bv[2]+=360;else if(hue==3&&d>0)av[2]+=360;
 }
 *out=x;out->space=space;out->alpha=av[3]*(1-t)+bv[3]*t;out->missing=both;out->legacy_srgb=false;
 for(int i=0;i<3;i++)out->c[i]=((lpcg_polar(space)&&i==2)||(both&8))?av[i]*(1-t)+bv[i]*t:out->alpha>0?(av[i]*av[3]*(1-t)+bv[i]*bv[3]*t)/out->alpha:0;
 return LP_VALUE_OK;
}
static bool lpcg_in_gamut(const LpColorValue *v){return v->c[0]>=0&&v->c[0]<=1&&v->c[1]>=0&&v->c[1]<=1&&v->c[2]>=0&&v->c[2]<=1;}
static LpColorValue lpcg_clip(LpColorValue v){for(int i=0;i<3;i++)v.c[i]=lpcg_clamp(v.c[i],0,1);return v;}
static LpValueStatus lpcg_delta_ok(const LpColorValue *a,const LpColorValue *b,double *out){
 LpColorValue x,y;LpValueStatus status=lp_color_value_convert(a,LP_COLOR_OKLAB,&x);if(status!=LP_VALUE_OK)return status;
 status=lp_color_value_convert(b,LP_COLOR_OKLAB,&y);if(status!=LP_VALUE_OK)return status;
 double delta=hypot(x.c[0]-y.c[0],hypot(x.c[1]-y.c[1],x.c[2]-y.c[2]));
 if(!isfinite(delta))return LP_VALUE_RESOURCE;
 *out=delta;return LP_VALUE_OK;
}
static LpValueStatus lpcg_output(const LpColorValue *value,LpColorValue *out,LpcgWork *work){
 if(!value||!out)return LP_VALUE_INVALID;
 if(!lpcg_charge(work,1))return LP_VALUE_RESOURCE; /* output conversion/gamut check */
 LpColorValue rgb;LpValueStatus status=lp_color_value_convert(value,LP_COLOR_SRGB,&rgb);if(status!=LP_VALUE_OK)return status;
 /* CSS Color4 binary-search local MINDE output gamut mapping, JND .02OKLab.
  * Intermediate colours remain extended; only this physical boundary maps. */
 if(!lpcg_in_gamut(&rgb)){
  LpColorValue original;status=lp_color_value_convert(value,LP_COLOR_OKLCH,&original);if(status!=LP_VALUE_OK)return status;
  if(original.c[0]>=1)rgb.c[0]=rgb.c[1]=rgb.c[2]=1;
  else if(original.c[0]<=0)rgb.c[0]=rgb.c[1]=rgb.c[2]=0;
  else{
   double lo=0,hi=original.c[1];bool min_in_gamut=true;LpColorValue clipped=lpcg_clip(rgb);
   /* CSS Color4 §14.2.2 steps12-14 apply to the original colour before
    * binary search. Near-gamut colours must not lose extra chroma. */
   if(!lpcg_charge(work,1))return LP_VALUE_RESOURCE; /* original-clip delta check */
   double initial_delta;status=lpcg_delta_ok(&rgb,&clipped,&initial_delta);if(status!=LP_VALUE_OK)return status;
   for(int iteration=0;initial_delta>=.02&&iteration<64&&hi-lo>.0001;iteration++){
    if(!lpcg_charge(work,1))return LP_VALUE_RESOURCE;
    LpColorValue current=original;current.c[1]=(lo+hi)/2;status=lp_color_value_convert(&current,LP_COLOR_SRGB,&rgb);if(status!=LP_VALUE_OK)return status;
    if(min_in_gamut&&lpcg_in_gamut(&rgb)){lo=current.c[1];clipped=rgb;continue;}
    clipped=lpcg_clip(rgb);double de;status=lpcg_delta_ok(&rgb,&clipped,&de);if(status!=LP_VALUE_OK)return status;
    if(de<.02){if(.02-de<.0001)break;min_in_gamut=false;lo=current.c[1];}else hi=current.c[1];
   }rgb=clipped;
  }
 }
 rgb.alpha=(value->missing&8)?0:lpcg_clamp(value->alpha,0,1);*out=rgb;return LP_VALUE_OK;
}
LpValueStatus lp_color_value_argb(const LpColorValue *value,uint32_t *out){
 if(!out)return LP_VALUE_INVALID;
 LpColorValue rgb;LpValueStatus status=lpcg_output(value,&rgb,NULL);if(status!=LP_VALUE_OK)return status;
 uint32_t a=(uint32_t)floor(rgb.alpha*255+.5),channels[3];
 for(int i=0;i<3;i++)channels[i]=(uint32_t)floor(lpcg_clamp(rgb.c[i],0,1)*255+.5);
 *out=(a<<24)|(channels[0]<<16)|(channels[1]<<8)|channels[2];return LP_VALUE_OK;
}
static bool lpcg_space(const char *s,LpColorSpace *out){
 const char *names[]={"srgb","srgb-linear","oklab","lab","oklch","lch","display-p3"};for(int i=0;i<7;i++)if(streq_ci(s,names[i])){*out=(LpColorSpace)i;return true;}return false;
}
static LpValueStatus lpcg_color_ctx(CssEvalContext *ctx, const char *raw,const LpColorValue *current,LpColorValue *out,unsigned depth,unsigned *nodes);
static void lpcg_tokens_free(char **tokens,size_t n){for(size_t i=0;i<n;i++)free(tokens[i]);}
static LpValueStatus lpcg_tokens_ctx(CssEvalContext *ctx, const char *s,char separator,char **tokens,size_t capacity,size_t *count){
    (void)ctx;
 *count=0;const char *start=s;unsigned depth=0;char quote=0;
 for(const char *p=s;;p++){
  char c=*p;if(quote){if(!c){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_INVALID));}if(c=='\\'&&p[1]){p++;continue;}if(c==quote)quote=0;continue;}
  if(c=='\''||c=='"'){quote=c;continue;}if(c=='('){if(++depth>16){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_RESOURCE));}}
  else if(c==')'){if(!depth){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_INVALID));}depth--;}
  bool split=!depth&&(c==separator||(separator==' '&&(c=='\t'||c=='\n'||c=='\r'||c=='\f')));
  if((!c)||split){
   const char *a=start,*b=p;while(a<b&&isspace((unsigned char)*a))a++;while(b>a&&isspace((unsigned char)b[-1]))b--;
   if(b>a){if(*count==capacity){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_RESOURCE));}tokens[*count]=sdup_n_ctx(ctx, a,(size_t)(b-a));if(!tokens[*count]){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_OOM));}(*count)++;}
   else if(separator!=' '){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_INVALID));}
   start=p+1;
  }
  if(!c){if(depth){lpcg_tokens_free(tokens,*count);*count=0;return css_eval_value_status(ctx, (LP_VALUE_INVALID));}break;}
 }
 return css_eval_value_status(ctx, (LP_VALUE_OK));
}
static LpValueStatus lpcg_alpha_syntax_ctx(CssEvalContext *ctx, const char *args,bool comma,bool slash){
    (void)ctx;
 char *parts[4]={0};size_t n=0;LpValueStatus status=LP_VALUE_OK;
 if(comma){
  status=lpcg_tokens_ctx(ctx, args,',',parts,4,&n);if(status==LP_VALUE_OK&&(n!=3&&n!=4))status=LP_VALUE_INVALID;
  for(size_t i=0;i<n;i++)for(const char *p=parts[i];*p;p++)if(isspace((unsigned char)*p))status=LP_VALUE_INVALID;
 }else if(slash){
  status=lpcg_tokens_ctx(ctx, args,'/',parts,2,&n);
  if(status==LP_VALUE_OK&&n!=2)status=LP_VALUE_INVALID;
  if(status==LP_VALUE_OK){
   char *tokens[4]={0};size_t count=0;status=lpcg_tokens_ctx(ctx, parts[0],' ',tokens,4,&count);if(status==LP_VALUE_OK&&count!=3)status=LP_VALUE_INVALID;lpcg_tokens_free(tokens,count);
   count=0;if(status==LP_VALUE_OK){status=lpcg_tokens_ctx(ctx, parts[1],' ',tokens,2,&count);if(status==LP_VALUE_OK&&count!=1)status=LP_VALUE_INVALID;}lpcg_tokens_free(tokens,count);
  }
 }
 lpcg_tokens_free(parts,n);return css_eval_value_status(ctx, (status));
}
static LpValueStatus lpcg_color_ctx(CssEvalContext *ctx, const char *raw,const LpColorValue *current,LpColorValue *out,unsigned depth,unsigned *nodes){
    (void)ctx;
 if(depth>16||++*nodes>4096)return css_eval_value_status(ctx, (LP_VALUE_RESOURCE));
 char *t=trim_dup_ctx(ctx, raw);if(!t)return css_eval_value_status(ctx, (LP_VALUE_OOM));size_t len=strlen(t);LpValueStatus status=LP_VALUE_INVALID;
 if(!len){free(t);return css_eval_value_status(ctx, (status));}
 if(streq_ci(t,"currentcolor")){if(current){*out=*current;status=LP_VALUE_OK;}free(t);return css_eval_value_status(ctx, (status));}
 if(!strchr(t,'(')){
  LpColor packed;if(parse_css_color_ctx(ctx, t,0xff000000,&packed,NULL)){*out=lp_color_value_from_argb(packed);status=LP_VALUE_OK;}
  else if(!invalid_literal_color_ctx(ctx, t))status=LP_VALUE_UNSUPPORTED;
  free(t);return css_eval_value_status(ctx, (status));
 }
 char *open=strchr(t,'(');if(t[len-1]!=')'){free(t);return css_eval_value_status(ctx, (status));}
 char *fn=sdup_n_ctx(ctx, t,(size_t)(open-t)),*args=sdup_n_ctx(ctx, open+1,len-(size_t)(open-t)-2);if(!fn||!args){free(fn);free(args);free(t);return css_eval_value_status(ctx, (LP_VALUE_OOM));}
 ascii_lower_in_place(fn);LpColorValue v={{0,0,0},1,LP_COLOR_SRGB,0,false};
 const char *a_trim=skip_value_trivia(args,NULL);
 bool is_color_fn=streq_ci(fn,"rgb")||streq_ci(fn,"rgba")||streq_ci(fn,"hsl")||streq_ci(fn,"hsla")||streq_ci(fn,"hwb")||
                  streq_ci(fn,"lab")||streq_ci(fn,"lch")||streq_ci(fn,"oklab")||streq_ci(fn,"oklch")||streq_ci(fn,"color");
 bool is_rel_fn=is_color_fn&&starts_ci(a_trim,"from")&&a_trim[4]!='\0'&&(isspace((unsigned char)a_trim[4])||(a_trim[4]=='/'&&a_trim[5]=='*'));
 bool is_ext_color=streq_ci(fn,"color")&&(starts_ci(a_trim,"a98-rgb")||starts_ci(a_trim,"prophoto-rgb")||starts_ci(a_trim,"rec2020")||starts_ci(a_trim,"xyz"));
 bool is_calc_color=is_color_fn&&strchr(args,'(')!=NULL;
 if(streq_ci(fn,"light-dark")||is_rel_fn||is_ext_color||is_calc_color){
  double cur_srgb[3]={0,0,0},cur_alpha=1.0;bool has_cur=false;
  if(current){
   LpColorValue cur_rgb;
   if(lp_color_value_convert(current,LP_COLOR_SRGB,&cur_rgb)==LP_VALUE_OK){
    cur_srgb[0]=cur_rgb.c[0];cur_srgb[1]=cur_rgb.c[1];cur_srgb[2]=cur_rgb.c[2];
    cur_alpha=(cur_rgb.missing&8)?0.0:cur_rgb.alpha;has_cur=true;
   }
  }
  LpRelRgb rel;bool def_inv=false;
  if(parse_css_color_f_depth_ctx(ctx,t,has_cur,cur_srgb,cur_alpha,&rel,NULL,&def_inv,depth)){
   v.c[0]=rel.srgb[0];v.c[1]=rel.srgb[1];v.c[2]=rel.srgb[2];v.alpha=rel.alpha;
   v.space=LP_COLOR_SRGB;v.missing=rel.missing;v.legacy_srgb=false;status=LP_VALUE_OK;
  }else if(ctx&&ctx->resource_failed){status=LP_VALUE_RESOURCE;}
  else if(def_inv){status=LP_VALUE_INVALID;}
  else{status=LP_VALUE_UNSUPPORTED;}
 }else if(streq_ci(fn,"color-mix")){
  char *parts[3]={0};size_t n=0;status=lpcg_tokens_ctx(ctx, args,',',parts,3,&n);
  if(status==LP_VALUE_OK&&n==3){
   char *head[4]={0};size_t nh=0;status=lpcg_tokens_ctx(ctx, parts[0],' ',head,4,&nh);LpColorSpace space=LP_COLOR_SRGB;int hue=0;
   if(status==LP_VALUE_OK&&(nh==2||nh==4)&&streq_ci(head[0],"in")&&lpcg_space(head[1],&space)){
    bool valid=nh==2;
    if(nh==4&&lpcg_polar(space)&&streq_ci(head[3],"hue")){
     const char *modes[]={"shorter","longer","increasing","decreasing"};for(int i=0;i<4;i++)if(streq_ci(head[2],modes[i])){hue=i;valid=true;}
    }
    if(!valid)status=LP_VALUE_INVALID;
    else{
     LpColorValue values[2];double weight[2]={.5,.5};bool specified[2]={false,false};
     for(int i=0;i<2&&status==LP_VALUE_OK;i++){
      char *tok[2]={0};size_t nt=0;status=lpcg_tokens_ctx(ctx, parts[i+1],' ',tok,2,&nt);const char *color=NULL;
      if(status==LP_VALUE_OK){
       for(size_t j=0;j<nt;j++){
        size_t l=strlen(tok[j]);if(l&&tok[j][l-1]=='%'){if(specified[i]||!color_number(tok[j],1,&weight[i])||weight[i]<0||weight[i]>1)status=LP_VALUE_INVALID;specified[i]=true;}else if(color)status=LP_VALUE_INVALID;else color=tok[j];
       }
       if(!color)status=LP_VALUE_INVALID;else if(status==LP_VALUE_OK)status=lpcg_color_ctx(ctx, color,current,&values[i],depth+1,nodes);
      }lpcg_tokens_free(tok,nt);
     }
     if(!specified[0]&&specified[1])weight[0]=1-weight[1];
     if(!specified[1]&&specified[0])weight[1]=1-weight[0];
     double sum=weight[0]+weight[1];if(sum<=0)status=LP_VALUE_INVALID;
     if(status==LP_VALUE_OK){status=css_eval_value_status(ctx, lpcg_interpolate(&values[0],&values[1],space,hue,weight[1]/sum,&v));v.alpha*=fmin(sum,1);}
    }
   }else if(status==LP_VALUE_OK)status=LP_VALUE_UNSUPPORTED;
   lpcg_tokens_free(head,nh);
  }else if(status==LP_VALUE_OK)status=LP_VALUE_INVALID;
  lpcg_tokens_free(parts,n);
 }else if(streq_ci(fn,"rgb")||streq_ci(fn,"rgba")||streq_ci(fn,"hsl")||streq_ci(fn,"hsla")||streq_ci(fn,"hwb")){
  bool rgb=starts_ci(fn,"rgb"),hwb=streq_ci(fn,"hwb"),comma=strchr(args,',')!=NULL,slash=strchr(args,'/')!=NULL;
  if(comma&&slash)status=LP_VALUE_INVALID;
  else{
   LpValueStatus syntax=lpcg_alpha_syntax_ctx(ctx, args,comma,slash);
   for(char *p=args;*p;p++)if(*p==','||*p=='/')*p=' ';
   char *parts[4]={0};size_t n=0;status=lpcg_tokens_ctx(ctx, args,' ',parts,4,&n);
   if(status==LP_VALUE_OK&&syntax!=LP_VALUE_OK)status=syntax;
   if(status==LP_VALUE_OK&&(n==3||n==4)){
    bool valid=syntax==LP_VALUE_OK&&(comma||slash||n==3);
    for(size_t i=0;i<n;i++)if(strchr(parts[i],'(')){status=LP_VALUE_UNSUPPORTED;valid=false;}
    for(size_t i=0;i<n;i++){
     if(streq_ci(parts[i],"none")){if(comma)valid=false;v.missing|=(uint8_t)(1u<<(i==3?3:i));}
    }
    if(n==4){valid=valid&&color_number(parts[3],1,&v.alpha);v.alpha=lpcg_clamp(v.alpha,0,1);}
    if(rgb){
     for(int i=0;i<3;i++){double d;valid=valid&&color_number(parts[i],255,&d);if(valid)v.c[i]=lpcg_clamp(d/255,0,1);}
     if(comma){bool percent=strchr(parts[0],'%')!=NULL;for(int i=1;i<3;i++)if((strchr(parts[i],'%')!=NULL)!=percent)valid=false;}
    }else{
     double h=0,a=0,b=0;valid=valid&&color_hue_ctx(ctx, parts[0],&h)&&color_number(parts[1],1,&a)&&color_number(parts[2],1,&b);
     if(!strchr(parts[1],'%')&&!streq_ci(parts[1],"none"))valid=false;
     if(!strchr(parts[2],'%')&&!streq_ci(parts[2],"none"))valid=false;
     a=lpcg_clamp(a,0,1);b=lpcg_clamp(b,0,1);h=fmod(h,360);if(h<0)h+=360;
     for(int i=0;i<3;i++){double k=fmod((i==0?0:i==1?8:4)+h/30,12);v.c[i]=b-a*fmin(b,1-b)*fmax(-1,fmin(fmin(k-3,9-k),1));}
     if(hwb){
      double white=a,black=b,hh=h/60;int sector=(int)floor(hh);double f=hh-sector,rgb0[3]={0,0,0};
      if(sector==0){rgb0[0]=1;rgb0[1]=f;}else if(sector==1){rgb0[0]=1-f;rgb0[1]=1;}else if(sector==2){rgb0[1]=1;rgb0[2]=f;}else if(sector==3){rgb0[1]=1-f;rgb0[2]=1;}else if(sector==4){rgb0[0]=f;rgb0[2]=1;}else{rgb0[0]=1;rgb0[2]=1-f;}
      for(int i=0;i<3;i++)v.c[i]=white+black>=1?white/(white+black):rgb0[i]*(1-white-black)+white;
     }
     /* Missing HSL/HWB components need analogous conversion handling, not RGB
      * axis masks. Keep unsupported until that source-space DTO is present. */
     if(v.missing&7){status=LP_VALUE_UNSUPPORTED;valid=false;}
    }
    v.legacy_srgb=v.missing==0;if(status!=LP_VALUE_UNSUPPORTED)status=valid?LP_VALUE_OK:LP_VALUE_INVALID;
   }else if(status==LP_VALUE_OK)status=LP_VALUE_INVALID;
   lpcg_tokens_free(parts,n);
  }
 }else{
  bool generic=streq_ci(fn,"color");LpColorSpace space;
  if(!generic&&(!lpcg_space(fn,&space)||!(space==LP_COLOR_OKLAB||space==LP_COLOR_OKLCH||space==LP_COLOR_LAB||space==LP_COLOR_LCH)))status=LP_VALUE_UNSUPPORTED;
  else{
   char *slash[2]={0};size_t ns=0;status=lpcg_tokens_ctx(ctx, args,'/',slash,2,&ns);
   char *parts[4]={0};size_t np=0;if(status==LP_VALUE_OK)status=lpcg_tokens_ctx(ctx, slash[0],' ',parts,4,&np);
   bool valid=status==LP_VALUE_OK&&np==(generic?4u:3u);
   if(generic&&valid){if(!lpcg_space(parts[0],&space)||!(space==LP_COLOR_SRGB||space==LP_COLOR_LINEAR_SRGB||space==LP_COLOR_P3)){status=LP_VALUE_UNSUPPORTED;valid=false;}}
   if(valid){
    v.space=space;bool polar=lpcg_polar(space),ok=lpcg_oklab(space);
    if(ns==2){if(streq_ci(slash[1],"none"))v.missing|=8;valid=color_number(slash[1],1,&v.alpha);v.alpha=lpcg_clamp(v.alpha,0,1);}
    for(int i=0;i<3&&valid;i++){
     const char *part=parts[i+(generic?1:0)];if(strchr(part,'(')){status=LP_VALUE_UNSUPPORTED;valid=false;break;}if(streq_ci(part,"none"))v.missing|=(uint8_t)(1u<<i);
     double full=generic?1:i==0?(ok?1:100):(ok?.4:polar&&i==1?150:125);
     valid=polar&&i==2?color_hue_ctx(ctx, part,&v.c[i]):color_number(part,full,&v.c[i]);
    }
    if(!generic){v.c[0]=lpcg_clamp(v.c[0],0,ok?1:100);if(polar){v.c[1]=fmax(0,v.c[1]);v.c[2]=fmod(v.c[2],360);if(v.c[2]<0)v.c[2]+=360;}}
    if(status!=LP_VALUE_UNSUPPORTED)status=valid?LP_VALUE_OK:LP_VALUE_INVALID;
   }else if(status==LP_VALUE_OK)status=LP_VALUE_INVALID;
   lpcg_tokens_free(parts,np);lpcg_tokens_free(slash,ns);
  }
 }
 if(status==LP_VALUE_OK)*out=v;
 free(fn);free(args);free(t);return css_eval_value_status(ctx, (status));
}
static LpValueStatus lp_color_value_parse_ctx(CssEvalContext *ctx, const char *s,size_t length,const LpColorValue *current,LpColorValue *out){
    (void)ctx;
 if(!s||!out)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 if(length>65536)return css_eval_value_status(ctx, (LP_VALUE_RESOURCE));
 if(memchr(s,0,length))return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 char *copy=sdup_n_ctx(ctx, s,length);if(!copy)return css_eval_value_status(ctx, (LP_VALUE_OOM));unsigned nodes=0;LpColorValue v;LpValueStatus status=lpcg_color_ctx(ctx, copy,current,&v,0,&nodes);free(copy);if(status==LP_VALUE_OK)*out=v;return css_eval_value_status(ctx, (status));
}
/* Definite unsupported units/functions must not masquerade as invalid syntax
 * under NOT supports. Known bad bare dimensions still reject definitively. */
static LpValueStatus lpcg_length_ctx(CssEvalContext *ctx, const char *text,UnitCtx units,LpCssLength *out){
    (void)ctx;
 if(parse_css_length_ctx(ctx, text,units,true,true,false,false,out))return css_eval_value_status(ctx, (LP_VALUE_OK));
 char *end;double value=strtod(text,&end);
 if(end!=text)return css_eval_value_status(ctx, (supports_invalid_dimension(text)?LP_VALUE_INVALID:LP_VALUE_UNSUPPORTED));
 if(strchr(text,'('))return css_eval_value_status(ctx, (LP_VALUE_UNSUPPORTED));
 (void)value;return css_eval_value_status(ctx, (LP_VALUE_INVALID));
}
typedef struct {LpColorValue color;LpCssLength pos;bool has_pos;} LpcgStop;
struct LpPreciseGradient {unsigned count;LpcgStop stops[64];bool has_hint[63];LpCssLength hint[63];bool explicit_space;LpColorSpace space;double angle;int corner_x,corner_y,hue;bool radial,circle,conic,repeating,has_center;unsigned radial_size;LpCssLength center_x,center_y;};
struct LpPreparedGradient {unsigned count;LpColorSpace space;LpColorValue colors[64];double positions[64],hints[63];bool has_hint[63];double width,height,dx,dy,length;bool radial,conic,repeating;double cx,cy,rx,ry,from_rad;int hue;};
static bool lpcg_angle(const char *s,double *angle){if(!s||!*s)return false;if(is_css_math_fn(s)){CssEvalContext ctx={0};float deg=0.0f;if(!parse_angle_deg_ctx(&ctx,s,&deg)||!isfinite(deg))return false;*angle=(double)deg;return true;}char *end;double v=strtod(s,&end);if(end==s||!isfinite(v))return false;if(streq_ci(end,"deg")){}else if(streq_ci(end,"grad"))v*=.9;else if(streq_ci(end,"rad"))v*=180/LPCG_PI;else if(streq_ci(end,"turn"))v*=360;else if(*end||v!=0)return false;*angle=v;return true;}
static bool lpcg_conic_pos_ctx(CssEvalContext *ctx,const char *s,LpCssLength *out){
 (void)ctx;
 double ang=0;
 if(lpcg_angle(s,&ang)){*out=lp_len_pct((float)(ang/3.6));return true;}
 if(is_css_math_fn(s)){UnitCtx u={16,16,800,600,8,8,800,600};LpCssLength l;if(parse_css_length_ctx(ctx,s,u,true,true,false,false,&l)&&l.kind==LP_LEN_VALUE&&l.px==0.0f&&isfinite(l.pct)){*out=l;return true;}}
 char *end=NULL;double v=strtod(s,&end);
 if(end!=s&&isfinite(v)&&end[0]=='%'&&end[1]=='\0'){*out=lp_len_pct((float)v);return true;}
 return false;
}
static LpValueStatus lpcg_parse_at_pos_ctx(CssEvalContext *ctx,char **toks,size_t n,UnitCtx u,LpCssLength *out_x,LpCssLength *out_y){
 if(n<1||n>4)return LP_VALUE_INVALID;
 *out_x=lp_len_pct(50.0f);*out_y=lp_len_pct(50.0f);
 if(n==1){
  if(streq_ci(toks[0],"left")){*out_x=lp_len_pct(0.0f);return LP_VALUE_OK;}
  if(streq_ci(toks[0],"right")){*out_x=lp_len_pct(100.0f);return LP_VALUE_OK;}
  if(streq_ci(toks[0],"top")){*out_y=lp_len_pct(0.0f);return LP_VALUE_OK;}
  if(streq_ci(toks[0],"bottom")){*out_y=lp_len_pct(100.0f);return LP_VALUE_OK;}
  if(streq_ci(toks[0],"center"))return LP_VALUE_OK;
  return lpcg_length_ctx(ctx,toks[0],u,out_x);
 }
 if(n==2){
  bool first_y=streq_ci(toks[0],"top")||streq_ci(toks[0],"bottom");
  bool second_x=streq_ci(toks[1],"left")||streq_ci(toks[1],"right");
  const char *sx=(first_y||second_x)?toks[1]:toks[0];
  const char *sy=(first_y||second_x)?toks[0]:toks[1];
  if(streq_ci(sx,"left"))*out_x=lp_len_pct(0.0f);
  else if(streq_ci(sx,"right"))*out_x=lp_len_pct(100.0f);
  else if(streq_ci(sx,"center"))*out_x=lp_len_pct(50.0f);
  else {LpValueStatus st=lpcg_length_ctx(ctx,sx,u,out_x);if(st!=LP_VALUE_OK)return st;}
  if(streq_ci(sy,"top"))*out_y=lp_len_pct(0.0f);
  else if(streq_ci(sy,"bottom"))*out_y=lp_len_pct(100.0f);
  else if(streq_ci(sy,"center"))*out_y=lp_len_pct(50.0f);
  else {LpValueStatus st=lpcg_length_ctx(ctx,sy,u,out_y);if(st!=LP_VALUE_OK)return st;}
  return LP_VALUE_OK;
 }
 return LP_VALUE_UNSUPPORTED;
}
static LpValueStatus lp_gradient_value_parse_uctx(CssEvalContext *ctx, const char *raw,size_t length,const LpColorValue *current,UnitCtx u,LpPreciseGradient **out){
    (void)ctx;
 if(!out)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 *out=NULL;if(!raw)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 if(length>65536)return css_eval_value_status(ctx, (LP_VALUE_RESOURCE));
 if(memchr(raw,0,length))return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 double contexts[4]={u.em_px,u.rem_px,u.vw_px,u.vh_px};
 for(unsigned i=0;i<4;i++)if(!isfinite(contexts[i])||contexts[i]<0)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 char *t=sdup_n_ctx(ctx, raw,length);if(!t)return css_eval_value_status(ctx, (LP_VALUE_OOM));char *trim=trim_dup_ctx(ctx, t);free(t);t=trim;if(!t)return css_eval_value_status(ctx, (LP_VALUE_OOM));
 size_t nlen=strlen(t),prefix_len=0;
 bool radial=false,conic=false,repeating=false;
 if(starts_ci(t,"linear-gradient(")){prefix_len=16;}
 else if(starts_ci(t,"repeating-linear-gradient(")){prefix_len=26;repeating=true;}
 else if(starts_ci(t,"radial-gradient(")){prefix_len=16;radial=true;}
 else if(starts_ci(t,"repeating-radial-gradient(")){prefix_len=26;radial=true;repeating=true;}
 else if(starts_ci(t,"conic-gradient(")){prefix_len=15;conic=true;}
 else if(starts_ci(t,"repeating-conic-gradient(")){prefix_len=25;conic=true;repeating=true;}
 else{free(t);return css_eval_value_status(ctx, (LP_VALUE_UNSUPPORTED));}
 if(nlen<prefix_len+2||t[nlen-1]!=')'){free(t);return css_eval_value_status(ctx, (LP_VALUE_INVALID));}t[nlen-1]=0;
 LpPreciseGradient *g=(LpPreciseGradient*)css_eval_calloc(ctx, 1,sizeof(*g));if(!g){free(t);return css_eval_value_status(ctx, (LP_VALUE_OOM));}
 g->angle=conic?0:180;g->radial=radial;g->conic=conic;g->repeating=repeating;
 g->center_x=lp_len_pct(50.0f);g->center_y=lp_len_pct(50.0f);
 char *args[129]={0};size_t n=0;LpValueStatus status=lpcg_tokens_ctx(ctx, t+prefix_len,',',args,129,&n);size_t first=0;
 if(status==LP_VALUE_OK&&n){
  char *head[12]={0};size_t nh=0;status=lpcg_tokens_ctx(ctx, args[0],' ',head,12,&nh);double ignored_angle=0;
  bool prelude=false;
  if(conic){
   prelude=nh&&(streq_ci(head[0],"from")||streq_ci(head[0],"at")||streq_ci(head[0],"in"));
  }else{
   prelude=nh&&(streq_ci(head[0],"to")||streq_ci(head[0],"in")||lpcg_angle(head[0],&ignored_angle));
   if(radial&&nh&&(streq_ci(head[0],"circle")||streq_ci(head[0],"ellipse")||streq_ci(head[0],"at")||starts_ci(head[0],"closest-")||starts_ci(head[0],"farthest-")))prelude=true;
   if(radial&&nh){
    char *end;strtod(head[0],&end);bool numeric=end!=head[0];
    bool math=is_css_math_fn(head[0]);
    if(numeric||math){LpCssLength radius;LpValueStatus rs=lpcg_length_ctx(ctx, head[0],u,&radius);if(rs==LP_VALUE_OK||rs==LP_VALUE_UNSUPPORTED)prelude=true;}
   }
  }
  if(prelude&&status==LP_VALUE_OK){
   first=1;size_t in=nh;for(size_t i=0;i<nh;i++)if(streq_ci(head[i],"in")){if(in!=nh){status=LP_VALUE_INVALID;break;}in=i;}
   bool method_tokens[12]={0};
   if(in<nh){
    method_tokens[in]=true;
    if(in+1>=nh)status=LP_VALUE_INVALID;
    else if(!lpcg_space(head[in+1],&g->space)){
     const char *known[]={"hsl","hwb","xyz","xyz-d50","xyz-d65","a98-rgb","prophoto-rgb","rec2020","display-p3-linear"};
     bool recognized=starts_ci(head[in+1],"--");for(unsigned k=0;k<sizeof(known)/sizeof(*known);k++)if(streq_ci(head[in+1],known[k]))recognized=true;
     status=recognized?LP_VALUE_UNSUPPORTED:LP_VALUE_INVALID;
    }else if(g->space==LP_COLOR_P3)status=LP_VALUE_UNSUPPORTED;
    else{
     g->explicit_space=true;method_tokens[in+1]=true;
     if(in+2<nh){
      const char *modes[]={"shorter","longer","increasing","decreasing"};
      for(unsigned k=0;k<4;k++)if(streq_ci(head[in+2],modes[k])){
       if(!lpcg_polar(g->space)||in+3>=nh||!streq_ci(head[in+3],"hue"))status=LP_VALUE_INVALID;
       else{g->hue=(int)k;method_tokens[in+2]=method_tokens[in+3]=true;}
      }
     }
    }
   }
   char *geometry[12];size_t ng=0;for(size_t i=0;i<nh;i++)if(!method_tokens[i])geometry[ng++]=head[i];
   if(status==LP_VALUE_OK&&conic){
    bool got_from=false;
    for(size_t i=0;i<ng&&status==LP_VALUE_OK;i++){
     if(streq_ci(geometry[i],"from")){
      if(got_from||i+1>=ng||!lpcg_angle(geometry[i+1],&g->angle))status=LP_VALUE_INVALID;
      else{got_from=true;i++;}
     }else if(streq_ci(geometry[i],"at")){
      status=lpcg_parse_at_pos_ctx(ctx,geometry+i+1,ng-i-1,u,&g->center_x,&g->center_y);
      if(status==LP_VALUE_OK)g->has_center=true;
      break;
     }else status=LP_VALUE_INVALID;
    }
   }else if(status==LP_VALUE_OK&&radial){
    bool shape=false,size=false;
    for(size_t i=0;i<ng;i++){
     if(streq_ci(geometry[i],"circle")||streq_ci(geometry[i],"ellipse")){if(shape)status=LP_VALUE_INVALID;shape=true;g->circle=streq_ci(geometry[i],"circle");}
     else if(streq_ci(geometry[i],"closest-side")||streq_ci(geometry[i],"farthest-side")||streq_ci(geometry[i],"closest-corner")||streq_ci(geometry[i],"farthest-corner")){
      if(size)status=LP_VALUE_INVALID;
      size=true;g->radial_size=streq_ci(geometry[i],"closest-side")?1:streq_ci(geometry[i],"farthest-side")?2:streq_ci(geometry[i],"closest-corner")?3:0;
     }else if(streq_ci(geometry[i],"at")){
      status=lpcg_parse_at_pos_ctx(ctx,geometry+i+1,ng-i-1,u,&g->center_x,&g->center_y);
      if(status==LP_VALUE_OK)g->has_center=true;
      break;
     }else{
      LpCssLength radius;LpValueStatus rs=lpcg_length_ctx(ctx, geometry[i],u,&radius);char *end;double number=strtod(geometry[i],&end);
      status=(rs==LP_VALUE_INVALID||(end!=geometry[i]&&number<0))?LP_VALUE_INVALID:LP_VALUE_UNSUPPORTED;
     }
    }
   }else if(status==LP_VALUE_OK&&ng){
    if(streq_ci(geometry[0],"to")){
     bool valid=ng>=2&&ng<=3;int x=0,y=0;
     for(size_t i=1;i<ng;i++){
      if(streq_ci(geometry[i],"left")||streq_ci(geometry[i],"right")){if(x)valid=false;x=streq_ci(geometry[i],"left")?-1:1;}
      else if(streq_ci(geometry[i],"top")||streq_ci(geometry[i],"bottom")){if(y)valid=false;y=streq_ci(geometry[i],"top")?-1:1;}else valid=false;
     }
     if(!valid)status=LP_VALUE_INVALID;
     g->corner_x=x;g->corner_y=y;
     if(!x)g->angle=y<0?0:180;else if(!y)g->angle=x>0?90:270;
    }else if(ng!=1||!lpcg_angle(geometry[0],&g->angle))status=LP_VALUE_INVALID;
   }
  }
  lpcg_tokens_free(head,nh);
 }
 bool pending_hint=false;unsigned nodes=0;
 for(size_t i=first;i<n&&status==LP_VALUE_OK;i++){
  char *tokens[3]={0};size_t nt=0;status=lpcg_tokens_ctx(ctx, args[i],' ',tokens,3,&nt);
  if(status==LP_VALUE_OK&&nt){
   LpColorValue color;LpValueStatus cs=lpcg_color_ctx(ctx, tokens[0],current,&color,0,&nodes);
   if(cs!=LP_VALUE_OK){
    LpCssLength hint;
    LpValueStatus hs=LP_VALUE_INVALID;
    if(nt==1){
     if(conic)hs=lpcg_conic_pos_ctx(ctx,tokens[0],&hint)?LP_VALUE_OK:LP_VALUE_INVALID;
     else hs=lpcg_length_ctx(ctx, tokens[0],u,&hint);
    }
    if(nt==1&&g->count>0&&!pending_hint&&hs==LP_VALUE_OK){
     if(g->count>63)status=LP_VALUE_RESOURCE;else{g->has_hint[g->count-1]=true;g->hint[g->count-1]=hint;pending_hint=true;}
    }else status=(cs==LP_VALUE_INVALID&&hs==LP_VALUE_UNSUPPORTED)?hs:cs;
   }else{
    unsigned copies=nt>1?(unsigned)nt-1:1;if(g->count+copies>64)status=LP_VALUE_RESOURCE;
    for(unsigned k=0;k<copies&&status==LP_VALUE_OK;k++){
     LpcgStop stop={0};stop.color=color;stop.has_pos=nt>1;
     if(stop.has_pos){
      if(conic)status=lpcg_conic_pos_ctx(ctx,tokens[k+1],&stop.pos)?LP_VALUE_OK:LP_VALUE_INVALID;
      else status=lpcg_length_ctx(ctx, tokens[k+1],u,&stop.pos);
     }
     if(status==LP_VALUE_OK)g->stops[g->count++]=stop;
    }pending_hint=false;
   }
  }else if(status==LP_VALUE_OK)status=LP_VALUE_INVALID;
  lpcg_tokens_free(tokens,nt);
 }
 if(status==LP_VALUE_OK&&(!g->count||pending_hint))status=LP_VALUE_INVALID;
 if(status==LP_VALUE_OK&&!g->explicit_space){g->space=LP_COLOR_SRGB;for(unsigned i=0;i<g->count;i++)if(!g->stops[i].color.legacy_srgb)g->space=LP_COLOR_OKLAB;}
 lpcg_tokens_free(args,n);free(t);if(status==LP_VALUE_OK)*out=g;else free(g);return css_eval_value_status(ctx, (status));
}
static LpValueStatus lp_gradient_value_parse_ctx(CssEvalContext *ctx, const char *raw,size_t length,const LpColorValue *current,LpGradientUnits units,LpPreciseGradient **out){
 if(!out)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 *out=NULL;
 double contexts[4]={units.em,units.rem,units.viewport_width,units.viewport_height};
 for(unsigned i=0;i<4;i++)if(!isfinite(contexts[i])||contexts[i]<0)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 UnitCtx u={(float)units.em,(float)units.rem,(float)units.viewport_width,(float)units.viewport_height,0.5f*(float)units.em,0.5f*(float)units.rem,(float)units.viewport_width,(float)units.viewport_height};
 return lp_gradient_value_parse_uctx(ctx,raw,length,current,u,out);
}
static LpPreciseGradient *lp_gradient_value_clone_ctx(CssEvalContext *ctx, const LpPreciseGradient *g){
    (void)ctx;if(!g)return NULL;LpPreciseGradient *out=(LpPreciseGradient*)css_eval_malloc(ctx, sizeof(*out));if(out)memcpy(out,g,sizeof(*out));return out;}
void lp_gradient_value_free(LpPreciseGradient *g){free(g);}
void lp_gradient_prepared_free(LpPreparedGradient *g){free(g);}
static LpValueStatus lp_gradient_prepare_ctx(CssEvalContext *ctx, const LpPreciseGradient *g,double width,double height,LpPreparedGradient **out){
    (void)ctx;
 if(!out)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 *out=NULL;if(!g||!isfinite(width)||!isfinite(height)||width<=0||height<=0||!g->count||g->count>64)return css_eval_value_status(ctx, (LP_VALUE_INVALID));
 LpPreparedGradient *p=(LpPreparedGradient*)css_eval_calloc(ctx, 1,sizeof(*p));if(!p)return css_eval_value_status(ctx, (LP_VALUE_OOM));
 p->count=g->count;p->space=g->space;p->width=width;p->height=height;p->hue=g->hue;
 p->repeating=g->repeating;p->conic=g->conic;
 double cx=width*0.5,cy=height*0.5;
 if(g->has_center){
  float rcx=lp_len_resolve(g->center_x,(float)width),rcy=lp_len_resolve(g->center_y,(float)height);
  if(isfinite(rcx))cx=(double)rcx;
  if(isfinite(rcy))cy=(double)rcy;
 }
 p->cx=cx;p->cy=cy;
 if(g->conic){
  p->from_rad=g->angle*LPCG_PI/180.0;
  p->length=1.0;
 }else{
  double angle=g->angle*LPCG_PI/180;
  if(g->corner_x&&g->corner_y){double vx=g->corner_x*height,vy=g->corner_y*width;/* corner direction perpendicular to the opposite diagonal */double norm=hypot(vx,vy);p->dx=vx/norm;p->dy=vy/norm;}
  else{p->dx=sin(angle);p->dy=-cos(angle);}
  p->length=fabs(p->dx)*width+fabs(p->dy)*height;
  if(g->radial){
   p->radial=true;
   double dl=fabs(cx),dr=fabs(width-cx),dt=fabs(cy),db=fabs(height-cy);
   double dx_min=fmin(dl,dr),dx_max=fmax(dl,dr),dy_min=fmin(dt,db),dy_max=fmax(dt,db);
   if(g->circle){
    double radius=0.0;
    if(g->radial_size==1)radius=fmin(dx_min,dy_min);
    else if(g->radial_size==2)radius=fmax(dx_max,dy_max);
    else if(g->radial_size==3)radius=hypot(dx_min,dy_min);
    else radius=hypot(dx_max,dy_max);
    p->rx=p->ry=radius;
   }else{
    if(g->radial_size==1){p->rx=dx_min;p->ry=dy_min;}
    else if(g->radial_size==2){p->rx=dx_max;p->ry=dy_max;}
    else if(g->radial_size==3){p->rx=dx_min*sqrt(2.0);p->ry=dy_min*sqrt(2.0);}
    else{p->rx=dx_max*sqrt(2.0);p->ry=dy_max*sqrt(2.0);}
   }
   if(p->rx<1e-6)p->rx=1e-6;
   if(p->ry<1e-6)p->ry=1e-6;
   p->length=p->rx;
  }
 }
 if(!isfinite(p->length)){free(p);return css_eval_value_status(ctx, (LP_VALUE_RESOURCE));}
 if(p->length<=0){free(p);return css_eval_value_status(ctx, (LP_VALUE_INVALID));}
 double positions[127]={0};bool known[127]={0};unsigned stop_index[64],hint_index[63]={0},entries=0;LpValueStatus status=LP_VALUE_OK;
 for(unsigned i=0;i<g->count;i++){
  status=css_eval_value_status(ctx, lpcg_interpolation_color(&g->stops[i].color,g->space,&p->colors[i]));if(status!=LP_VALUE_OK)break;
  stop_index[i]=entries;known[entries]=g->stops[i].has_pos;
  if(known[entries]){double pos=lp_len_resolve(g->stops[i].pos,(float)p->length);if(!isfinite(pos)){status=LP_VALUE_INVALID;break;}positions[entries]=pos/p->length;}
  entries++;
  if(i+1<g->count&&g->has_hint[i]){
   hint_index[i]=entries;known[entries]=true;double pos=lp_len_resolve(g->hint[i],(float)p->length);
   if(!isfinite(pos)){status=LP_VALUE_INVALID;break;}positions[entries++]=pos/p->length;
  }
 }
 if(status!=LP_VALUE_OK){free(p);return css_eval_value_status(ctx, (status));}
 if(!known[0]){known[0]=true;positions[0]=0;}
 if(!known[entries-1]){known[entries-1]=true;positions[entries-1]=1;}
 double running=positions[0];for(unsigned i=1;i<entries;i++)if(known[i]){positions[i]=fmax(running,positions[i]);running=positions[i];}
 unsigned last=0;for(unsigned i=1;i<entries;i++)if(known[i]){for(unsigned j=last+1;j<i;j++)positions[j]=positions[last]+(positions[i]-positions[last])*(double)(j-last)/(i-last);last=i;}
 for(unsigned i=0;i<g->count;i++){
  p->positions[i]=positions[stop_index[i]];
  if(i+1<g->count&&g->has_hint[i]){p->has_hint[i]=true;p->hints[i]=positions[hint_index[i]];}
 }

 *out=p;return css_eval_value_status(ctx, (LP_VALUE_OK));
}
size_t lp_gradient_prepared_stop_count(const LpPreparedGradient *p){return p?p->count:0;}
LpValueStatus lp_gradient_prepared_stop(const LpPreparedGradient *p,size_t index,LpColorValue *color,double *position){
 if(!p||index>=p->count||!color||!position)return LP_VALUE_INVALID;
 *color=p->colors[index];*position=p->positions[index];return LP_VALUE_OK;
}
double lp_gradient_parameter(const LpPreparedGradient *p,double x,double y){
 if(!p)return NAN;
 if(p->conic){
  double ang=atan2(x-p->cx,-(y-p->cy))-p->from_rad;
  ang=fmod(ang,2.0*LPCG_PI);
  if(ang<0.0)ang+=2.0*LPCG_PI;
  return ang/(2.0*LPCG_PI);
 }
 if(p->radial)return hypot((x-p->cx)/p->rx,(y-p->cy)/p->ry);
 return ((x-p->width/2)*p->dx+(y-p->height/2)*p->dy)/p->length+.5;
}
static LpValueStatus lpcg_sample(const LpPreparedGradient *p,double t,LpColorValue *out,LpcgWork *work){
 if(!p||!out||!isfinite(t)||!p->count)return LP_VALUE_INVALID;
 if(!lpcg_charge(work,1))return LP_VALUE_RESOURCE;
 if(p->repeating&&p->count>=2){
  double first=p->positions[0],last=p->positions[p->count-1],span=last-first;
  if(span>1e-9){
   double d=fmod(t-first,span);
   if(d<0.0)d+=span;
   t=first+d;
  }
 }
 if(t<p->positions[0]||p->count==1){*out=p->colors[0];return LP_VALUE_OK;}
 unsigned i=0;while(i+1<p->count){
  if(!lpcg_charge(work,1))return LP_VALUE_RESOURCE;
  if(!(t>=p->positions[i+1]))break;
  i++;
 }
 if(i+1==p->count){*out=p->colors[i];return LP_VALUE_OK;}
 if(!lpcg_charge(work,1))return LP_VALUE_RESOURCE; /* interpolation including optional hint */
 double length=p->positions[i+1]-p->positions[i],progress=length>0?(t-p->positions[i])/length:1;
 if(p->has_hint[i]){
  double hint=(p->hints[i]-p->positions[i])/length;
  if(hint<=0)progress=progress<=0?0:1;else if(hint>=1)progress=progress>=1?1:0;else progress=pow(progress,log(.5)/log(hint));
 }
 return lpcg_interpolate(&p->colors[i],&p->colors[i+1],p->space,p->hue,progress,out);
}
LpValueStatus lp_gradient_sample(const LpPreparedGradient *p,double t,LpColorValue *out){return lpcg_sample(p,t,out,NULL);}
void lp_gradient_raster_free(LpGradientRaster *r){if(r){free(r->pixels);memset(r,0,sizeof(*r));}}
LpValueStatus lp_gradient_raster(const LpPreparedGradient *p,double scale,double phase_x,double phase_y,LpGradientRaster *out){
 if(!out)return LP_VALUE_INVALID;
 memset(out,0,sizeof(*out));
 if(!p||!isfinite(scale)||scale<=0||scale>8||!isfinite(phase_x)||!isfinite(phase_y)||phase_x<0||phase_x>=1||phase_y<0||phase_y>=1)return LP_VALUE_INVALID;
 double wd=ceil(p->width*scale+phase_x),hd=ceil(p->height*scale+phase_y);
 if(wd>4096||hd>4096||wd<1||hd<1||wd*hd>4*1024*1024)return LP_VALUE_RESOURCE;
 uint32_t w=(uint32_t)wd,h=(uint32_t)hd;size_t n=(size_t)w*h;
 /* Call-local actual work accounting: cheap large gradients need not pay for
  * absent stops or gamut searches. Memory bounds above remain independent. */
 LpcgWork work={128000000u};
 uint32_t *pixels=(uint32_t*)css_eval_malloc(NULL, n*sizeof(uint32_t));if(!pixels)return LP_VALUE_OOM;
 for(uint32_t y=0;y<h;y++)for(uint32_t x=0;x<w;x++){
  LpColorValue color;double xx=(x+.5-phase_x)/scale,yy=(y+.5-phase_y)/scale;LpValueStatus status=lpcg_sample(p,lp_gradient_parameter(p,xx,yy),&color,&work);LpColorValue rgb;
  if(status==LP_VALUE_OK)status=lpcg_output(&color,&rgb,&work);
  if(status!=LP_VALUE_OK){free(pixels);return status;}
  uint32_t a=(uint32_t)floor(rgb.alpha*255+.5),channels[3];
  for(int i=0;i<3;i++)channels[i]=(uint32_t)floor(lpcg_clamp(rgb.c[i],0,1)*rgb.alpha*255+.5);
  pixels[(size_t)y*w+x]=(a<<24)|(channels[0]<<16)|(channels[1]<<8)|channels[2];
 }
 out->pixels=pixels;out->width=w;out->height=h;out->stride=w*4;out->scale=scale;out->x=-phase_x/scale;out->y=-phase_y/scale;return LP_VALUE_OK;
}
bool lp_gradient_eval_srgb(const LpPreparedGradient *p,double x,double y,double out_rgba[4]){
 if(!p||!out_rgba)return false;
 LpColorValue color,rgb;
 double t=lp_gradient_parameter(p,x,y);
 if(lpcg_sample(p,t,&color,NULL)!=LP_VALUE_OK)return false;
 if(lpcg_output(&color,&rgb,NULL)!=LP_VALUE_OK)return false;
 out_rgba[0]=lpcg_clamp(rgb.c[0],0.0,1.0);
 out_rgba[1]=lpcg_clamp(rgb.c[1],0.0,1.0);
 out_rgba[2]=lpcg_clamp(rgb.c[2],0.0,1.0);
 out_rgba[3]=lpcg_clamp(rgb.alpha,0.0,1.0);
 return true;
}
