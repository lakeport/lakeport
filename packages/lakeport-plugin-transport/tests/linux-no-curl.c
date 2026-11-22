/* Negative dependency test only; never part of the production manifest. */
#include <stddef.h>
void *__wrap_dlopen(const char *path,int flags){(void)path;(void)flags;return NULL;}
