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
