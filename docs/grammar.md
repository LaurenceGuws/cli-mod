# Grammar contract

## Ownership and admission

A grammar is an immutable compile-time tree of command declarations parameterized
by the application's action enum. Nodes have canonical names, descriptions,
optional aliases, children, options, positional slots and an optional action.
The parser returns a typed action and its syntax values, not a handler or
execution plan. Semantic constraints such as positive identifiers or a required
existing file belong to the application.

The root is included in the canonical scope but not in input argv. The root
can be a group, an executable command or both. A group without an action
selects help when no child is given. An executable group selects its default
action if no child matches. An exact child name or alias takes precedence
before the first positional argument; after that, routing is fixed. The
literal delimiter can explicitly bypass child selection.

All options on nodes with children must be inherited. Inherited options can
appear before, between or after command components and remain valid in the
selected descendant. Options on leaves are local to that leaf unless marked
inherited. A canonical option name or short spelling cannot collide with
another option visible in that scope. Options cannot be repeated.

## Token syntax

- Names and aliases are nonempty ASCII alphanumeric tokens, with hyphens and
  underscores allowed after the first character. The names help and version
  are reserved. Short options are ASCII letters; h and V are reserved.
- Long options use two hyphens and short options one. A valued option accepts
  a separate token or an equals-attached value (long or short).
  Bundled short flags and concatenated short values are not supported.
- Flags have no attached value. Text values preserve exact bytes, including
  empty strings. A dash-prefixed text value longer than one byte must be
  attached with equals. A single hyphen is a normal value.
- Signed and unsigned integers use exact base-ten ASCII digits, with an
  optional leading minus for signed values. No plus sign, separators or
  implicit bases. Conversion rejects overflow. Negative decimal tokens are
  recognized as values when the declared syntax is signed.
- Positionals are consumed in order. Every slot before the final slot must
  have min=max=1. The final slot may be optional or bounded-repeatable.
  Too few or too many values is a syntax failure.
- A delimiter on an executable node switches to literal positional admission.
  A second delimiter is then an ordinary argument. On a node with forward=true,
  the first delimiter instead returns the remaining argv slice exactly,
  including empty tokens and further delimiters. The application decides
  whether a forwarded tail is required and what it means.
- A delimiter on a non-executable group is an error.

## Offline requests

The parser recognizes exact standalone root --version or -V. Root help is
available as --help, -h or help. The prefix form help followed by a canonical
or alias command path resolves scoped help without admitting arguments.
A final --help or -h in the normal parse selects the current scope without
requiring missing positionals or options. Earlier invalid syntax is still an
error. A literal or forwarded help token is data, not a help request.

Parsing a group with no action and no child also selects scoped help.
A help/version result does not execute a command. Help rendering consumes the
resolved scope; the caller supplies version text.

## Lifetime, bounds and failures

The parser allocates nothing and does no I/O. The caller supplies writable
binding storage. An invocation borrows the original argv, immutable grammar
and the used prefix of that storage. Reusing scratch invalidates earlier
invocations. Partial scratch writes on failure are permitted, but no failed
result publishes an invocation. Text and forwarded argv are not copied.

The default limits admit at most 256 tokens and 1 MiB of token payload
bytes (not counting terminators); callers can supply tighter or wider budgets.
Forwarded tokens also count toward both limits. The caller controls binding
capacity independently. Command depth, including the root, is at most eight.
The compile-time declaration validation has a finite evaluation budget.

A failure contains a syntax code, the canonical resolved scope, an optional
zero-based input-token index and an optional declaration name. Missing
arguments/options and the total-token limit need not have an index.
The parser does not copy arbitrary offending argument contents into failures.
The caller may inspect the original argv and decide what can safely be shown.

## Help and diagnostics

The command descriptions, option descriptions and optional command examples
are nonempty single-line UTF-8 without ASCII control bytes or DEL. Positional
labels and optional valued-option value_name labels are nonempty graphic
ASCII without brackets, angle brackets or vertical bars. A flag cannot
declare a value label. These restrictions make grammar labels suitable for
plain or ANSI rendering and are checked at compile time.

Help is generated from a parser-resolved scope. It uses canonical names,
lists aliases and visible inherited options, includes required options in
usage and distinguishes direct executable groups from subcommand selection.
Positionals show their declared type and cardinality; an optional forwarding
tail and literal delimiter behavior are described where applicable. A valued
option's display label defaults to TEXT, INT or UINT; changing that label
does not change its accepted syntax. Examples are consumer-authored text,
not independently parsed or executed.

Both help and diagnostics borrow a std.Io.Writer and allocate nothing.
The writer is not flushed, closed or retried by the library. Write failure
may leave a partial document. Styling is explicit. The automatic style
helper takes terminal facts; the file helper examines only the supplied
file and environment map. Neither changes terminal modes. Nonterminal
streams, unsupported ANSI, nonempty NO_COLOR and missing/empty/dumb TERM
produce plain style. Applications may request explicit ANSI independently.

Help aligns graphic-ASCII labels in a fixed description column, moving
overlong labels to a separate line. UTF-8 descriptions remain intact.
Terminal-width-dependent paragraph wrapping and Unicode display-column
measurement are not implemented.

Diagnostics use the structured parse code, known declaration label, canonical
scope and zero-based input index (argv without its executable). They never
read or echo arbitrary argument values. Syntax failures receive a scoped
help hint; capacity failures do not suggest help as a remedy. Products choose
the stream, status and whether to use these human diagnostics at all. Machine
output and error schemas remain product-owned.

## Partial parsing and completion

Completion consumes the already-completed argv tokens and a separate unfinished
token, which may be empty. Both count toward the same limits as ordinary
parsing. The command scope, consumed option identities and positional values
come from the very same scanner used by full parsing. Only the final pending
option value and missing final required inputs are treated as incomplete rather
than errors. Other invalid completed tokens retain the original syntax failure.

Static candidates are ordered by declaration: child names and aliases, visible
unconsumed options, then applicable help/version and literal-delimiter tokens.
They match the unfinished token by exact, case-sensitive prefix and fit within
the remaining byte budget. The caller supplies a candidate slice; insufficient
capacity returns candidate_storage_exhausted, with no published partial result.
A completed help or version request has no more suggestions. The help prefix
form offers only child names and aliases. After a forwarding delimiter, the
result exposes the exact completed forwarded tail instead of interpreting it.

A value request identifies its original immutable option or argument
declaration, prefix, optional equals attachment, literal status and remaining
value byte budget. The application decides where to obtain values and how to
rank or filter them, including fuzzy matches. The accepts method validates
the replacement's syntax, byte budget and absence of NUL; it rejects values
that would be consumed as a different option, child, or root help request.
writeReplacement validates before writing the attachment and value, propagates
writer errors, and never flushes. This is syntax validation, not semantic
approval or shell escaping. A raw completion token is data, not shell code.

Both completion output slices borrow caller storage and immutable declarations;
value prefixes and the forwarded tail borrow original input. Reusing scratch
invalidates previous results. No product action, callback, filesystem or shell
operation occurs in the library. The caller owns any dynamic completion I/O and
its bounds, as well as shell-specific transport and safe insertion.

## Shell completion transport

The optional shell API defines v1 as a consumer-owned offline endpoint named
`__cli_complete_v1`. The remaining argv consists of completed tokens followed
by exactly one unfinished token (possibly empty). Intercept the endpoint
before normal command admission and do not execute product operations.
The consumer controls discovery, deadlines, exit status and flushing.

A successful response contains zero or more UTF-8 records, each comprising a
nonempty full replacement token, TAB, a possibly empty description, and LF.
Fields prohibit C0 controls, DEL, C1 controls and Unicode line separators.
The limit is 256 records and 65,536 encoded bytes including framing.
`shell.Records` borrows its writer; invalid fields and exceeded limits are
rejected before writing another record. Writer errors may leave partial output;
a failed endpoint must not publish partial suggestions. Static and dynamic
tokens use the same framing. The values are raw data, not shell-escaped text.
The earlier synthetic six-shell invocation test still uses its own JSON fixture.

`shell.writeBash` generates an explicitly sourced registration for one literal
executable name: ASCII alphanumeric initial character, then alphanumeric,
hyphen, underscore or dot. The product must select an executable name rather
than a shell builtin. No installation or profile editing occurs.

The Bash adapter uses one shared versioned registration function. It reads
Readline's command line and replacement fragment without evaluating either,
leaves COMP_WORDBREAKS unchanged, and uses the shared endpoint rather than
duplicating product grammar. Its lexer supports literal simple commands,
single and double quotes, escaped characters and the equals/colon word breaks
when the replacement boundary can be proven. Input is bounded to 8,192
characters and 256 completed words including the executable. Only an
end-of-line cursor is admitted. Unquoted expansions, globs, compound
commands, redirections, incomplete escapes and ambiguous replacement fragments
produce no candidates. No fallback completion is registered.

The adapter reads at most one byte beyond the response budget and discards
failed, oversized, NUL-containing or malformed framing responses rather than
publishing a prefix. Record count is checked before COMPREPLY is assigned.
The writer enforces UTF-8 and field restrictions at the provider. Bash applies
contextual literal insertion escaping itself with Readline's noquote mode;
the already-retained token prefix is not duplicated. This is not a general
Bash parser or evaluator. Native insertion is qualified in a private PTY
with history expansion enabled and a synthetic executable observing argv.
The Fish adapter is generated by `shell.writeFish` with the same literal
executable-name validation. It uses native Fish command-line tokenization
after guarding the exposed command line against nonliteral syntax. The
guard admits literal atoms, escaped punctuation, single and double quotes,
and an unfinished final quote; it rejects expansion-dependent or compound
prefixes, unquoted glob syntax, and unsupported escapes. It does not
evaluate or dispatch the command line. Input is bounded to 8,192 characters
and 256 completed words including the executable. Decoded values may not
contain control characters or Unicode line separators.

Fish's completion context can be a synthetic prefix ending at the current
token, even with the actual cursor inside that token or earlier in the
full buffer. Only this exposed context is admitted; trailing arguments and
their preservation belong to Fish's native insertion behavior. The adapter
does not assert a physical end-of-line cursor or inspect unseen suffixes.

Fish accepts the same raw value/description records, preserving descriptions
and performing native literal insertion. The adapter bounds its read at
65,536 response bytes plus one NUL fence added only after provider success.
It checks pipeline status, requires EOF after the fence, validates complete
record framing and count before publishing any result, and refuses malformed
or oversized responses. The producer remains responsible for UTF-8 and
semantic validation. No file fallback is registered by the adapter; Fish's
independent variable and other built-in completion behavior is not disabled.

Fish 4.9.3 is qualified using native completion queries and a private PTY,
including exact response limits, candidate descriptions, quoted and escaped
arguments, literal substitution syntax and preservation of later arguments.
The Zsh adapter is generated by `shell.writeZsh` with the same literal
executable-name validation. Source the registration after the caller has
initialized compinit. It registers a fixed function invocation with the
validated executable name, and checks that name against the native words
array before invoking the endpoint. Zsh's bundled PCRE and system modules
must be available; otherwise the adapter refuses completion.

The adapter admits Zsh's native command context, not a general shell
program. It validates raw words through the current word against a literal
token guard before native quote removal. Quoted and escaped values,
including an unfinished final single or double quote, are admitted.
Expansion-dependent words, leading unquoted equals, glob syntax,
unsupported quoting and redirection contexts are refused. The adapter
does not evaluate shell words. The exposed buffer is limited to 8,192
characters, and at most 256 argument words through the current word
are admitted. It does not inspect later arguments or other command
segments. Native completion of a literal command in a pipeline is
supported. ZLE owns later arguments and native replacement. Nonempty
SUFFIX, IPREFIX or ISUFFIX and nested quote fragments are refused.
With native whole-word completion, mid-token and earlier-token edits
preserve the subsequent argv. With COMPLETE_IN_WORD enabled a nonempty
native suffix is refused.

Zsh sysread counts response bytes and preserves NUL. The adapter reads
at most 65,537 bytes, checks provider status and requires EOF within the
64 KiB wire limit. It refuses NUL, malformed or incomplete records, and
excess records before calling compadd. Native compadd receives literal
values and display descriptions, retains provider matching and order,
and owns safe quoting. The adapter does not use compadd's no-quote mode.
The producer remains responsible for UTF-8 and semantic validation.
Zsh's independent expansion widgets and completion configuration remain
outside this adapter's boundary.

Zsh 5.9.2 is qualified using private native compinit/ZLE and the actual
compadd match list, including exact byte and record capacities, native
pager descriptions, literal command substitution and history metacharacters,
and preservation of subsequent arguments.
The Nushell adapter is generated by `shell.writeNu` with the same
literal executable-name validation. Sourcing only declares functions;
the caller explicitly composes the generated command-specific function
with its external-completion closure using Nushell 0.117's place record.
It does not install an extern signature, which was observed to alter
ordinary external argv for attached quoted values, or replace existing
global completion configuration.

The adapter admits the exposed external argument words through the
edited token, bounded to 256 argument words and 8,192 UTF-8 token payload
bytes. It decodes literal bare, single-quoted, double-quoted and raw
string tokens, including a final unfinished quote and supported attached
flag values. Quoted literals are parsed as data with from nuon, not
evaluated as shell code. Unsupported expansions, expression syntax,
unquoted wildcard patterns and malformed literals are refused. The
generated function binds the exact selected executable. Structured
suggestions contain insertion-safe literal token syntax and the provider
description; native Reedline owns replacement and display.

The optional Unix Nushell adapter explicitly requires Bash on PATH.
Nushell complete otherwise collects an unbounded child stream, while
native bounded slicing was observed to lose the provider exit status.
A fixed Bash script, with startup files disabled and inputs passed only
as literal argv, reads at most 65,537 bytes using the C locale and rejects
NUL or a response beyond the wire limit. Pipeline status fences failed
providers before Nushell's complete collects the bounded result.
The script does not evaluate command text or completion values. Nushell
validates the exit status, UTF-8 round trip, final LF, field boundaries,
control characters and count before publishing any suggestions. The
Bash subprocess dependency belongs only to the optional Nushell adapter;
the library and existing completion wire do not gain package dependencies.

Nushell 0.117.0 is qualified at token boundaries, including completion
of an earlier token with later arguments intact. It exposes only the
buffer prefix through the cursor, and commandline did not reveal the
hidden suffix even with an inline completer. Consequently mid-token
replacement is not qualified: the native editor can append the unseen
part of the old token to the new value. The adapter cannot reliably
detect or reject that context. Complete at token end; the limitation
is separately observed in the private PTY fixture rather than counted
as a passing insertion case.

The PowerShell adapter is generated by `shell.writePwsh` with the same
literal executable-name validation. Dot-sourcing registers a native argument
completer bound to that executable. The adapter requires Standard native
argument passing and resolves the selected command to an Application before
launching its offline completion endpoint. It does not execute a function,
alias or script as the provider.

The native command AST supplies the argument extents and decoded literal
values. The adapter admits string constants (bare, single-quoted and
double-quoted), ordinary dash-prefixed parameter names, and bare decimal
constants with their original spelling. It supports incomplete final quotes
when the native AST supplies a string constant. It refuses expressions,
expandable strings, array expressions, unquoted wildcard syntax, unsupported
parameter shapes, expansion-dependent paths, redirections and the special
--% stop-parsing marker. Input is bounded to 8,192 UTF-16 code units of command
extent and at most 256 argument words. It does not evaluate the AST or inspect
arguments following the current token. If the AST exposes a suffix inside
that token, the adapter refuses rather than replacing it. Native earlier-token
completion and commands in a pipeline are qualified.

The provider is launched with .NET ProcessStartInfo.ArgumentList and no shell
execution, with the current PowerShell FileSystem location as its working
directory. Stdin is closed. Stdout is read into a fixed 65,537-byte buffer
and stderr drained without retaining it. A three-second cancellation deadline
bounds asynchronous reads, stderr draining and exit waiting. A still-running
provider is terminated on failure or timeout where supported; a bounded wait
follows the kill attempt. Only successful exit, EOF within the byte limit,
strict UTF-8 and complete record validation permit publication. No candidate
is returned before the entire response is validated. This is not a general
process-tree containment guarantee.

Native CompletionResult values carry insertion syntax, literal display text
and description tooltips. Insertion uses ordinary safe bare words or runtime
single-quoted string escaping. The --% candidate is omitted even if present
in a valid response, because quoting it does not preserve its native argv
meaning. Empty descriptions use the literal value as the required tooltip.
Independent PowerShell fallback completion behavior is outside this adapter.

PowerShell 7.7.1 and PSReadLine 2.4.5 on Linux, with Standard native argument
passing, are qualified. Windows and Legacy modes are not qualified; non-Standard
modes are refused by the adapter. Tests cover actual native match lists and
PSReadLine insertion, strict response framing, exact capacity, stderr pressure,
FileSystem working-directory inheritance, a cancelled stalled provider and
preservation of later arguments.

POSIX sh has no standardized native programmable completion interface;
its external argument and result transport remains separately qualified.

## Deliberately deferred

Repeated options, general option conflicts and dependencies, default values,
enum/path-specific syntax, additional optional positional shapes, explicit
version aliases, introspection, edit-distance suggestions and general terminal presentation are future work. Do not advertise these as implemented or
introduce a parallel declaration language for them.
