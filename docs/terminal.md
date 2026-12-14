# Terminal presentation contract

The optional `cli.terminal` module provides writer-based human output
primitives, independently of the grammar. It borrows immutable caller
data and a std.Io.Writer, allocates nothing, performs no implicit terminal
discovery, and does not flush, close or retry a writer. It does not own
product status labels, output routing, JSON contracts, process lifecycle,
or terminal state.

## Literal text and width

`writeText` writes one literal field without an appended newline.
`measure` counts columns in that escaped representation. They share one
streaming scalar iterator and an ASCII-run fast path.

- Valid printable ASCII is preserved. Ordinary Unicode scalar values
  are preserved as UTF-8.
- Invalid UTF-8 is consumed byte by byte and rendered as two-digit
  lowercase hexadecimal escapes. C0 controls, DEL and C1 controls
  also become hexadecimal escapes, except LF, CR and TAB which become
  the visible two-character escape spellings.
- Format characters, unassigned scalars, line/paragraph separators,
  and variation selectors become visible Unicode hexadecimal escapes.
  This includes bidi formatting controls and zero-width joiners.
- East Asian Wide and Fullwidth admitted scalars count as two columns.
  Nonspacing and enclosing combining marks count as zero when following
  a base in the same cell; isolated marks at the beginning of a cell,
  after ASCII space or after an escaped fragment are escaped. Other
  admitted scalars count as one. Ambiguous width is explicitly one.

These rules are a deterministic scalar-width policy based on Unicode
16.0.0, not universal terminal width. Emoji sequences, script shaping,
spacing marks, private-use glyphs, bidi reordering, fonts, locale and
terminal-specific ambiguous-width policy may display differently.
Escaping control sequences prevents those input bytes from acting as
terminal controls; the output is not a reversible encoding or protection
against every Unicode visual confusable. Use the machine format when
exact original bytes are needed.

The generated interval table is derived from Python's standard
unicodedata category and East Asian Width properties, with the explicit
variation-selector exclusion in tools/generate_width.py. The generator
requires exactly Unicode 16.0.0 and refuses a different database version.
Run:

```sh
python3 tools/generate_width.py --check
python3 tools/generate_width.py PATH_TO_NEW_OUTPUT
```

The check reproduces the exact source bytes without modifying the
checkout. The generated table is source-time data, not a Python runtime
dependency or a copy of Wattle's grapheme/bidi engine. The Unicode data
license is retained in LICENSES/unicode.txt.

## Styles

A Cell contains borrowed text and a Tone (normal, bold, muted, accent,
success, warning or failure). `writeCell` emits only library-owned
SGR sequences in ANSI mode and restores default SGR after a successful
decorated cell. Plain mode adds no ANSI sequences. Layout padding is
outside the cell's decoration. A writer failure may leave partial text
or an unfinished style sequence; the caller owns recovery.

The existing automatic policy remains shared: `autoStyle` takes
caller-supplied facts; `fileStyle` queries only the supplied file
and environment map. A nonterminal, unsupported ANSI, nonempty
NO_COLOR, or missing/empty/dumb TERM selects plain. No terminal mode
is changed. Explicit style choice remains the caller's prerogative.
The renderer does not query terminal size; Options.columns is an optional
caller-supplied maximum for the layout's modeled line width.

## Layout primitives

| Function | Shape and policy |
| --- | --- |
| writeAligned | One literal cell padded to the requested width, left/right/center |
| writeTable | 1 to 32 column declarations with headings, then rectangular rows |
| writeFields | Ordered key/value pairs; nonempty keys, colon and aligned value column |
| writeTree | One root with caller-owned child slices, ASCII or Unicode connectors |

Tables measure each column across its heading and all rows before
rendering. The default gap is two spaces; each column's alignment
applies to the heading and every cell. Center alignment puts an odd
extra space on the right. The last cell does not receive trailing
alignment padding. An empty row set still writes the heading; empty
fields write nothing. Tables and fields use the caller-selected gap.
Trees use four columns per nesting level and preserve branch continuity;
the root counts as depth one, with a maximum depth of 32. A cyclic
structure cannot pass the depth check. The caller owns total node and
row counts and must keep borrowed data unchanged through the complete
operation.

Invalid shapes, too many columns, excessive tree depth, checked width
arithmetic overflow, and a too-small explicit width budget return errors
before any output. The table budget is its full measured rectangle even
where the final cell has no trailing pad. No implicit truncation, wrapping,
column dropping or layout fallback occurs. Successful table, field and
tree output ends every emitted record with LF. The aligned/text/cell
primitives add no newline.

The caller owns the decision to use human presentation, whether to select
an alternate narrow layout, and the output capacity. Writer failures
propagate and may leave partial output. Machine-readable data and
grammar help keep their own contracts. This module is not a TUI,
progress scheduler, terminal screen buffer or output schema framework.
