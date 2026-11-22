#ifndef LP_CSS_TOKEN_BOUNDARY_H
#define LP_CSS_TOKEN_BOUNDARY_H
/* Private lexical boundary classification for CSS value serialization.
 * CSS Syntax3 section9: comments preserve adjacent token identities without
 * manufacturing whitespace tokens (notably around calc '+' and '-').
 * This is not a property grammar or a complete stylesheet tokenizer. */
#include <stdbool.h>
#include <stddef.h>
typedef enum {
    LP_CT_OTHER, LP_CT_SPACE, LP_CT_COMMENT, LP_CT_IDENT, LP_CT_FUNCTION,
    LP_CT_URL, LP_CT_AT_KEYWORD, LP_CT_HASH, LP_CT_NUMBER, LP_CT_PERCENTAGE,
    LP_CT_DIMENSION, LP_CT_CDC, LP_CT_MINUS, LP_CT_HASH_DELIM, LP_CT_AT,
    LP_CT_DOT, LP_CT_PLUS, LP_CT_SLASH, LP_CT_STAR, LP_CT_PERCENT, LP_CT_OPEN
} LpCssBoundaryKind;
typedef struct { LpCssBoundaryKind kind; size_t length; } LpCssBoundaryToken;
static bool lp_ct_space(unsigned char c){return c==' '||c=='\t'||c=='\n'||c=='\r'||c=='\f';}
static bool lp_ct_digit(unsigned char c){return c>='0'&&c<='9';}
static bool lp_ct_hex(unsigned char c){return lp_ct_digit(c)||(c>='a'&&c<='f')||(c>='A'&&c<='F');}
static bool lp_ct_name_start(unsigned char c){return (c>='a'&&c<='z')||(c>='A'&&c<='Z')||c=='_'||c>=128;}
static bool lp_ct_name(unsigned char c){return lp_ct_name_start(c)||lp_ct_digit(c)||c=='-';}
static bool lp_ct_escape(const char *s,size_t n){return n>=2&&s[0]=='\\'&&s[1]!='\n'&&s[1]!='\r'&&s[1]!='\f';}
static bool lp_ct_ident_start(const char *s,size_t n){
    if(!n)return false;
    if(lp_ct_name_start((unsigned char)s[0])||lp_ct_escape(s,n))return true;
    return s[0]=='-'&&n>1&&(lp_ct_name_start((unsigned char)s[1])||s[1]=='-'||lp_ct_escape(s+1,n-1));
}
static size_t lp_ct_escape_end(const char *s,size_t n){
    size_t i=1;
    if(i<n&&lp_ct_hex((unsigned char)s[i])){
        size_t digits=0;while(i<n&&digits<6&&lp_ct_hex((unsigned char)s[i])){i++;digits++;}
        if(i<n&&lp_ct_space((unsigned char)s[i])){if(s[i]=='\r'&&i+1<n&&s[i+1]=='\n')i++;i++;}
    }else if(i<n){unsigned char c=(unsigned char)s[i++];if(c>=192){while(i<n&&((unsigned char)s[i]&192)==128)i++;}}
    return i;
}
static size_t lp_ct_name_end(const char *s,size_t n){
    size_t i=0;while(i<n){if(lp_ct_name((unsigned char)s[i]))i++;else if(lp_ct_escape(s+i,n-i))i+=lp_ct_escape_end(s+i,n-i);else break;}return i;
}
static bool lp_ct_number_start(const char *s,size_t n){
    size_t i=0;if(n&&(s[0]=='+'||s[0]=='-'))i++;
    return i<n&&(lp_ct_digit((unsigned char)s[i])||(s[i]=='.'&&i+1<n&&lp_ct_digit((unsigned char)s[i+1])));
}
static size_t lp_ct_number_end(const char *s,size_t n){
    size_t i=0;if(i<n&&(s[i]=='+'||s[i]=='-'))i++;
    while(i<n&&lp_ct_digit((unsigned char)s[i]))i++;
    if(i+1<n&&s[i]=='.'&&lp_ct_digit((unsigned char)s[i+1])){i+=2;while(i<n&&lp_ct_digit((unsigned char)s[i]))i++;}
    if(i<n&&(s[i]=='e'||s[i]=='E')){size_t e=i+1;if(e<n&&(s[e]=='+'||s[e]=='-'))e++;if(e<n&&lp_ct_digit((unsigned char)s[e])){i=e+1;while(i<n&&lp_ct_digit((unsigned char)s[i]))i++;}}
    return i;
}
static LpCssBoundaryToken lp_css_boundary_token(const char *s,size_t n){
    LpCssBoundaryToken t={LP_CT_OTHER,n?1:0};if(!n)return t;
    if(lp_ct_space((unsigned char)s[0])){t.kind=LP_CT_SPACE;while(t.length<n&&lp_ct_space((unsigned char)s[t.length]))t.length++;return t;}
    if(n>=2&&s[0]=='/'&&s[1]=='*'){t.kind=LP_CT_COMMENT;t.length=2;while(t.length<n&&!(s[t.length-1]=='*'&&s[t.length]=='/'))t.length++;if(t.length<n)t.length++;return t;}
    if(s[0]=='\''||s[0]=='"'){
        char q=s[0];while(t.length<n){char c=s[t.length++];if(c==q||c=='\n'||c=='\r'||c=='\f')break;if(c=='\\'&&t.length<n){if(s[t.length]=='\r'&&t.length+1<n&&s[t.length+1]=='\n')t.length++;t.length++;}}return t;
    }
    if(n>=3&&s[0]=='-'&&s[1]=='-'&&s[2]=='>'){t.kind=LP_CT_CDC;t.length=3;return t;}
    if(n>=4&&s[0]=='<'&&s[1]=='!'&&s[2]=='-'&&s[3]=='-'){t.length=4;return t;}
    if(lp_ct_number_start(s,n)){
        t.length=lp_ct_number_end(s,n);t.kind=LP_CT_NUMBER;
        if(lp_ct_ident_start(s+t.length,n-t.length)){t.kind=LP_CT_DIMENSION;t.length+=lp_ct_name_end(s+t.length,n-t.length);}
        else if(t.length<n&&s[t.length]=='%'){t.kind=LP_CT_PERCENTAGE;t.length++;}
        return t;
    }
    if((s[0]=='#'||s[0]=='@')&&n>1&&((s[0]=='#'&&lp_ct_name((unsigned char)s[1]))||lp_ct_ident_start(s+1,n-1)||lp_ct_escape(s+1,n-1))){t.kind=s[0]=='#'?LP_CT_HASH:LP_CT_AT_KEYWORD;t.length=1+lp_ct_name_end(s+1,n-1);return t;}
    if(lp_ct_ident_start(s,n)){
        t.kind=LP_CT_IDENT;t.length=lp_ct_name_end(s,n);
        if(t.length<n&&s[t.length]=='('){
            bool url=t.length==3&&(s[0]=='u'||s[0]=='U')&&(s[1]=='r'||s[1]=='R')&&(s[2]=='l'||s[2]=='L');
            t.kind=LP_CT_FUNCTION;t.length++;
            if(url){size_t i=t.length;while(i<n&&lp_ct_space((unsigned char)s[i]))i++;
                if(i==n||(s[i]!='\''&&s[i]!='"')){t.kind=LP_CT_URL;while(t.length<n){if(s[t.length]==')'){t.length++;break;}if(lp_ct_escape(s+t.length,n-t.length))t.length+=lp_ct_escape_end(s+t.length,n-t.length);else t.length++;}}
            }
        }return t;
    }
    switch(s[0]){case '-':t.kind=LP_CT_MINUS;break;case '#':t.kind=LP_CT_HASH_DELIM;break;case '@':t.kind=LP_CT_AT;break;case '.':t.kind=LP_CT_DOT;break;case '+':t.kind=LP_CT_PLUS;break;case '/':t.kind=LP_CT_SLASH;break;case '*':t.kind=LP_CT_STAR;break;case '%':t.kind=LP_CT_PERCENT;break;case '(':t.kind=LP_CT_OPEN;break;default:break;}
    return t;
}
static bool lp_css_boundary_needs_comment(LpCssBoundaryKind left,LpCssBoundaryKind right){
    bool name=right==LP_CT_IDENT||right==LP_CT_FUNCTION||right==LP_CT_URL;
    bool number=right==LP_CT_NUMBER||right==LP_CT_PERCENTAGE||right==LP_CT_DIMENSION;
    bool continuation=name||number||right==LP_CT_MINUS||right==LP_CT_CDC;
    switch(left){
    case LP_CT_IDENT:return continuation||right==LP_CT_OPEN;
    case LP_CT_AT_KEYWORD:case LP_CT_HASH:case LP_CT_DIMENSION:case LP_CT_HASH_DELIM:case LP_CT_MINUS:return continuation;
    case LP_CT_NUMBER:return name||number||right==LP_CT_CDC||right==LP_CT_PERCENT;
    case LP_CT_AT:return name||right==LP_CT_MINUS||right==LP_CT_CDC;
    case LP_CT_DOT:case LP_CT_PLUS:return number;
    case LP_CT_SLASH:return right==LP_CT_STAR;
    default:return false;
    }
}
#endif
