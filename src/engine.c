#define _XOPEN_SOURCE 700
#include <ftw.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

static size_t links, broken, loops;
static const char *mode;

static int visit(const char *path, const struct stat *info, int type, struct FTW *pos)
{
    (void)info;
    (void)pos;
    if (type == FTW_DNR || type == FTW_NS) {
        fprintf(stderr, "Cannot examine %s\n", path);
        return 1;
    }
    if (type != FTW_SL) return 0;
    links++;
    struct stat target;
    const char *state = "valid";
    if (stat(path, &target)) {
        switch (errno) {
        case ELOOP: loops++; state = "loop-or-depth"; break;
        case ENOENT: case ENOTDIR: broken++; state = "missing"; break;
        default: perror(path); return 1;
        }
    }
    if (!strcmp(mode,"list") || (!strcmp(mode,"broken") && strcmp(state,"valid"))) {
        printf("%s\t", state);
        for (const unsigned char *p = (const unsigned char *)path; *p; ++p) {
            if (*p < 32 || *p >= 127 || *p == '\\') printf("\\x%02x", *p);
            else putchar(*p);
        }
        putchar('\n');
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 4) return 2;
    mode = argv[1];
    if (nftw(argv[3], visit, 32, FTW_PHYS)) return 1;
    printf("links=%zu missing=%zu loop_or_depth=%zu\n", links, broken, loops);
    if (fflush(stdout) || ferror(stdout)) return 1;
    return !strcmp(mode,"check") && broken+loops > strtoul(argv[2],NULL,10) ? 3 : 0;
}
