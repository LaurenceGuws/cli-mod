# cli-mod

An independent, module-only Zig library for intuitive, composable command-line
interfaces. One product-owned grammar is intended to drive argument admission,
help, shell completion, diagnostics and machine-readable discovery.

The library owns interface mechanics. Applications own command vocabulary,
semantic validation, execution, output schemas and exit status policy.

## Current scope

The initial parser supports nested commands and aliases, executable command
groups, inherited options, flags, text and decimal integers, required options,
bounded positional arguments, offline help/version selection, exact argv
forwarding and structured syntax failures. Compile-time checks reject ambiguous
or malformed declarations. Parsing does not allocate or perform I/O.

Contextual help and human diagnostics write directly to a caller-owned writer.
They share the parser's declarations and canonical scope, with optional ANSI
styling and an automatic color policy for a selected stream. Completion,
introspection and general-purpose terminal presentation are not implemented yet.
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

## Development

Requires Zig 0.17.0. There are no third-party package dependencies.

```sh
zig build test
zig build test -Doptimize=ReleaseSafe
zig build check
```

The test step runs source-local tests, a consumer importing the actual module,
and compiler-negative declaration fixtures. The check step also checks
formatting and runs the repository's zig-audit gate (requires zig-audit on
PATH and a Git checkout). The default build runs tests; there is no installed
program or runtime component.

To consume a reviewed release, add a dependency pinned to its immutable
revision and Zig package content hash, then import
`dependency.module("cli")` as `cli` in the application's build graph.
The package name is `cli_mod`.

## License

[MIT](LICENSE).
