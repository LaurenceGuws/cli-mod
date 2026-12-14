# cli-mod completion/v1, Nushell 0.117.
# Source declares functions only. The user composes the external completer.

# Decode only literal external argument syntax. Never evaluate an expression.
def _cli_mod_nu_word_v1 [raw: string, partial: bool] {
    if $raw == "" { return "" }
    if ($raw =~ r#'\A[^\s\x00-\x1f\x7f-\x9f$*?{}\[\]()<>\x22\x27\x60\\|;~#&]+\z'#) {
        return $raw
    }
    # Nushell external flags allow a quoted value after an equals sign.
    let attached = ($raw | parse --regex r#'\A(?<head>--?[A-Za-z][A-Za-z0-9_-]*=)(?<tail>.+)\z'#)
    let head = if ($attached | is-empty) { "" } else { $attached.0.head }
    let body = if ($attached | is-empty) { $raw } else { $attached.0.tail }
    let literal = if ($body =~ r#'\A"(?:[^"\\]|\\.)*"\z'#) or ($body =~ "\\A'[^']*'\\z") {
        $body
    } else if $partial and ($body =~ r#'\A"(?:[^"\\]|\\.)*\z'#) {
        $body + '"'
    } else if $partial and ($body =~ "\\A'[^']*\\z") {
        $body + "'"
    } else {
        # Raw strings have a matching number of # delimiters.
        let raw_parts = ($body | parse --regex "\\Ar(?<hashes>#+)'(?<content>.*)\\z")
        if ($raw_parts | is-empty) { return null }
        let ending = "'" + $raw_parts.0.hashes
        let content = $raw_parts.0.content
        if ($content | str ends-with $ending) {
            $body
        } else if $partial {
            $body + $ending
        } else {
            return null
        }
    }
    let value = (try { $literal | from nuon } catch { null })
    if ($value | describe) != "string" { return null }
    $head + $value
}

# Convert an already validated value to safe Nushell insertion syntax.
def _cli_mod_nu_insert_v1 [value: string] {
    if ($value =~ '\A[A-Za-z0-9_-]+\z') {
        $value
    } else {
        # JSON string syntax is a noninterpolated Nushell double-quoted literal.
        $value | to json -r
    }
}

def _cli_mod_nu_complete_v1 [program: string, place: record] {
    let words = ($place.command? | default [])
    if ($place.kind? != "external-arg") or (($words | length) < 2) or (($words | length) > 257) {
        return []
    }
    if $words.0 != $program { return null }
    if (($words | str join | str length -b) > 8192) { return [] }
    # Only the exposed prefix is available. In Nu 0.117 a hidden suffix
    # inside the edited token cannot be detected; complete at token end.
    if ($place.target.end? != $place.cursor?) { return [] }

    let last = (($words | length) - 1)
    mut args = []
    for i in 1..$last {
        let value = (_cli_mod_nu_word_v1 ($words | get $i) ($i == $last))
        if $value == null { return [] }
        if ($value =~ '[\x00-\x1f\x7f-\x9f\u2028\u2029]') { return [] }
        $args = ($args | append $value)
    }

    # Nushell's complete collects the child stream; take/bytes at loses its
    # exit status. A literal Bash invocation bounds stdout before complete.
    # No user input is inserted into the script. No startup files are loaded.
    let reader = r#'
set -o pipefail
command -- "$@" 2>/dev/null | {
    LC_ALL=C
    if IFS= read -r -d "" -n 65537 response; then exit 1; fi
    printf "%s" "$response"
}
'#
    let arguments = $args
    let result = (try {
        do { ^bash --noprofile --norc -p -c $reader -- $program __cli_complete_v1 ...$arguments } | complete
    } catch { null })
    if $result == null or $result.exit_code != 0 { return [] }
    let bytes = ($result.stdout | into binary)
    if ($bytes | bytes length) > 65536 { return [] }
    if ($bytes | bytes length) == 0 { return [] }
    let response = (try { $bytes | decode utf-8 } catch { null })
    if $response == null { return [] }
    if ($response | into binary) != $bytes { return [] }
    if not ($response | str ends-with (char nl)) { return [] }
    let rows = ($response | split row (char nl) | drop 1)
    if ($rows | length) > 256 { return [] }
    mut suggestions = []
    for row in $rows {
        let fields = ($row | split row (char tab))
        if ($fields | length) != 2 or $fields.0 == "" { return [] }
        if ($fields.0 =~ '[\x00-\x1f\x7f-\x9f\u2028\u2029]') or ($fields.1 =~ '[\x00-\x1f\x7f-\x9f\u2028\u2029]') {
            return []
        }
        $suggestions = ($suggestions | append {value: (_cli_mod_nu_insert_v1 $fields.0), description: $fields.1})
    }
    $suggestions
}
