#include "walk.h"
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/vnode.h>
#include <time.h>
#include <unistd.h>

// getattrlistbulk returns names and sizes for many entries per system call,
// which is far quicker than readdir plus a stat for every file.
#define BUFFER_SIZE (128 * 1024)
#define TAKE(dst) do { memcpy(&(dst), p, sizeof(dst)); p += sizeof(dst); } while (0)

int walk_list(const char *path, walk_callback callback, void *context) {
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return errno;

    struct attrlist want;
    memset(&want, 0, sizeof want);
    want.bitmapcount = ATTR_BIT_MAP_COUNT;
    want.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_ERROR |
                      ATTR_CMN_OBJTYPE | ATTR_CMN_MODTIME | ATTR_CMN_FLAGS | ATTR_CMN_FILEID;
    want.dirattr = ATTR_DIR_MOUNTSTATUS;
    want.fileattr = ATTR_FILE_LINKCOUNT | ATTR_FILE_ALLOCSIZE;

    char *buffer = malloc(BUFFER_SIZE);
    if (!buffer) { close(fd); return ENOMEM; }
    int result = 0;

    for (;;) {
        int count = getattrlistbulk(fd, &want, buffer, BUFFER_SIZE, 0);
        if (count < 0) { if (errno == EINTR) continue; result = errno; break; }
        if (count == 0) break;

        char *record = buffer;
        for (int i = 0; i < count; i++) {
            uint32_t length;
            memcpy(&length, record, sizeof length);
            const char *p = record + sizeof length;

            attribute_set_t got;
            TAKE(got);
            walk_entry e;
            memset(&e, 0, sizeof e);
            e.links = 1;

            uint32_t error = 0;
            if (got.commonattr & ATTR_CMN_ERROR) TAKE(error);
            if (got.commonattr & ATTR_CMN_NAME) {
                attrreference_t ref;
                const char *base = p;
                TAKE(ref);
                e.name = base + ref.attr_dataoffset;
            }
            if (got.commonattr & ATTR_CMN_OBJTYPE) {
                fsobj_type_t type;
                TAKE(type);
                e.type = type == VDIR ? WALK_DIR : type == VREG ? WALK_FILE : WALK_OTHER;
            }
            if (got.commonattr & ATTR_CMN_MODTIME) {
                struct timespec time;
                TAKE(time);
                e.modified = time.tv_sec;
            }
            if (got.commonattr & ATTR_CMN_FLAGS) TAKE(e.flags);
            if (got.commonattr & ATTR_CMN_FILEID) TAKE(e.inode);
            if (got.dirattr & ATTR_DIR_MOUNTSTATUS) {
                uint32_t status;
                TAKE(status);
                if (e.type == WALK_DIR && (status & DIR_MNTSTATUS_MNTPOINT)) e.type = WALK_MOUNT;
            }
            if (got.fileattr & ATTR_FILE_LINKCOUNT) TAKE(e.links);
            if (got.fileattr & ATTR_FILE_ALLOCSIZE) {
                off_t size;
                TAKE(size);
                e.allocated = size;
            }
            if (e.name && !error) callback(context, &e);
            record += length;
        }
    }
    free(buffer);
    close(fd);
    return result;
}
