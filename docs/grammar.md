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
A help/version result does not execute a command. Rendering is not yet part
of this implementation.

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

## Deliberately deferred

Repeated options, general option conflicts and dependencies, default values,
enum/path-specific syntax, additional optional positional shapes, explicit
version aliases, generated help, completion, human diagnostics and terminal
presentation are future work. Do not advertise these as implemented or
introduce a parallel declaration language for them.
