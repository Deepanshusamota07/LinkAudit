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
