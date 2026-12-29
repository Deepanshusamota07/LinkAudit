#!/usr/bin/env bash
set -euo pipefail
cli=$PWD/bin/linkaudit
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export XDG_CONFIG_HOME=$tmp/cfg
checks=0
expect() {
    local expected=$1 rc=0
    shift
    "$cli" "$@" >out 2>err || rc=$?
    if [[ $rc != "$expected" ]]; then
        echo "FAIL $* expected $expected got $rc"
        cat err
        exit 1
    fi
    ((++checks))
}
mkdir data
touch data/target
ln -s target data/good
ln -s missing data/$'bad\nname'
ln -s cycle data/cycle
ln -s . data/self
sample=(list data)
expect 0 list data
grep -q 'links=4 missing=1 loop_or_depth=1' out
grep -Fq 'bad\x0aname' out
expect 0 broken data
! grep -q good out
expect 0 --limit 2 check data
expect 3 --limit 1 --output alert check data
grep -q 'links=4' alert
expect 1 list absent

expect 0 --help
expect 2 nonsense x
expect 2 --limit -1 "${sample[@]}"
echo 'limit=$(touch unsafe)' >config
expect 2 --config config "${sample[@]}"
[[ ! -e unsafe ]]
echo 'color=always' >config
expect 0 --config config "${sample[@]}"
[[ $(<out) == *$'\033'* ]]
expect 0 --config config --plain "${sample[@]}"
[[ $(<out) != *$'\033'* ]]
expect 0 --quiet "${sample[@]}"
[[ ! -s out ]]
expect 0 --dry-run --output report "${sample[@]}"
[[ ! -e report ]]
exec 8<.
flock -n 8
expect 75 --output report "${sample[@]}"
exec 8<&-
expect 0 --output report "${sample[@]}"
[[ -s report ]]
cp report original
expect 1 --output report "${sample[@]}"
cmp original report
mkdir stub
printf '%s\n' '#!/bin/bash' 'printf "data/gone\\0"' 'exit 1' >stub/find
chmod +x stub/find
PATH="$PWD/stub:$PATH" expect 1 --output incomplete check data
[[ ! -e incomplete ]]
echo "PASS $checks exit checks plus content assertions"
