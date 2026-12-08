#ifndef WALK_H
#define WALK_H
#include <stdint.h>

enum { WALK_OTHER = 0, WALK_FILE = 1, WALK_DIR = 2, WALK_MOUNT = 3 };

typedef struct {
    const char *name;
    int type;
    uint32_t flags;
    uint32_t links;
    uint64_t inode;
    int64_t allocated;
    int64_t modified;
} walk_entry;

typedef void (*walk_callback)(void *context, const walk_entry *entry);

/// Lists one directory. Never follows symlinks. Returns 0, or errno.
int walk_list(const char *path, walk_callback callback, void *context);
#endif
