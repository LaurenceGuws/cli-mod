# cli-mod completion/v1. Fish owns tokenization, display and literal insertion.
function _cli_mod_fish_complete_v1
    set -l program $argv[1]
    set -l line (commandline -b | string collect -a)
    test (string length -- "$line") -le 8192; or return 0
    # During completion Fish exposes a synthetic prefix through the current
    # token; later tokens and actual insertion remain under Fish ownership.
    test (commandline -C) -eq (string length -- "$line"); or return 0
    test "$line" = (commandline -p | string collect -a); or return 0

    # Admit literal shell atoms only, including one unfinished final quote.
    # Possessive repetitions avoid backtracking through long quoted input.
    # Do not expand variables, globs, substitutions, tilde or process tokens.
    set -l literal '(?x)\A(?:
        [ \t]++
        | [^\x00-\x20\x7f-\x9f\x27\x22\x5c$*?{}\[\]()<>|&;~#%^]++
        | \x5c[^A-Za-z0-9\x00-\x1f\x7f-\x9f]
        | \x27(?:[^\x27\x5c\x00-\x1f\x7f-\x9f]++|\x5c[^\x00-\x1f\x7f-\x9f])*+\x27
        | \x22(?:[^\x22\x5c$\x00-\x1f\x7f-\x9f]++|\x5c[^\x00-\x1f\x7f-\x9f])*+\x22
    )*+(?:
        \x27(?:[^\x27\x5c\x00-\x1f\x7f-\x9f]++|\x5c[^\x00-\x1f\x7f-\x9f])*+
        | \x22(?:[^\x22\x5c$\x00-\x1f\x7f-\x9f]++|\x5c[^\x00-\x1f\x7f-\x9f])*+
    )?\z'
    string match -rq -- "$literal" "$line"; or return 0

    # Fish expands only the admitted literal tokens. The current token is
    # decoded separately by its tokenizer, without any argument expansion.
    set -l words (commandline -xpc)
    test (count $words) -ge 1; and test (count $words) -le 256; or return 0
    test "$words[1]" = "$program"; or return 0
    set -l raw "$(commandline -ct)"
    set -l prefix ''
    if test -n "$raw"
        set -l decoded
        printf '%s\n' "$raw" | read -ta decoded
        test (count $decoded) -eq 1; or return 0
        set prefix "$decoded[1]"
    end
    for word in $words "$prefix"
        string match -rq -- '[\x00-\x1f\x7f-\x9f\x{2028}\x{2029}]' "$word"; and return 0
    end

    # Add a NUL fence only after provider success. Read no more than the
    # wire budget plus that fence, and require EOF on the second read.
    set -l response ''
    set -l extra ''
    set -l first 99
    set -l second 99
    begin
        command "$program" __cli_complete_v1 $words[2..-1] "$prefix" 2>/dev/null
        and printf '\0'
    end | begin
        set -l fish_read_limit 65537
        read -z response
        set first $status
        if test "$first" -eq 0
            read -z extra
            set second $status
        end
        true
    end
    set -l statuses $pipestatus
    test "$statuses[1]" -eq 0; and test "$statuses[2]" -eq 0; or return 0
    test "$first" -eq 0; and test "$second" -eq 1; and test -z "$extra"; or return 0
    test -n "$response"; or return 0
    string match -rq -- '\n\z' "$response"; or return 0

    # Validate every record before publishing any candidate. Fish consumes
    # value<TAB>description<LF> directly, escaping insertion itself.
    set -l rows (string split \n -- "$response")
    test "$rows[-1]" = ''; or return 0
    set -e rows[-1]
    test (count $rows) -le 256; or return 0
    for row in $rows
        string match -rq -- '\A[^\x00-\x1f\x7f-\x9f\x{2028}\x{2029}]+\t[^\x00-\x1f\x7f-\x9f\x{2028}\x{2029}]*\z' "$row"; or return 0
    end
    printf '%s\n' $rows
end
