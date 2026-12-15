# Decision log

## D0001 | 2026-12-14 | Independent CLI library

Accepted direction: cli-mod is an independent module-only Zig package in the
personal workspace. Products in both personal and agentic workspaces may
consume it. No executable, resident, configuration service or application
framework. Zig standard library only initially. One declaration should
eventually drive parsing, help, completion and diagnostics. Product-specific
execution and machine contracts remain product-owned. Consumer migrations
follow standalone qualification.

## D0002 | 2026-12-14 | Initial grammar candidate

Implementation choice, subject to first public API review: an immutable
compile-time tree parameterized by a product action enum. Runtime parsing is
allocation-free and borrows argv and caller-provided binding storage. Syntax
failures are data, not side effects. Typed values initially cover text, flags,
signed and unsigned decimal integers. An executable group provides a direct
default action and a forwarding node admits an exact tail after the delimiter.

The initial conservative limits and grammar restrictions are documented in
docs/grammar.md. Extend them against real consumer needs rather than claiming
unqualified generality. Help/completion/presentation are later slices of the
same declarations. No consumer is migrated by this candidate.

## D0003 | 2026-12-14 | Foundation accepted

The initial parser checkpoint is accepted for continued development. The public
package uses the proposed MIT license, consistent with the existing independent
Zig tools. The initial branch is main. Further behavior is qualified in separate
source changes; consumer integration remains separate.

## D0004 | 2026-12-14 | Contextual writer-based presentation

Help and human diagnostics borrow the consumer's writer and use the canonical
parser scope. No output routing, allocation, environment discovery or exit
policy in the renderers. Optional file-style selection examines only a
caller-selected stream and environment map, never changing its mode.

Descriptions and examples are single-line UTF-8; aligned syntax labels are
graphic ASCII. Control bytes are rejected in declarations. Overlong labels
move their description onto a continuation line; paragraph reflow and Unicode
display-column measurement are deferred. Syntax diagnostics avoid raw argv
and preserve exact failure identity and scope. Existing product schemas stay
outside the library.

## D0005 | 2026-12-14 | Shared partial scan

Completion and full admission share one token scanner. Incomplete terminal
values and absent final requirements become completion contexts, not executable
invocations. Static candidates borrow declarations and caller storage; typed
dynamic requests identify the value position without acquiring a provider,
running a product operation or reading the filesystem. Exact replacement tokens
are separate from shell escaping and result framing.

Bash, Fish, Zsh, PowerShell, POSIX sh and Nushell are available for qualification
on Home. The optional synthetic fixture checks actual external invocation and
result transport with each shell, including empty strings, Unicode, quotes,
spaces and metacharacters. Native shell registration and interactive insertion
remain separate gates. POSIX sh has no standardized programmable completion
interface. No shell or product config is modified.

## D0006 | 2026-12-14 | Completion wire v1 and native Bash adapter

Choose a bounded, control-free UTF-8 value/description TSV response with a
consumer-owned offline endpoint. The library supplies a writer, not discovery
or shell execution. Shell adapters convert literal tokens into their native
insertion syntax; they do not implement a second product grammar. Bash uses
explicit literal escaping and noquote rather than fullquote, which the PTY
probes found could allow substitution in inserted candidates.

The initial Bash adapter admits only literal simple end-of-line commands.
Unsupported shell syntax or an uncertain replacement boundary is a refusal.
Readline word-break settings remain unchanged. A bounded read plus provider
exit status and full framing validation prevent partial response publication.
Real PTY insertion and refusal tests cover this boundary. No profile or
consumer is migrated.

## D0007 | 2026-12-14 | Native Fish adapter

Reuse completion wire v1 unchanged and register native Fish argument
completions. Fish owns insertion and descriptions; the adapter guards the
exposed literal prefix before native tokenization, with no evaluation or
product dispatch. Bound the response read with a success-only NUL fence,
pipeline status and complete record validation. Preserve the existing Bash
contract. Share only the private PTY I/O mechanics between test drivers.

Fish supplies a synthetic prefix ending at the edited token, not necessarily
the physical end of the buffer. The actual native insertion proof retains
later arguments. Do not claim physical end-of-line enforcement for Fish.
No shell profile or consumer is migrated.

## D0008 | 2026-12-14 | Native Zsh adapter

Reuse completion wire v1 and the caller's native compinit. Bind the
registration to the selected literal executable. Admit the native command
words through the edited token with a literal guard, then use native quote
removal and compadd insertion and display. Zsh's bundled PCRE and system
modules supply literal admission and bounded byte reads. No evaluation of
input or provider output; retain native compadd quoting. Check provider
exit, EOF and complete response framing before publishing.

Qualify ZLE with history expansion enabled, including native descriptions,
wire capacities, quoted substitutions, suffix preservation and a command in
a pipeline. Refuse nonempty native suffixes under COMPLETE_IN_WORD rather
than inventing replacement semantics. Earlier command segments and the
native shell's independent expansion widgets remain outside this contract.
No profile or consumer is migrated.

## D0009 | 2026-12-14 | Nushell native completion composition

Reuse completion wire v1 with the installed Nushell 0.117 place record.
Generate a named command-specific function, not an extern declaration:
the latter changed attached quoted external argv in native probes.
Leave the external completer dispatcher under user ownership. Native
suggestion descriptions and literal insertion syntax are structured data.

The optional Unix adapter explicitly uses Bash for bounded response
capture. Native complete collects the stream before status is available;
native bounded slicing lost the status in probes. Use a fixed script with
literal argv, disabled startup files, a byte read bound, and pipefail.
No new library dependency or consumer executable is required.

Qualify at the end of the edited token, including an earlier argument
with later argv retained. Nushell exposes only the prefix even inline;
a hidden intra-token suffix may remain after insertion. This is a
known native limitation, not a claimed rejection or qualified case.
No profile, global dispatcher, installed software or consumer is changed.

## D0010 | 2026-12-14 | Native PowerShell adapter

Use the native argument completer and command AST under Standard native
argument passing. Literal AST values feed the same v1 endpoint; native
replacement extents permit refusing a nonempty intra-token suffix. Use
runtime single-quote escaping and structured CompletionResult values,
without interpreting response text. Omit the native stop-parsing marker
even when offered by the provider, because it cannot be preserved through
ordinary quoted insertion.

PowerShell's bundled .NET process APIs supply exact argv, bounded stdout,
discarded stderr, strict UTF-8 and exit status without another shell.
Inherit the FileSystem working directory and impose a cancellation deadline
on provider I/O and exit waiting, attempting termination of a still-running
provider on timeout. Qualify native queries and actual PSReadLine insertion
on Linux; do not claim Windows or Legacy argument passing. No profile or
consumer is migrated. POSIX sh remains transport-only.

## D0011 | 2026-12-14 | Closed values, repetitions and explicit-presence relations

Use consumer-declared immutable choice slices (including enum-derived
names), typed constant defaults, positive occurrence bounds, and pairwise
canonical-name conflict/require relations. Keep admitted Values borrowed
and preserve the existing first-explicit option lookup. Effective defaults
are explicit opt-in lookups; they consume no bindings and cannot masquerade
as supplied options or satisfy presence relations.

One declaration drives admission, human help and static completion.
Completion does not request dynamic discovery for a closed value set.
Attached choice tokens borrow the original option prefix and declared
choice; both shell wire and writer emit the same exact token. Repetitions
preserve argv order, and immediate conflicts and saturated options are
filtered from available completions.

Check declaration identity and direct contradictions at compile time.
Requirements are final-invocation checks, conflicts are immediate admission
checks. Do not turn this module into a semantic constraint solver or
inject product policy, environment defaults or execution. Existing shell
adapters and their documented boundaries remain unchanged. Synthetic
feature fixtures exercise the API and actual native shell insertion.
No product migration is implied.

## D0012 | 2026-12-14 | Versioned machine-readable grammar discovery

Expose an optional writer-based JSON grammar document under
cli-mod/grammar/v1. Project explicit stable fields rather than serializing
implementation structs or exposing internal action identities. Canonical
paths identify commands; declarations are emitted once in preorder and
ancestors describe inheritance and relations. Input limits are explicitly
supplied by the consumer. Keep declared numeric values lossless across
JSON consumers using exact decimal strings outside the safe integer range.

The optional __cli_describe_v1 endpoint is consumer-owned and standalone,
not a new parser side effect or installed command. The serializer validates
the grammar and borrows its writer; output limits, flushing, status and
routing remain caller-owned. No live state, runtime credentials, dynamic
candidate queries or product execution enter discovery.

Qualify a separate JSON consumer that constructs argv from discovered
paths, aliases, choices and requirements, including inherited options and
literal forwarding. Retain the existing human help and native completion
contracts. No product migration or new runtime dependency is implied.

## D0013 | 2026-12-14 | Independent terminal presentation

Expose a small writer-based cli.terminal surface independently of the
grammar: literal safe text and measurement, scoped tones, aligned
cells, rectangular tables, key/value records and bounded trees.
The existing style-selection API shares this implementation without
changing the grammar help layout or machine output contracts.

Use pinned Unicode 16.0.0 scalar classification derived reproducibly
from category and East Asian Width properties. Keep generated data and
its Unicode license, with no Python or foreign runtime dependency.
Escape malformed UTF-8, controls, format characters, variation selectors
and isolated marks before human output. Ambiguous width one is explicit;
do not duplicate a grapheme/shaping engine or claim universal width.

The caller supplies any column budget. Preflight layout shape, width
and depth before writing; refuse an undersized layout rather than
silently truncate or select a different presentation. No implicit
terminal size probe, flushing, screen state, allocation or product
policy. Qualify real redirected and PTY streams, exact regeneration
and independent module consumers. No consumer migration is implied.

## D0014 | 2026-12-14 | Consumer-driven strict grammar policies

The first Zig Audit integration requires its existing root -v/version
aliases, descendant -v verbosity, literal separate config path values,
standalone help and leading-only scan delimiter. Extend the common
grammar rather than preserve a second product parser. Existing defaults
remain unchanged. Explicit version commands supply alias help topics.
Declare strict delimiter/help and literal-next value policies in parser,
help and completion. Discovery v1 exposes additive optional fields for
nondefault policies and actual root version spellings. Existing default
schema snapshots remain byte-exact. No product-specific actions enter
the library.

## D0015 | 2026-12-14 | Bounded reusable path completion discovery

The first consumer must complete its real path arguments, not merely
enumerate static flags. Keep filesystem access outside the grammar and
share a caller-driven directory listing primitive. Preserve literal
prefix spelling, qualify files and directories by product-selected
policy, sort deterministically, and use explicit caller storage and
entry bounds. Do not read file contents or introduce a filesystem index,
shell evaluator or hidden recursive discovery. The product owns which
value requests use the provider and the final wire response budget.

## D0016 | 2026-12-14 | Literal positional routing

Wayspot's default application lookup and free-form search require exact
positional tokens without shell-style option interpretation. Introduce
literal_argument scopes with normal child precedence before the first
positional, no local/inherited options or contradictory delimiter policy,
and root offline requests preserved. Local help is accessible through
the root help path. Required-child groups reject missing subcommands.
Expose both nondefault policies in discovery; keep existing default
schemas unchanged. Add a directories-only path provider policy before
capacity accounting. Product-specific app matching and launching remain
outside the module.

## D0017 | 2026-12-14 | Positional-first admission

Workstream's existing strict position-before-options contract is a real
consumer requirement, particularly for destructive commands. Add an
opt-in leaf command policy requiring minimum positional arguments before
options and forbidding positionals after options. Parser, completion,
generated usage and discovery share that declaration. Keep explicit
forwarding compatible and preserve existing defaults. Do not encode
Workstream's domain-specific mutation preconditions in the library.

## D0018 | 2026-12-15 | Literal required positional prefix

Chronicle searches consume the first operand literally, including help and
option spellings, then admit ordinary options. Add an opt-in policy layered
on positional-first descendant leaves with standalone help; only required
positional tokens bypass option interpretation. Contextual help uses the
root help path. Parser, completion, help and discovery share that policy.
No product actions, query semantics or input source discovery enter the
library; all previous grammar defaults remain unchanged.


## D0019 | 2026-12-15 | Optional separate literal option values

WMIO's screenshot interface distinguishes absent --grid, bare --grid
(with a declared spacing), and --grid SPACING. Describe that shape
without inventing a second parser or changing existing consumer grammar.
On a leaf next_literal valued option, value_if_omitted supplies an
explicit typed binding when no next token exists or the next token
begins with two hyphens. Every other token is validated as the supplied
value, not reinterpreted after failure. Keep absence defaults distinct,
retain occurrence and conflict checks, expose bracketed value help and
an additive lossless discovery field, and offer appropriate long option
or value candidates in partial admission. No product mutation or
installed release change is implied.

## D0020 | 2026-12-15 | Prefix-only inherited group options

WMIO's explicit attachment selects a compositor incarnation only before the
operation. Introduce an opt-in inherited group option that is syntactically
admitted only before its child, while retaining explicit bindings, defaults,
requirements and relations in the descendant. Restrict it to non-executable
groups to avoid ambiguity about positional admission in executable groups.
Prefix-only ancestors do not break ordered or literal positional leaves.
Help anchors the spelling to the declaring group and completion uses the
scanner's same availability rule. Discovery adds an optional boolean; no
default schema changes, product-specific actions, or runtime behavior enter
the library.

## D0021 | 2026-12-15 | Executable group local admission and scope hygiene

Howl needs direct launch options alongside an offline completion child. Allow
non-inherited options on executable nodes with children, while retaining the
inherited-only rule for non-executable groups. Keep child precedence explicit:
a child token following an admitted local option fails rather than silently
changing actions or reinterpreting data. Local options, defaults, required
presence and relations do not cross a child boundary, even when a separately
declared descendant option uses the same spelling. Direct and subcommand usage
lines and completion reflect that distinction without a new discovery field.

Scope-local leading-delimiter and standalone-help placement count inputs since
selecting the command, not already-admitted ancestor bindings. Reject leading
forwarding with required inputs declared on the same node; such forwarding is
unreachable. Apply the completion wire's control-free field validation to all
authored presentation strings so validated static suggestions serialize.
Preserve existing prefix-only and inherited-only grammars, v1 schema, exact
forwarded argv and consumer pins. Capture the HC reported duplicate-help shape
as an exact regression; do not introduce generic deduplication absent evidence.

## D0022 | 2026-12-15 | Selective inherited option visibility

Comrade has one inherited prefix for client routing, but a server child must
never accept an explicit client destination. Add a compile-validated child
exclusion of visible inherited canonical option names, applying throughout
the subtree. Reject child selection if any admitted option would be removed;
do not silently drop bindings or reinterpret child names. Use identical
visibility in parsing, required/default resolution, relation ownership,
completion, help and discovery. A replacement declaration may reuse an
excluded spelling without acquiring the original declaration's bindings or
relations. Add an optional v1 discovery field; absent means no exclusions.
Keep all previously pinned consumers unchanged until their scheduled upgrade.

## D0023 | 2026-12-15 | Literal values with explicit attachment

Snowman compound crop coordinates may begin with a minus. A new literal
value syntax admits both exact separate and equals-attached tokens.
Preserve next_literal's separate-only contract for strict consumers and
the existing discovery field meanings. An attached value is always
explicit, even when empty or preceding another option; omitted-value
defaults only apply to separate spelling. Parser, partial admission,
help and schema share the additive policy. No product-specific parsing
enters the module.
