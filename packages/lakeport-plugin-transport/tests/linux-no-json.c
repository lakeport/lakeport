#include <string.h>
#include <stddef.h>
void *__real_dlopen(const char*,int);
void *__wrap_dlopen(const char *name,int flags){return name&&!strcmp(name,"libjson-c.so.5")?NULL:__real_dlopen(name,flags);}
