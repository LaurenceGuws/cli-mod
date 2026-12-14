# cli-mod completion/v1. Requires the caller's initialized Zsh compinit.
_cli_mod_zsh_complete_v1() {
    emulate -L zsh
    zmodload zsh/pcre zsh/system 2>/dev/null || return 1
    setopt rematch_pcre
    [[ $compstate[context] == command && -z $compstate[redirect] ]] || return 1
    [[ -z $IPREFIX && -z $ISUFFIX && -z $SUFFIX ]] || return 1
    [[ -z $QIPREFIX || $QIPREFIX == "'" || $QIPREFIX == '"' ]] || return 1
    [[ -z $QISUFFIX || $QISUFFIX == "'" || $QISUFFIX == '"' ]] || return 1
    (( CURRENT >= 2 && CURRENT <= 257 && $CURRENT <= $#words && $#BUFFER <= 8192 )) || return 1
    local program=$1
    local MATCH MBEGIN MEND
    local -a match mbegin mend
    [[ $words[1] == "$program" ]] || return 1
    # The registration binds a literal executable; do not use a substituted
    # command name or allow the current token to change the endpoint.
    [[ $program =~ '\A[A-Za-z0-9][A-Za-z0-9_.-]*\z' ]] || return 1

    # Validate native raw words before quote removal. This is a literal
    # admission guard, not a second command grammar or shell evaluator.
    local atom='(?:[^\x00-\x20\x7f-\x9f\x27\x22\x5c$!%^*?{}\[\]()<>|&;~#\x60]++|\x5c[^\x00-\x1f\x7f-\x9f]|\x27[^\x27\x00-\x1f\x7f-\x9f]*+\x27|\x22(?:[^\x22\x5c$!\x60\x00-\x1f\x7f-\x9f]++|\x5c[^\x00-\x1f\x7f-\x9f])*+\x22)'
    local closed="\A${atom}*+\z"
    local open_single="\A${atom}*+\x27[^\x27\x00-\x1f\x7f-\x9f]*+\z"
    local open_double="\A${atom}*+\x22(?:[^\x22\x5c\$!\x60\x00-\x1f\x7f-\x9f]++|\x5c[^\x00-\x1f\x7f-\x9f])*+\z"
    local field='[^\x00-\x1f\x7f-\x9f\x{2028}\x{2029}]*'
    local -a args
    local raw decoded prefix
    local -i i
    for (( i=2; i<=CURRENT; i++ )); do
        raw=$words[i]
        # A leading unquoted equals may expand an executable path.
        [[ $raw != [=]* ]] || return 1
        if [[ $raw =~ $closed ]]; then
            :
        elif (( i == CURRENT )) && [[ $raw =~ $open_single ]]; then
            raw+="'"
        elif (( i == CURRENT )) && [[ $raw =~ $open_double ]]; then
            raw+='"'
        else
            return 1
        fi
        decoded=${(Q)raw}
        [[ $decoded =~ "\A${field}\z" ]] || return 1
        if (( i == CURRENT )); then
            prefix=$decoded
        else
            args+=("$decoded")
        fi
    done

    # sysread counts bytes, not characters, and preserves NUL. Read at most
    # the wire limit plus one byte. Check provider status before publication.
    local response='' chunk
    local -i bytes=0 n=0 rc=0
    command "$program" __cli_complete_v1 "$args[@]" "$prefix" 2>/dev/null |
        {
            while (( bytes <= 65536 )); do
                if sysread -i 0 -s $((65537 - bytes)) -c n chunk; then
                    response+=$chunk
                    (( bytes += n ))
                else
                    rc=$?
                    break
                fi
            done
            true
        }
    local -a statuses=("$pipestatus[@]")
    (( statuses[1] == 0 && statuses[2] == 0 && rc == 5 && bytes <= 65536 )) || return 1
    [[ -n $response && $response != *$'\0'* && $response == *$'\n' ]] || return 1

    # Validate all rows before passing any candidate to compadd.
    local -a rows values descriptions
    local row value description
    response=${response%$'\n'}
    rows=("${(@f)response}")
    (( $#rows <= 256 )) || return 1
    for row in "$rows[@]"; do
        [[ $row =~ "\A${field}\t${field}\z" && $row != $'\t'* ]] || return 1
        value=${row%%$'\t'*}
        description=${row#*$'\t'}
        values+=("$value")
        if [[ -n $description ]]; then
            descriptions+=("$value -- $description")
        else
            descriptions+=("$value")
        fi
    done
    (( $#values )) || return 1
    # The provider owns matching; Zsh owns literal insertion and the pager.
    compadd -U -V cli-mod-v1 -d descriptions -- "$values[@]"
}
