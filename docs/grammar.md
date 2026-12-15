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

All options on non-executable nodes with children must be inherited. An
executable node with children may also declare non-inherited options for its
direct action. Once such an option is explicitly admitted, an exact child
name or alias before the first positional is rejected as unexpected_argument
at that child token; it is not reinterpreted as positional data or silently
passed to another action. Use the literal delimiter to bypass child matching.
Local option spellings, defaults, required presence and relations involving
local operands do not enter child scopes. A child can independently declare
the same name or short spelling as a non-inherited ancestor option.

Inherited options normally can appear before, between or after command
components and remain valid in the selected descendant. A non-executable group may opt an inherited option into
`prefix_only`: its spelling is admitted in the declaring group before selecting
a child, never in descendants. Its explicit binding, default, required presence
and relations retain ordinary inherited semantics. The declaring group's name
anchors its generated usage. Partial parsing uses the same spelling restriction.
Prefix-only ancestor bindings do not count as local options in positional-first
leaves and may coexist with literal positional leaves. Options on leaves are local to that leaf unless marked
inherited. A canonical option name or short spelling cannot collide with
another option visible in that scope. Options are single-occurrence by
default; `max_occurrences` explicitly admits bounded repetitions.

A child can set `exclude_inherited` to canonical names (without hyphens)
of inherited options visible in its immediate parent scope. Unknown, local,
already-excluded or repeated names are compile errors. The exclusion removes
the original declaration for the entire subtree, including its alternate
spelling, default, required presence and relations involving that declaration.
An explicit binding of an excluded option prevents selecting that child (by
name or alias): the scanner returns unexpected_argument at the child token
in the parent scope. No binding is silently discarded. Completion does not
offer such a child. A newly declared option can reuse the excluded spelling;
it is a separate declaration and cannot acquire bindings or relations of the
excluded ancestor. Prefix-only spelling admission still applies independently.

## Token syntax

- Names and aliases are nonempty ASCII alphanumeric tokens, with hyphens and
  underscores allowed after the first character. The name help is reserved; version is reserved for option names but may name
  an explicit version command. Short options are ASCII letters; h and V
  are reserved.
- Long options use two hyphens and short options one. A valued option accepts
  a separate token or an equals-attached value (long or short).
  Bundled short flags and concatenated short values are not supported.
  A valued option may select value_syntax=next_literal: only a separate
  token is admitted, and that token is consumed literally even if it starts
  with a dash or is a help/delimiter spelling. The additive
  value_syntax=literal policy has the same separate-token behavior and
  also accepts an equals-attached value, which is always explicit.
  On an executable leaf only, `value_if_omitted` can additionally supply
  a typed value when the option is present and there is no next token or
  the next token begins with two hyphens. The latter token remains for
  ordinary admission, including unknown long options, help and delimiter.
  All other separate tokens (including empty text, single-hyphen and
  short-option spellings) are consumed as explicit values and validated;
  attached equals syntax remains rejected for next_literal, and is explicit
  for literal (including empty or double-hyphen text). This is deterministic even
  when the next token is not a recognized option.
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
- A delimiter on a non-executable group is an error. A command's delimiter
  policy defaults to anywhere. Leading permits it only before explicit
  inputs in the selected scope, including inherited options supplied there.
  Earlier ancestor inputs do not consume the child's leading delimiter.
  Leading requires literal mode for dash-prefixed positionals (including
  a single hyphen and negative decimals). Forbidden disallows the delimiter;
  it cannot be combined with forwarding. Leading forwarding cannot coexist
  with required positionals or required options declared on that executable
  node, because forwarding would make those inputs unreachable.

## Literal positional scopes and required children

A command with literal_arguments=true first routes an exact child name
or alias, then admits positional tokens without option, delimiter or
local help-flag interpretation. After the first positional the selected
command is fixed. Root standalone help flags and configured version
requests retain their meanings, as does the root help path. For a literal
descendant, use PROGRAM help COMMAND... for contextual help; a local
--help token is data. A literal scope must have an action and positional
declarations, with no local or non-prefix inherited options, forwarding, or
contradictory delimiter/help policy. Cardinalities, conversion, choices,
caller storage and input budgets remain enforced.

A non-executable group may set require_child=true to reject a bare
invocation with missing_argument (subject COMMAND), instead of selecting
implicit help. Explicit help requests still work. Both policies are
advertised by optional true-valued literal_arguments and require_child
fields in the v1 command record. Absent fields mean false. Completion
honors child precedence and literal admission; dynamic values must not
select a child or root offline request when inserted.

A leaf command with `positionals_first=true` requires its minimum positional
arguments before any option. Once an option is admitted, no further
positional token is accepted, including optional positionals. Completion
withholds premature option candidates and suppresses positional candidates
after an option. Help usage prints positional arguments before options;
the v1 command record includes the optional true-valued field
`positionals_first`. This policy disallows non-prefix inherited options, literal
positional scopes, and literal delimiter mode. Explicit forwarding is
still supported after required positionals. Domain-specific relationships
and forwarding requirements remain consumer-owned.

A positional-first descendant may additionally declare
`literal_required_positionals=true` and `help_standalone=true`.
It must have at least one required positional. Until the required
positionals are admitted, dash-prefixed tokens, help spellings and
the delimiter are positional data. Options resume afterward; optional
positionals retain normal admission. Local help uses the root help path.
Completion treats unfinished required positionals as literal values before
offering options, and discovery emits the optional true-valued field
`literal_required_positionals`. Root policies and existing defaults are unchanged.

## Closed choices, defaults and option relations

A text option or positional may specify a nonempty `choices` slice. Each
choice has an exact, case-sensitive value and an optional description.
An empty slice means unrestricted text. Choice values must be nonempty
control-free UTF-8; descriptions may be empty. Duplicate choice spellings,
choices on non-text declarations and malformed fields are rejected during
compile-time grammar validation. `enumChoices(E)` derives immutable choices
from the named tags of the consumer's enum. An enum with no named tags is
rejected rather than treated as unrestricted text. `Value.asEnum(E)`
returns the corresponding tag or null; the Value union still carries
borrowed text rather than introducing a second runtime value representation.
Ordinary token admission rules still apply to choices, including the
literal delimiter and option attachments.

An option's positive `max_occurrences` bounds explicit appearances under
its canonical long or short spelling, including inherited uses. Each
appearance contributes one binding in argv order. A singleton duplicate
retains the existing duplicate_option error; a repeated option exceeding
its declared maximum returns too_many_occurrences. A required repeated
option requires at least one occurrence. Invocation.option returns the
first supplied occurrence, optionAt selects a zero-based occurrence, and
optionCount counts supplied occurrences. No implicit last-wins policy is
introduced.

An optional single-occurrence valued option may declare a constant
`default_value` with the same Value tag as its Kind. Text fallbacks must
be control-free UTF-8 and obey closed choices. Flag defaults, defaults
on required or repeated options, and incompatible default types are
compile errors. Invocation.effectiveOption returns the first explicit
value or the declared fallback. The fallback is not an argv binding,
does not consume scratch or input budgets, and is not an explicit
occurrence. Applications should keep sensitive or environment-dependent
defaults outside the declaration because help displays declared defaults.

`value_if_omitted` differs from `default_value`: it records an explicit
occurrence and therefore satisfies presence requirements, counts toward
the occurrence and storage bounds, and may be used on a required or
repeated valued option. Its tag and text choices must match the
declaration. It requires a literal value policy on a leaf.
An absent option still has no binding. If both constants are declared,
the absent-option fallback and present-without-value constant are
independent.

A command may declare pairwise `relations` between two distinct canonical
option names visible in that scope. A conflict is symmetric; a requirement
is directed. Relations apply in their declaring command and descendants only
while both original operands remain visible. A relation with a local operand
never applies to a descendant, even if that descendant independently declares
an option with the same name.
Compile-time validation rejects unknown names, self-relations, duplicate
relations (including reversed conflicts and ancestor duplicates), directly
contradictory conflict/require pairs and conflicts between two explicitly
required options. Mutual requirements are permitted. This is not a
general-purpose constraint solver: transitive consistency, value-dependent
rules, cardinality groups and product semantics remain consumer-owned.

Conflicts are checked while admitting options and when selecting a child
whose relations apply to already-admitted inherited options. The failure
identifies the immutable pair of names and the argv index at which the
conflict became applicable. Requirements are evaluated at final invocation
against explicit presence, not effective defaults, and can be satisfied in
either input order. Help and partial parsing do not require missing
dependencies. Diagnostic failures carry the related canonical option
name in addition to the subject, without copying supplied values.

## Offline requests

By default the parser recognizes exact standalone root --version or -V.
The root may override version_options with a validated list of distinct
long/short option spellings, including an empty list to disable them.
These spellings may not collide with root options or help. A descendant
can use a root-only version spelling for an ordinary option (subject to
the ordinary reserved names). A canonical direct child named version
must be an executable leaf without local inputs; it is the help topic
for a version option followed by exactly one help flag. Root help is
available as --help, -h or help. The prefix form help followed by a canonical
or alias command path resolves scoped help without admitting arguments.
A final --help or -h in the normal parse selects the current scope without
requiring missing positionals or options. Earlier invalid syntax is still an
error. A command with help_standalone=true refuses a help flag after
explicit inputs have been admitted in that selected scope; options admitted
before selecting it do not prevent standalone help. The help-path form remains
available. A literal or forwarded help token is data, not a help request.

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

The command, option and positional descriptions and optional command examples
are nonempty single-line UTF-8. They reject C0/C1 controls, DEL and Unicode
line/paragraph separators, using the same field validation as completion
records. Ordinary Unicode prose remains valid. Positional
labels and optional valued-option value_name labels are nonempty graphic
ASCII without brackets, angle brackets or vertical bars. A flag cannot
declare a value label. These restrictions make grammar labels suitable for
plain or ANSI rendering and are checked at compile time.

Help is generated from a parser-resolved scope. It uses canonical names,
lists aliases and visible inherited options, includes required options in
usage and distinguishes direct executable groups from subcommand selection.
An executable group's direct-only options are labelled as such and omitted
from the subcommand usage line. Descendant help omits ancestor-local and excluded options
and their relations. Child summaries identify explicit inherited exclusions.
Positionals show their declared type and cardinality; an optional forwarding
tail and literal delimiter behavior are described where applicable. A valued
option's display label defaults to TEXT, INT or UINT; changing that label
does not change its accepted syntax. Examples are consumer-authored text,
not independently parsed or executed. Help also lists closed choices,
constant fallback values, maximum repeat counts and visible constraints.
Optional separate values show a bracketed label and the explicit omitted-value constant.
Choice and text-default spellings are quoted in the human-readable
description, without reading runtime values.

Both help and diagnostics borrow a std.Io.Writer and allocate nothing.
The writer is not flushed, closed or retried by the library. Write failure
may leave a partial document. Styling is explicit. The automatic style
helper takes terminal facts; the file helper examines only the supplied
file and environment map. Neither changes terminal modes. Nonterminal
streams, unsupported ANSI, nonempty NO_COLOR and missing/empty/dumb TERM
produce plain style. Applications may request explicit ANSI independently.

Help aligns graphic-ASCII labels in a fixed description column, moving
overlong labels to a separate line. UTF-8 descriptions remain intact.
The existing grammar help layout remains fixed. Independent human output
primitives and a scalar display-column model are available in
[terminal presentation](terminal.md); grammar help is not a reflowing
terminal layout engine.

Diagnostics use the structured parse code, known declaration label, canonical
scope and zero-based input index (argv without its executable). They never
read or echo arbitrary argument values. Syntax failures receive a scoped
help hint; capacity failures do not suggest help as a remedy. Products choose
the stream, status and whether to use these human diagnostics at all. Machine
output and error schemas remain product-owned.

## Prefix-only group options

The discovery v1 option record includes optional `"prefix_only": true` only
for declarations using this policy. Consumers construct argv by placing these
options at the declaring group, before the child name. Existing records and
default parser behavior are unchanged; descendant bindings remain inherited.

## Machine-readable discovery

The optional v1 discovery format is a compact UTF-8 JSON object followed
by LF. `G.writeSchema(&root, limits, writer)` validates the immutable
grammar at compile time and writes directly to the caller's writer.
No allocation, execution, filesystem discovery, environment lookup or
flushing occurs in the serializer. The caller controls the output
capacity; writer failure may leave a partial document. This is separate
from the completion protocol and does not use its 64 KiB response limit.

The consumer may choose to expose an exact standalone offline request
named `cli.introspection.endpoint` (`__cli_describe_v1`) before normal
argument admission. The library does not intercept that spelling, reserve
it in normal argv, or install a command. Applications may decline to
expose it. If enabled, reject extra request arguments, use actual admission
limits, and publish successful status only after writing and flushing
the complete document. Ordinary product output schemas and exit status
policy remain independent.

### Document fields

| Field | Type and meaning |
| --- | --- |
| schema | String, exactly cli-mod/grammar/v1 |
| limits | Object containing tokens and bytes, supplied by the consumer |
| syntax | Object describing the shared parser's built-in spellings |
| commands | Array of command records in declaration preorder, including root |

The limits are parser input budgets, not an output length, binding
capacity or promise of available resources. Tokens exclude argv[0];
bytes count token payloads. The syntax object contains help_command
(string), help_options and version_options (string arrays), delimiter,
long_option_prefix, short_option_prefix and attached_value_separator
(strings), and separate_values, bundled_short_options and
concatenated_short_values (booleans). version_options reflects the root override if present. The exact standalone and scoped
rules in [Offline requests](#offline-requests) and [Token syntax](#token-syntax)
still apply. A help or version spelling after a literal or forwarding
delimiter is data.

### Command records

| Field | Type and meaning |
| --- | --- |
| path | Nonempty array of canonical names, beginning with the root name |
| description | String |
| aliases | Array of declared alternate names |
| executable | Boolean, whether this node has a product action |
| forward | Boolean, whether the delimiter forwards the exact remaining argv |
| examples | Array of authored example strings |
| options | Array of option records declared at this node |
| arguments | Array of ordered positional declarations at this node |
| relations | Array of pairwise option relations declared at this node |

Optional command fields extend the default grammar: delimiter_policy
("leading" or "forbidden", absent means "anywhere") and help_standalone
(true, absent means false), and exclude_inherited (array of canonical names;
absent means empty). The version_options array carries the actual
root spellings. An explicit direct version command supplies their help
topic. These are additive v1 fields with the previous default behavior
when absent; consumers must honor them when present.

The path is the stable public command identity, not an internal action
enum tag. To construct argv, remove the first path segment and use the
remaining canonical names or the corresponding child aliases. Root
aliases are descriptive declarations only; the parser does not select
an executable or interpret argv[0]. A command with children may also
be executable. A non-executable group with no child selects help.
The executable field does not assert authorization, availability of a
resident, or success of a product operation.

Each declaration appears once at its owning path. To resolve visible
options for a selected path, walk commands from the root to the selected node.
At each child boundary remove non-inherited declarations and names in that
child’s exclude_inherited, then add its own declarations. Retain the original
owning path of each surviving declaration. Place prefix-only options at their
owning scope before the child; other surviving inherited options may appear
later. Relations at ancestors apply only if both original operands remain visible;
relations at the selected node apply. Positional arguments
belong only to the selected node. Direct children are records extending
the path by exactly one segment. Arrays preserve declaration order;
empty collections are encoded as empty arrays, not omitted fields.

### Option and argument records

An option contains name (canonical long name without the prefix),
short (one ASCII letter or null), description, kind (one of flag, text,
signed, unsigned), value_name (declared display label or null), required
and inherited (booleans), max_occurrences (positive integer), choices
(array) and default_value (scalar or null). An optional value_syntax field
("next_literal" or "literal", absent means "standard") describes the value
form. Both allow the next literal token, including dash-prefixed values;
only "literal" also admits equals-attached values.
An optional `value_if_omitted` field uses the declared kind's lossless
scalar encoding and describes a supplied option with no separate value;
absence of the field means a value is mandatory when the option occurs.
With this field, a following double-hyphen token stays in ordinary
admission. The previous `default_value` meaning is unchanged.

An argument contains name (display label), description, kind (text,
signed or unsigned), min and max (integer cardinalities) and choices.
A choice record contains value and description, both strings. An
empty description inherits the declaration description; an empty
choices array means no closed set. A relation record contains kind
(conflicts or requires), option and other (distinct canonical long
option names, without prefixes). These fields retain the admission
semantics defined earlier; an agent must not treat a default as
explicit presence or infer product semantics from a relation.

All integer-valued fields are JSON integers when their magnitude is
less than 2^53; larger magnitudes are exact decimal strings (including
negative sign where applicable). Consumers must accept both forms
for integer-valued fields and use exact integer conversion. Default
types follow the declared kind: text defaults are strings, integer
defaults use the lossless integer rule, absent defaults are null.
Flag defaults are not admitted. No runtime input, secret environment
value, internal action tag, or product execution receipt appears in
the schema. Authored descriptions, examples and constants are public
metadata, not instructions to execute or a place for secrets.

The v1 field names and meanings form a public wire contract; breaking
changes require a new schema identity. Consumers should check schema
before interpreting the document. The qualification gate checks
deterministic JSON bytes, exact numeric boundaries, escaping, traversal
and output failure propagation, plus a separate schema-driven external
consumer. Discovery describes syntax, not an execution or permission
model.

## Partial parsing and completion

An optional separate value offers valid value candidates and long option
spellings at an empty prefix or a single hyphen. A prefix beginning with
two hyphens selects normal option completion; other nonempty prefixes
select value completion. Short flags cannot bypass a pending optional
value, nor can dynamic values beginning with two hyphens occupy it.

Completion consumes the already-completed argv tokens and a separate unfinished
token, which may be empty. Both count toward the same limits as ordinary
parsing. The command scope, consumed option identities and positional values
come from the very same scanner used by full parsing. Only the final pending
option value and missing final required inputs are treated as incomplete rather
than errors. Other invalid completed tokens retain the original syntax failure.
A completed optional-valued option contributes its omitted-value binding in
partial contexts even if its unfinished value may replace that binding at
full admission. Completion never authorizes execution.

Static candidates are ordered by declaration: child names and aliases,
visible options with remaining occurrence capacity and no immediate conflict,
then applicable help/version and literal-delimiter tokens. Children whose
relations immediately conflict with admitted inherited options are omitted,
as are children that would exclude an admitted option, and all children after
an explicit local option on an executable group.
They match the unfinished token by exact, case-sensitive prefix and fit within
the remaining byte budget. The caller supplies a candidate slice; insufficient
capacity returns candidate_storage_exhausted, with no published partial result.
A completed help or version request has no more suggestions, except a root version option with an explicit version help topic may offer help flags. The help prefix
form offers only child names and aliases. After a forwarding delimiter, the
result exposes the exact completed forwarded tail instead of interpreting it.

Closed choice sets emit static candidates in declaration order, retaining
the choice description or falling back to the slot description. For
equals-attached options, a candidate borrows the original option spelling
and attachment as well as the declared value; writeValue and the wire
writer produce the exact combined replacement token. Closed sets do not
publish a dynamic ValueRequest. They obey the same prefix, literal-routing,
occurrence and replacement-byte limits as parsing. An exhausted candidate
slice returns a failure, not a truncated list. Missing dependencies are
permitted in partial contexts.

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
value prefixes, attached choice prefixes and the forwarded tail borrow
original input. Reusing scratch
invalidates previous results. No product action, callback, filesystem or shell
operation occurs in the library. The caller owns any dynamic completion I/O and
its bounds, as well as shell-specific transport and safe insertion.

## Path discovery

The optional `cli.paths.collect(io, cwd, prefix, matches, storage, options)`
provider is independent of grammar admission. The caller selects it only
for appropriate dynamic value requests and filters the returned paths
through that request's accepts method before writing completion records.

It lists one parent directory selected by the last slash in the prefix
(or the supplied current-directory handle). It preserves the typed slash
prefix, including absolute paths and repeated slashes, rather than
normalizing it or expanding home/environment syntax. It does not recurse,
read file contents, invoke a shell, load configuration or cache results.
Regular files may be filtered by an exact byte suffix or omitted entirely
with directories_only=true; directories carry
a trailing slash. Hidden entries require an explicitly dot-prefixed
basename unless include_hidden is enabled. Symlink entries are omitted
unless follow_symlinks is enabled, in which case metadata is resolved;
the explicitly named parent is opened normally. This is discovery, not
a filesystem confinement or authorization boundary. Unknown file types
are checked using metadata, and non-file/non-directory entries omitted.
Malformed UTF-8 and wire-incompatible control characters are not emitted.

The caller supplies immutable prefix bytes, mutable match slots and byte
storage, which must not alias. Results borrow that byte storage and are
sorted by exact UTF-8 bytes. At most max_entries (default 16,384) entries
are examined; exceeding entry, match or storage capacity returns an error
without publishing a result slice. Missing or non-directory parents
return an empty slice. Other I/O errors propagate. The caller chooses
response limits, cancellation and atomic output publication. No allocation
or hidden I/O is added to the parser itself.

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

Path-specific syntax and discovery, additional optional positional shapes,
edit-distance suggestions, paragraph wrapping,
full grapheme-aware terminal layout and richer constraint systems remain
future work. Do not advertise these as implemented or introduce a
parallel declaration language for them.
