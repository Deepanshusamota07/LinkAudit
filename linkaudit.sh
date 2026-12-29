#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

# Older checkouts used --build to prepare a binary. Bash runs directly.
if [[ ${1-} == --build ]]; then exit 0; fi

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
# Escape control bytes, keeping spaces and ordinary punctuation readable.
show_path() {
    local text=$1 byte i
    for ((i=0; i<${#text}; i++)); do
        byte=${text:i:1}
        if [[ $byte == [[:print:]] && $byte != '\' ]]; then
            printf '%s' "$byte"
        else
            printf '\\x%02x' "'$byte"
        fi
    done
    printf '\n'
}

run() {
    local dir=$input prefix= path state error links=0 broken=0 loops=0
    if [[ $dir != /* && $dir != ./* ]]; then prefix=./; fi
    find -P "$prefix$dir" -type l -print0 | (
        while IFS= read -r -d '' path; do
            links=$((links+1))
            state=valid
            if ! error=$(stat -L -- "$path" 2>&1 >/dev/null); then
                case $error in
                    *'Too many levels of symbolic links')
                        state=loop-or-depth; loops=$((loops+1)) ;;
                    *'No such file or directory'|*'Not a directory')
                        state=missing; broken=$((broken+1)) ;;
                    *) printf '%s\n' "$error" >&2; exit 1 ;;
                esac
            fi
            if [[ $action == list || ( $action == broken && $state != valid ) ]]; then
                printf '%s\t' "$state"
                show_path "${path#"$prefix"}"
            fi
        done
        printf 'links=%d missing=%d loop_or_depth=%d\n' "$links" "$broken" "$loops"
        if [[ $action == check ]] && ((broken+loops > limit)); then exit 3; fi
    ) || {
        local -a status=("${PIPESTATUS[@]}")
        ((status[0] == 0)) || return 1
        return "${status[1]}"
    }
}

if ((dry)); then
    printf 'Plan: %q ' "$action"
    printf '%q ' "${args[@]}"
    printf '(limit %s, output %q)\n' "$limit" "${output:-stdout}"
    exit 0
fi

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
