# cli-mod

An independent, module-only Zig library for intuitive, composable command-line
interfaces. One product-owned grammar is intended to drive argument admission,
help, shell completion, diagnostics and machine-readable discovery.

The library owns interface mechanics. Applications own command vocabulary,
semantic validation, execution, output schemas and exit status policy.

## Current scope

The initial parser supports nested commands and aliases, executable command
groups, direct-action-local, inherited and prefix-only group options, flags, text and decimal integers, required options,
bounded positional arguments, closed text choices, enum-derived choices,
constant option defaults, optional separate option values, bounded repeated options, configurable root version
spellings, literal and ordered positional scopes and required children, strict token
admission policies, explicit option
conflicts and dependencies, offline help/version selection, exact argv
forwarding and structured syntax failures. Compile-time checks reject ambiguous
or malformed declarations. Parsing does not allocate or perform I/O.

Contextual help and human diagnostics write directly to a caller-owned writer.
They share the parser's declarations and canonical scope, with optional ANSI
styling and an automatic color policy for a selected stream. The shared partial
parser provides static completion candidates and typed dynamic-value requests.
A bounded completion transport and native Bash, Fish, Zsh, Nushell and
PowerShell adapters are available. Machine-readable grammar discovery is
available as versioned JSON. Independent terminal presentation provides safe
text, aligned fields, tables, key-value records and trees.
See [grammar contract](docs/grammar.md) for exact semantics and
[decision log](decisionlog.md) for the project's direction.

## Example

Consumers import the package module as `cli` and supply their own action enum.

```zig
const cli = @import("cli");

const Action = enum { inspect };
const G = cli.Grammar(Action);

const root: G.Command = .{
    .name = "demo",
    .description = "Inspect an item",
    .children = &.{.{
        .name = "inspect",
        .description = "Inspect one item",
        .action = .inspect,
        .arguments = &.{.{
            .name = "ID",
            .description = "Item identifier",
            .kind = .unsigned,
        }},
        .options = &.{.{
            .name = "verbose",
            .short = 'v',
            .description = "Show details",
        }},
    }},
};

fn parse(argv: []const []const u8, scratch: []cli.Binding) G.Result {
    return G.parse(&root, argv, scratch, .{});
}
```

Pass argv without the executable name and a caller-owned binding slice.
For example, `inspect 42 -v` yields action `.inspect`, an unsigned positional
value of 42 and a present flag named `verbose`. The caller decides how to
execute and present the result. Keep argv and scratch alive while using it.

## Richer declarations

Use a closed text choice set directly, or derive its spellings from a
consumer-owned enum. The admitted value remains borrowed text; the
consumer can project it into its own enum using `Value.asEnum`.

```zig
const Profile = enum { linear, smooth };
const profile: cli.Option = .{
    .name = "profile",
    .description = "Drag movement profile",
    .kind = .text,
    .choices = cli.enumChoices(Profile),
    .default_value = .{ .text = @tagName(Profile.linear) },
};
```

An executable node with children can declare non-inherited options for its
direct action. These are absent from child help, completion and invocation.
An explicitly supplied local option prevents subsequent child selection
with a syntax error, rather than leaking its value into another action.

An inherited option on a non-executable group may set `prefix_only = true`.
Its value must be admitted before selecting a child, but the resulting binding,
constant default, requirements and relations remain visible to the descendant.
Help places the option at its declaring group; completion never suggests its
spelling after child selection. It composes with strict positional-first or
literal positional leaves without treating the ancestor prefix as a local option.

A child may exclude inherited options by canonical name, including prefix-only
options. For example, use `.exclude_inherited = &.{"port"}` on a server child
when the parent's `--port` selects a client destination. The excluded option
and its defaults, requirements and relations are absent throughout that
subtree. A child cannot be selected after an explicit excluded option was
supplied; the parser rejects the child token and completion omits it.
A separately declared option may reuse the excluded spelling without
inheriting its binding or relations.

An invocation's `option` and `optionAt` return explicit occurrences only.
`optionCount` counts those occurrences; `effectiveOption` uses a declared
fallback if the option was absent. Defaults take no binding storage and
do not satisfy explicit-presence relations. Set `max_occurrences` to admit
repetitions in input order.

A valued option with `value_syntax = .literal` accepts both an exact separate
token (including dash-prefixed compound values) and an equals-attached value.
The stricter `next_literal` policy remains separate-only.

A leaf valued option with either literal policy can declare
`value_if_omitted`, for example a grid spacing of 100 when `--grid` is
supplied without a value. The option remains absent when not supplied.
The next token is its explicit value unless absent or beginning with
two hyphens; an invalid supplied value is never silently replaced.
An attached value under `literal` is always explicit, never the omitted-value
constant. Help, completion and discovery share this opt-in policy.

Declare pairwise syntax constraints in a command's `relations` slice, for
example `.{ .kind = .conflicts, .option = "file", .other = "stdout" }`
or `.{ .kind = .requires, .option = "x", .other = "y" }`.
Conflicts are symmetric, requirements directed, and both refer to canonical
option names visible in the declaring scope. Relations also apply to
descendants while both original operands remain visible. Missing dependencies are checked at final invocation; partial
completion still offers available dependency options. Domain semantics
remain the consumer's responsibility.

Closed choices supply static completion candidates without querying a
dynamic provider. Help exposes the choices, defaults, repeat bounds and
relations. Completion suppresses saturated options and candidates that
would immediately violate a declared conflict.

## Help and diagnostics

A parsed help scope can be rendered with
`try G.writeHelp(scope, writer, .plain)`. A parse failure can be rendered
with `try G.writeDiagnostic(failure, writer, .plain)`. Both borrow the writer,
propagate write failures, and leave flushing and exit status to the application.

Use `try cli.fileStyle(file, io, environ_map)` for automatic color selection
on a specific stdout or stderr file. It respects nonempty NO_COLOR, TERM,
terminal presence and ANSI support, without changing the terminal's mode.
Callers that already know the terminal facts can use `cli.autoStyle` instead,
or select an explicit `.plain` or `.ansi` style.

Options can declare a display-only `value_name` and commands can declare
single-line `examples`. Help derives aliases, usage, inherited options,
required values, positional cardinality and forwarding hints from the grammar.
Diagnostics report the exact syntax code's meaning and canonical help path;
they do not echo raw argv values. The application retains its machine-readable
errors and output contracts.

## Machine-readable discovery

`try G.writeSchema(&root, limits, writer)` writes one compact JSON document
with schema identity `cli-mod/grammar/v1` and a terminating LF. It uses
the same validated immutable declarations as parsing, help and completion.

An application may handle an exact standalone `cli.introspection.endpoint`
(`__cli_describe_v1`) before its normal parser and expose that document.
The endpoint is opt-in, not an automatically installed command. Pass the
actual parser limits, flush through the selected writer, and return success
only for a complete document.

Agents receive canonical paths, aliases, executable/group status, local
option declarations, inheritance, positional cardinality, closed choices,
defaults, constraints, forwarding behaviour and built-in syntax. The root
path segment names the grammar and is not part of argv. Visible inherited
options and relations are resolved from ancestor paths and branch exclusions; no duplicate
catalogue is emitted. Internal action enum tags, live values and runtime
availability are not exposed. Large integers are encoded losslessly.

See [the v1 discovery contract](docs/grammar.md#machine-readable-discovery)
for field definitions. The optional `zig build schema-test` runs an
independent Python consumer that discovers the synthetic executable and
constructs invocations from its JSON, without a mirrored command list.

## Completion

The optional `cli.paths.collect` provider lists one explicitly selected
directory into caller-owned candidate and byte buffers. It preserves the
typed Unix path prefix, supplies sorted literal file and directory paths,
and allows the product to select a file suffix or directories-only policy, hidden-entry and symlink
policy. The parser remains I/O-free; the consumer invokes discovery only
for an admitted dynamic value request. See [path discovery](docs/grammar.md#path-discovery).


Pass completed tokens (without the executable) and the unfinished token to
`G.complete(&root, argv, prefix, binding_storage, candidate_storage, limits)`.
The result is a completion context or a syntax failure, never an executable
invocation. The same scanner admits complete and partial commands. Static
suggestions use the declared command tree, aliases and visible unused options;
each candidate writes its exact replacement token with `writeValue`.

When a value is expected, the context includes a `ValueRequest` that identifies
its option or positional declaration, prefix and any attached option spelling.
The application can supply current dynamic candidates, use `accepts` to check
their syntax and `writeReplacement` to render an exact replacement token.
Ranking, filesystem access, product discovery and shell quoting are outside
the parser. Neither full nor partial parsing performs I/O or allocates.

### Bash completion

The optional `cli.shell` API provides the shared v1 completion transport.
Applications handle `cli.shell.endpoint` (`__cli_complete_v1`) before normal
dispatch, passing completed tokens and the last prefix to the partial parser.
Write candidates with `cli.shell.Records` and flush only through the selected
output writer. The endpoint must be read-only and return success only for
a complete response.

Generate registration with `try cli.shell.writeBash("demo", writer)`, then
source the generated Bash script explicitly. No shell startup file is edited.
The adapter completes literal simple commands at the end of the line,
including quotes, escaped spaces, attached option values and Unicode.
It refuses expansion-dependent, compound or mid-line input rather than
interpreting shell code. See [grammar contract](docs/grammar.md#shell-completion-transport)
for framing, limits and consumer responsibilities.

The optional `zig build bash-test` step drives real Readline in a private PTY
and checks the resulting process argv, including hostile metacharacters.
It requires Bash and Python 3 but no additional Python packages.

### Fish completion

Generate registration with `try cli.shell.writeFish("demo", writer)`, then
source the script explicitly in Fish. It uses the same offline endpoint
and bounded response format as Bash. Fish handles literal tokenization and
insertion, including candidate descriptions. The adapter admits only a
literal simple command prefix and refuses expansion-dependent input.

Fish supplies a synthetic completion prefix through the token being edited;
the real cursor and later arguments remain under Fish's native completion
ownership. Mid-token and earlier-token edits are qualified with exact argv
receipts, including preservation of later arguments.

The optional `zig build fish-test` step uses native completion queries and an
isolated interactive PTY. It requires Fish and Python 3, not additional
Python packages or user configuration.

### Zsh completion

Generate registration with `try cli.shell.writeZsh("demo", writer)`, then
source the script after initializing Zsh's native completion system
(`autoload -Uz compinit; compinit`). The adapter uses the bundled
Zsh PCRE and system modules and the same completion endpoint as Bash and
Fish. It admits literal native command words, uses native quote removal
and lets compadd own insertion and candidate descriptions.

The adapter completes the current command segment, including a literal
command in a pipeline. Later arguments are preserved by ZLE. With
COMPLETE_IN_WORD enabled, a nonempty native suffix is refused rather than
silently overwritten. Unsupported expansion-dependent words are not
admitted to the endpoint.

The optional `zig build zsh-test` step qualifies the actual completion
registration, pager descriptions, exact transport limits and ZLE
insertion in a private PTY, with Python 3 and no extra packages.

### Nushell completion

Generate a sourceable script with `try cli.shell.writeNu("demo", writer)`.
It declares a command-specific completer without registering an extern
signature or modifying the caller's global completer. Source the saved script
and route the existing external-completion dispatcher to the generated
function. For a shell without an existing dispatcher, for example:

```nu
source demo-completion.nu
$env.config.completions.external.completer = {|place|
    if $place.command.0? == "demo" {
        cli-mod complete demo $place
    } else {
        null
    }
}
```

If a dispatcher already exists, add the command-specific branch instead of
replacing unrelated completion behavior. Nushell 0.117.0's native place
records and structured descriptions are supported. The Unix adapter has
an explicit Bash dependency for bounded child response capture: Nushell's
complete collects output before exposing the exit code, and slicing its
stream can lose that status. The Zig library still has no third-party
package dependencies.

Complete at the end of the edited token. Later arguments are preserved,
but Nushell exposes only the text through the cursor, including in inline
completion. A cursor inside a token can leave its unseen suffix attached
to the new value; whole-token replacement from that context is not
qualified. No adapter-side detection of the hidden suffix is claimed.

The optional `zig build nu-test` step checks native completion queries,
explicit dispatcher composition, ordinary external argv, exact wire bounds
and real Reedline insertion in a private PTY. It requires Nushell, Bash
and Python 3. It reports the native mid-token limitation separately.

### PowerShell completion

Generate a sourceable script with `try cli.shell.writePwsh("demo", writer)`.
Dot-source it in PowerShell to register a native argument completer for the
selected application. The adapter uses the native command AST, completion
replacement context and runtime single-quote escaping, with the same
offline completion endpoint as the other shells.

The adapter requires Standard native argument passing. It admits literal
arguments and incomplete final quotes, preserves later arguments, and
refuses edits inside a token when the AST exposes a remaining suffix.
Expressions, expansion-dependent words, unsupported parameter syntax and
the special --% stop-parsing marker are not admitted.

PowerShell's bundled .NET process APIs provide bounded byte capture and
exit status directly, without another shell. The child uses the current
FileSystem location and a literal argument list. A three-second cancellation
deadline bounds provider I/O and waiting; the adapter attempts to terminate
a still-running provider on refusal or timeout. The producer must still be
a read-only, bounded completion endpoint.

The optional `zig build pwsh-test` step qualifies native TabExpansion2
queries, response bounds and PSReadLine insertion with actual argv receipts.
It requires PowerShell, PSReadLine and Python 3. PowerShell 7.7.1 with
PSReadLine 2.4.5 on Linux is the qualified runtime; Windows argument-passing
modes and other platforms are not qualified by this gate.

The optional `zig build shell-test` step runs a non-installed synthetic
executable through Bash, Fish, Zsh, PowerShell, POSIX sh and Nushell using
Python 3 as the test driver. It qualifies exact argument and fixture-result
transport; the five native shell gates are separate. No shell profile
or installed executable is changed.

## Terminal presentation

The independent `cli.terminal` API does not require a grammar declaration.
It borrows caller-owned cells and a writer; it neither allocates nor flushes.

```zig
const term = @import("cli").terminal;

try term.writeTable(writer, &.{
    .{ .heading = .{ .text = "Job", .tone = .bold } },
    .{ .heading = .{ .text = "State", .tone = .bold } },
    .{ .heading = .{ .text = "PID" }, .alignment = .right },
}, &.{
    &.{ .{ .text = "home" }, .{ .text = "ready", .tone = .success }, .{ .text = "12345" } },
    &.{ .{ .text = "kitten" }, .{ .text = "idle" }, .{ .text = "7" } },
}, .{ .style = .plain, .columns = 80 });
```

Use `writeFields` for aligned key/value records, `writeTree` for ASCII
or Unicode trees, `writeAligned` for standalone padded cells, and
`writeText` or `writeCell` for literal terminal text. Measure with
`measure`; invalid UTF-8 and controls become visible ASCII escapes.
The column budget is supplied by the caller; layouts that do not fit
return an error before writing instead of truncating values.

The existing `Style`, `autoStyle` and `fileStyle` exports now share
the terminal module's implementation. Automatic style selection keeps
redirected output plain and respects NO_COLOR and TERM. Explicit ANSI
decoration never changes the measured width of a cell.

Unicode scalar widths use pinned Unicode 16.0.0 data, including
wide/fullwidth characters and combining marks. Ambiguous widths are
one; this is not a grapheme-aware terminal emulator, bidi resolver or
font-shaping engine. There is no implicit line wrapping or terminal
size query. Keep machine-readable output on its own writer and schema.
See [terminal presentation](docs/terminal.md) for the exact policy.

The optional `zig build terminal-test` gate checks generated data
reproducibility and real terminal versus redirected output. The renderer
does not need Python or any additional runtime package; the optional
regeneration gate needs Python with Unicode 16.0.0 data.

## Development

Requires Zig 0.17.0. There are no third-party package dependencies.

```sh
zig build test-unit
zig build test-invalid -Dcase=alias_collision
zig build test
zig build test -Doptimize=ReleaseSafe
zig build check
```

Use `test-unit` for the library and consumer edit loop. `test-invalid` runs
the compiler rejection cases; select one by name with `-Dcase=NAME` (see
`cases` in `tests/invalid.zig`). Unknown names fail. The default build,
`test` and `check` always run both suites in full, even with a selector.
The `check` step also verifies formatting and runs zig-audit. It requires a
Git checkout and zig-audit on PATH. There is no installed program or runtime
component.

To consume a reviewed release, add a dependency pinned to its immutable
revision and Zig package content hash, then import
`dependency.module("cli")` as `cli` in the application's build graph.
The package name is `cli_mod`.

## License

[MIT](LICENSE). Generated Unicode property data is distributed with the
[Unicode data license](LICENSES/unicode.txt).
