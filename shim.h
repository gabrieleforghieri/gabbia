#include <fcntl.h>
#include <sys/mman.h>
#include <zlib.h>
// shm_open è variadica e Swift non può chiamarla.
static inline int gabbia_shm_open(const char *name) { return shm_open(name, O_RDONLY, 0); }
