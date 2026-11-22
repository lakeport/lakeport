/* POSIX spelling used by the portable C engine on the Windows CRT. */
#ifndef LP_WINDOWS_STRINGS_H
#define LP_WINDOWS_STRINGS_H
#include <string.h>
#define strcasecmp _stricmp
#define strncasecmp _strnicmp
#endif
