# cli-mod completion/v1. Only literal simple commands at the end of the line.
# Keep Bash's word-break settings and never evaluate the input or candidates.
_cli_mod_complete_v1() {
    COMPREPLY=()
    local line=${COMP_LINE-} current=${2-} program=${1-}
    local len=${#line}
    [ "${COMP_POINT-}" = "$len" ] && [ "$len" -le 8192 ] || return 0
    [[ -n $program && -n ${COMP_WORDBREAKS+x} ]] || return 0
    local -a words=() replies=()
    local i=0 ch next word='' active=0 quote='' raw=0 retained=''
    local quote_raw=0 quote_retained=''
    while [ "$i" -lt "$len" ]; do
        ch=${line:i:1}
        i=$((i+1))
        if [[ $ch == [[:cntrl:]] && $ch != $'\t' ]]; then return 0; fi
        if [ "$quote" = "'" ]; then
            if [ "$ch" = "'" ]; then quote=''; else word+=$ch; fi
            continue
        fi
        if [ "$quote" = '"' ]; then
            case $ch in
                '"') quote='' ;;
                '$'|'`'|'!') return 0 ;;
                '\')
                    [ "$i" -lt "$len" ] || return 0
                    next=${line:i:1}; i=$((i+1))
                    case $next in
                        '"'|'\'|'$'|'`') word+=$next ;;
                        '!') return 0 ;;
                        *) [[ $next != [[:cntrl:]] ]] || return 0; word+='\'; word+=$next ;;
                    esac ;;
                *) word+=$ch ;;
            esac
            continue
        fi
        case $ch in
            ' '|$'\t')
                if [ "$active" -eq 1 ]; then
                    words+=("$word")
                    [ "${#words[@]}" -le 256 ] || return 0
                fi
                word=''; active=0; raw=$i; retained=''
                ;;
            "'"|'"')
                active=1; quote=$ch; quote_raw=$i; quote_retained=$word
                ;;
            '\')
                [ "$i" -lt "$len" ] || return 0
                next=${line:i:1}; i=$((i+1))
                [[ $next != [[:cntrl:]] ]] || return 0
                word+=$next; active=1
                ;;
            '$'|'`'|'!'|'*'|'?'|'['|']'|'{'|'}'|'~'|'#'|';'|'|'|'&'|'<'|'>'|'('|')') return 0 ;;
            *)
                word+=$ch; active=1
                if [[ $COMP_WORDBREAKS == *"$ch"* ]]; then
                    case $ch in
                        '='|':') raw=$i; retained=$word ;;
                        *) return 0 ;;
                    esac
                fi
                ;;
        esac
    done
    [ "${#words[@]}" -gt 0 ] && [ "${words[0]}" = "$program" ] || return 0
    if [ -n "$quote" ]; then raw=$quote_raw; retained=$quote_retained; fi
    # Refuse a replacement if Readline disagrees about the fragment it owns.
    [ "${line:raw}" = "$current" ] || return 0

    local response row value description suffix encoded j count=0
    # Read at most one byte beyond the wire limit. NUL and overrun both
    # make read succeed, which is a refusal; EOF is the expected outcome.
    # Pipefail also rejects a provider that writes partial records then fails.
    response=$(
        set -o pipefail
        command -- "$program" __cli_complete_v1 "${words[@]:1}" "$word" 2>/dev/null |
            {
                local LC_ALL=C bounded=''
                if IFS= read -r -d '' -n 65537 bounded; then exit 1; fi
                printf '%s\001' "$bounded"
            }
    ) || return 0
    [ "${response: -1}" = $'\001' ] || return 0
    response=${response%$'\001'}
    [ -n "$response" ] && [ "${#response}" -le 65536 ] && [ "${response: -1}" = $'\n' ] || return 0
    response=${response%$'\n'}
    while IFS= read -r row; do
        [[ $row == *$'\t'* ]] || return 0
        value=${row%%$'\t'*}; description=${row#*$'\t'}
        [[ -n $value && $value != *[[:cntrl:]]* && $description != *[[:cntrl:]]* ]] || return 0
        count=$((count+1))
        [ "$count" -le 256 ] || return 0
        # Readline may retain a prefix before '=' or ':' or an open quote.
        [ "${value:0:${#retained}}" = "$retained" ] || continue
        suffix=${value:${#retained}}
        if [ -z "$quote" ]; then
            printf -v encoded '%q' "$suffix"
        else
            encoded=''
            for ((j=0; j<${#suffix}; j++)); do
                ch=${suffix:j:1}
                if [ "$quote" = "'" ]; then
                    if [ "$ch" = "'" ]; then encoded+="'\\''"; else encoded+=$ch; fi
                else
                    case $ch in
                        '"'|'\'|'$'|'`') encoded+='\'; encoded+=$ch ;;
                        '!') encoded+="\"'!'\"" ;;
                        *) encoded+=$ch ;;
                    esac
                fi
            done
            # Do not rely on Readline to close an escaped final quote.
            encoded+=$quote
        fi
        replies+=("$encoded")
    done <<< "$response"
    COMPREPLY=("${replies[@]}")
    return 0
}
