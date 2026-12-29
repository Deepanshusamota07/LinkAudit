#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

# Native implementation. Keep the quoted delimiter so Bash leaves C intact.
native_source() {
    cat <<'END_NATIVE_C'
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
END_NATIVE_C
}

# Compile once per source revision. Publish atomically for concurrent runs.
prepare_engine() {
    local cache digest
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/linkaudit"
    digest=$(native_source | sha256sum)
    engine="$cache/${digest%% *}"
    mkdir -p -- "$cache"
    if [[ ! -O $cache || -L $cache || $(stat -c %a -- "$cache") != 700 ]]; then
        printf 'Expected a private cache directory (0700) at %s\n' "$cache" >&2
        return 1
    fi
    if [[ ! -x $engine ]]; then
        (
            stage=$(mktemp -d -- "$cache/.compile.XXXXXXXX")
            trap 'rm -rf -- "$stage"' EXIT
            native_source | "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Wpedantic -x c - -o "$stage/program"
            mv -fT -- "$stage/program" "$engine"
        )
    fi
}

if [[ ${1-} == --build ]]; then
    prepare_engine
    exit 0
fi


# --- Options ---
fail() { printf '%s\n' "$2" >&2; exit "$1"; }

config() {
    local row
    [[ -f $1 && -r $1 ]] || fail 2 'Unreadable configuration'
    while IFS= read -r row || [[ -n $row ]]; do
        case $row in
            ''|'#'*) ;;
            limit=*) limit=${row#*=} ;;
            color=*) color=${row#*=} ;;
            *) fail 2 'Unknown config entry' ;;
        esac
    done < "$1"
}

parse() {
    local file=${XDG_CONFIG_HOME:-$HOME/.config}/linkaudit/config
    limit=0 color=auto quiet=0 dry=0 output=
    if [[ ${1-} == --help ]]; then usage; exit 0; fi
    if [[ ${1-} == --config ]]; then
        config "${2-}"; shift 2
    elif [[ -e $file ]]; then
        config "$file"
    fi
    while (($#)); do
        case $1 in
            --help|-h) usage; exit 0 ;;
            --quiet) quiet=1 ;;
            --dry-run) dry=1 ;;
            --plain) color=never ;;
            --limit|--color|--output)
                [[ -n ${2-} ]] || fail 2 "Missing value for $1"
                printf -v "${1#--}" '%s' "$2"; shift ;;
            *) break ;;
        esac
        shift
    done
    [[ $limit =~ ^(0|[1-9][0-9]{0,8})$ ]] || fail 2 'Invalid limit'
    [[ $color =~ ^(auto|never|always)$ ]] || fail 2 'Invalid color'
    (($# >= 2)) || fail 2 'See --help for usage'
    action=$1
    shift
    args=("$@")
}

usage() {
    cat <<'HELP'
Inventory symbolic links and flag invalid targets
Usage: linkaudit [options] list|broken|check DIR
List shows all links. Broken shows missing targets and resolution loops or depth errors. Check returns 3 when the combined count exceeds the limit. Physical traversal never descends through symlinks. Target checks can resolve outside the tree. Permission failures stop the scan. Nonprintable path bytes and backslashes appear as hex escapes.

--config FILE (first)   --limit N (default 0)   --output NEWFILE
--color auto|always|never   --plain   --quiet   --dry-run   --help
HELP
}

parse "$@"

# --- Actions ---
case $action in
    list|broken|check) ;;
    *) fail 2 'Invalid command' ;;
esac
((${#args[@]} == 1)) || fail 2 'Expected one DIR'
input=${args[0]}
[[ -d $input && ! -L $input ]] || fail 1 'Expected a directory'
run() {
    "$engine" "$action" "$limit" "${args[@]}"
}

if ((dry)); then
    printf 'Plan: %q ' "$action"
    printf '%q ' "${args[@]}"
    printf '(limit %s, output %q)\n' "$limit" "${output:-stdout}"
    exit 0
fi

prepare_engine

# Keep machine-readable reports free of terminal control sequences.
if [[ -n $output ]]; then
    dir=$(dirname -- "$output")
    exec 9<"$dir"
    flock -n 9 || fail 75 'Output directory busy'
    [[ ! -e $output && ! -L $output ]] || fail 1 'Report already exists'
    tmp=$(mktemp -- "$dir/.report.XXXXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    rc=0
    run 9<&- >"$tmp" || rc=$?
    ((rc == 0 || rc == 3)) || exit "$rc"
    ln -T -- "$tmp" "$output"
    exit "$rc"
elif ((quiet)); then
    run >/dev/null
elif [[ $color == always || ( $color == auto && -t 1 && -z ${NO_COLOR-} ) ]]; then
    run | awk '{printf "\033[36m%s\033[0m\n",$0}'
else
    run
fi
