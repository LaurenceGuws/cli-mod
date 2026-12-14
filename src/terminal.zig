//! Independent, allocation-free human terminal presentation.
const std = @import("std");
const width = @import("terminal_width.zig");
const Writer = std.Io.Writer;

/// ANSI styling is explicit; plain output adds no escape sequences.
pub const Style = enum { plain, ansi };

/// Resolve automatic color from caller-provided facts without reading the host.
/// Nonempty NO_COLOR, missing/dumb TERM and nonterminal writers select plain.
pub fn autoStyle(is_terminal: bool, no_color: ?[]const u8, term: ?[]const u8) Style {
    if (!is_terminal) return .plain;
    if (no_color) |value| {
        if (value.len != 0) return .plain;
    }
    const terminal = term orelse return .plain;
    if (terminal.len == 0 or std.mem.eql(u8, terminal, "dumb")) return .plain;
    return .ansi;
}

/// Select automatic styling for a caller-selected file without changing its mode.
/// Redirection, disabled color or a terminal without ANSI support selects plain.
pub fn fileStyle(
    file: std.Io.File,
    io: std.Io,
    environ: *const std.process.Environ.Map,
) std.Io.Cancelable!Style {
    if (autoStyle(true, environ.get("NO_COLOR"), environ.get("TERM")) == .plain) return .plain;
    if (!try file.isTty(io) or !try file.supportsAnsiEscapeCodes(io)) return .plain;
    return .ansi;
}

/// Unicode data version used by the deterministic scalar width policy.
pub const unicode_version = width.version;

/// Caller-selected horizontal alignment.
pub const Alignment = enum { left, right, center };

/// Optional semantic ANSI decoration; never affects measured width.
pub const Tone = enum { normal, bold, muted, accent, success, warning, failure };

/// Literal caller-owned text, not an ANSI escape stream.
pub const Cell = struct {
    text: []const u8,
    tone: Tone = .normal,
};

/// Shared layout options. A null column budget leaves width unconstrained.
pub const Options = struct {
    style: Style = .plain,
    columns: ?usize = null,
    gap: usize = 2,
    glyphs: enum { ascii, unicode } = .ascii,
};

/// Layout errors are detected before writing; writer errors may leave partial output.
pub const Error = error{ InvalidShape, TooManyColumns, TooDeep, WidthOverflow, DoesNotFit } || Writer.Error;

const max_columns = 32;
const max_depth = 32;

const Fragment = struct {
    bytes: []const u8,
    columns: usize,
    escape: union(enum) { none, byte: u8, scalar: u21 } = .none,
};

/// One UTF-8 scalar at a time, with invalid bytes consumed singly.
/// Escapes controls, format characters, unassigned scalars and isolated marks.
const Text = struct {
    rest: []const u8,
    has_base: bool = false,

    fn next(self: *Text) ?Fragment {
        if (self.rest.len == 0) return null;
        // Common ASCII prose and identifiers need no scalar table lookup.
        var ascii: usize = 0;
        while (ascii < self.rest.len and self.rest[ascii] >= 0x20 and self.rest[ascii] <= 0x7e) : (ascii += 1) {}
        if (ascii != 0) {
            const bytes = self.rest[0..ascii];
            self.rest = self.rest[ascii..];
            self.has_base = bytes[bytes.len - 1] != ' ';
            return .{ .bytes = bytes, .columns = ascii };
        }
        const len = std.unicode.utf8ByteSequenceLength(self.rest[0]) catch 0;
        const cp = if (len != 0 and len <= self.rest.len)
            std.unicode.utf8Decode(self.rest[0..len]) catch null
        else
            null;
        const scalar = cp orelse {
            const byte = self.rest[0];
            self.rest = self.rest[1..];
            self.has_base = false;
            return .{ .bytes = &.{}, .columns = 4, .escape = .{ .byte = byte } };
        };
        const bytes = self.rest[0..len];
        self.rest = self.rest[len..];
        const class = width.classify(scalar);
        if (class == .escape or (class == .zero and !self.has_base)) {
            self.has_base = false;
            const columns: usize = switch (scalar) {
                '\n', '\r', '\t' => 2,
                0...8, 11...12, 14...31, 127...159 => 4,
                else => 4 + hexDigits(scalar),
            };
            return .{ .bytes = bytes, .columns = columns, .escape = .{ .scalar = scalar } };
        }
        if (class != .zero) self.has_base = scalar != ' ';
        return .{ .bytes = bytes, .columns = switch (class) {
            .narrow => 1,
            .wide => 2,
            .zero => 0,
            .escape => 0,
        } };
    }
};

fn hexDigits(cp: u21) usize {
    var value = cp;
    var digits: usize = 1;
    while (value >= 16) : (digits += 1) value >>= 4;
    return digits;
}

fn add(a: usize, b: usize) error{WidthOverflow}!usize {
    return std.math.add(usize, a, b) catch error.WidthOverflow;
}

fn checkWidth(columns: usize, limit: ?usize) error{DoesNotFit}!void {
    if (limit) |max| {
        if (columns > max) return error.DoesNotFit;
    }
}

/// Measure the number of display columns produced by writeText, using a fixed
/// scalar-width policy (ambiguous width one; no terminal-specific shaping).
pub fn measure(text: []const u8) error{WidthOverflow}!usize {
    var iterator: Text = .{ .rest = text };
    var result: usize = 0;
    while (iterator.next()) |part| {
        result = try add(result, part.columns);
    }
    return result;
}

/// Write safe, single-line terminal text. Invalid UTF-8 and control/format
/// scalars become visible ASCII escapes. No style, newline or flush is added.
pub fn writeText(writer: *Writer, text: []const u8) Writer.Error!void {
    var iterator: Text = .{ .rest = text };
    while (iterator.next()) |part| {
        switch (part.escape) {
            .none => try writer.writeAll(part.bytes),
            .byte => |byte| try writer.print("\\x{x:0>2}", .{byte}),
            .scalar => |cp| switch (cp) {
                '\n' => try writer.writeAll("\\n"),
                '\r' => try writer.writeAll("\\r"),
                '\t' => try writer.writeAll("\\t"),
                0...8, 11...12, 14...31, 127...159 => try writer.print("\\x{x:0>2}", .{cp}),
                else => try writer.print("\\u{{{x}}}", .{cp}),
            },
        }
    }
}

/// Write a literal cell with optional scoped ANSI styling. The caller owns
/// the writer and flushing; successful styled writes restore default SGR.
pub fn writeCell(writer: *Writer, cell: Cell, style: Style) Writer.Error!void {
    const sequence: []const u8 = if (style == .plain) "" else switch (cell.tone) {
        .normal => "",
        .bold => "\x1b[1m",
        .muted => "\x1b[2m",
        .accent => "\x1b[36m",
        .success => "\x1b[32m",
        .warning => "\x1b[33m",
        .failure => "\x1b[31m",
    };
    if (sequence.len != 0) try writer.writeAll(sequence);
    try writeText(writer, cell.text);
    if (sequence.len != 0) try writer.writeAll("\x1b[0m");
}

/// Write a field padded to the requested display width. Too-small widths
/// refuse before writing. No newline, truncation or allocation occurs.
pub fn writeAligned(writer: *Writer, cell: Cell, columns: usize, alignment: Alignment, style: Style) Error!void {
    const actual = try measure(cell.text);
    if (actual > columns) return error.DoesNotFit;
    try aligned(writer, cell, columns - actual, alignment, style, false);
}

fn aligned(writer: *Writer, cell: Cell, padding: usize, alignment: Alignment, style: Style, last: bool) Writer.Error!void {
    const left = switch (alignment) {
        .left => 0,
        .right => padding,
        .center => padding / 2,
    };
    try writer.splatByteAll(' ', left);
    try writeCell(writer, cell, style);
    if (!last) try writer.splatByteAll(' ', padding - left);
}

/// A table column's heading and alignment; rows borrow caller-owned cells.
pub const Column = struct {
    heading: Cell,
    alignment: Alignment = .left,
};

/// Render a header and zero or more rectangular rows with measured columns.
/// Up to 32 columns; malformed rows or a too-small budget refuse before
/// output. No trailing layout padding after the last cell, no allocation.
pub fn writeTable(writer: *Writer, columns: []const Column, rows: []const []const Cell, options: Options) Error!void {
    if (columns.len == 0) return error.InvalidShape;
    if (columns.len > max_columns) return error.TooManyColumns;
    var widths: [max_columns]usize = undefined;
    for (columns, 0..) |column, i| widths[i] = try measure(column.heading.text);
    for (rows) |row| {
        if (row.len != columns.len) return error.InvalidShape;
        for (row, 0..) |cell, i| widths[i] = @max(widths[i], try measure(cell.text));
    }
    var total: usize = 0;
    for (widths[0..columns.len], 0..) |columns_wide, i| {
        if (i != 0) total = try add(total, options.gap);
        total = try add(total, columns_wide);
    }
    try checkWidth(total, options.columns);
    for (columns, 0..) |column, i| {
        if (i != 0) try writer.splatByteAll(' ', options.gap);
        try aligned(writer, column.heading, widths[i] - try measure(column.heading.text), column.alignment, options.style, i + 1 == columns.len);
    }
    try writer.writeByte('\n');
    for (rows) |row| {
        for (row, columns, 0..) |cell, column, i| {
            if (i != 0) try writer.splatByteAll(' ', options.gap);
            try aligned(writer, cell, widths[i] - try measure(cell.text), column.alignment, options.style, i + 1 == columns.len);
        }
        try writer.writeByte('\n');
    }
}

/// One key/value field. Both labels and values are literal terminal text.
pub const Field = struct { key: Cell, value: Cell };

/// Render a flat record, aligning the value column after the widest key.
/// Empty input emits nothing; empty keys and too-small widths refuse atomically.
pub fn writeFields(writer: *Writer, fields: []const Field, options: Options) Error!void {
    if (fields.len == 0) return;
    var key_width: usize = 0;
    var value_width: usize = 0;
    for (fields) |field| {
        if (field.key.text.len == 0) return error.InvalidShape;
        key_width = @max(key_width, try measure(field.key.text));
        value_width = @max(value_width, try measure(field.value.text));
    }
    const total = try add(try add(try add(key_width, 1), options.gap), value_width);
    try checkWidth(total, options.columns);
    for (fields) |field| {
        try writeCell(writer, field.key, options.style);
        try writer.writeByte(':');
        try writer.splatByteAll(' ', try add(key_width - try measure(field.key.text), options.gap));
        try writeCell(writer, field.value, options.style);
        try writer.writeByte('\n');
    }
}

/// Immutable, caller-owned tree node. The depth limit also rejects cycles.
pub const Node = struct {
    label: Cell,
    children: []const Node = &.{},
};

/// Render a single tree with ASCII or Unicode connectors. Validate its full
/// depth and line width before output. The root counts as depth one (max 32).
pub fn writeTree(writer: *Writer, root: Node, options: Options) Error!void {
    try checkTree(root, 0, options.columns);
    var continuation: [max_depth]bool = undefined;
    try renderTree(writer, root, 0, &continuation, options);
}

fn checkTree(node: Node, depth: usize, limit: ?usize) Error!void {
    if (depth >= max_depth) return error.TooDeep;
    try checkWidth(try add(depth * 4, try measure(node.label.text)), limit);
    for (node.children) |child| try checkTree(child, depth + 1, limit);
}

fn renderTree(writer: *Writer, node: Node, depth: usize, continuation: *[max_depth]bool, options: Options) Error!void {
    if (depth != 0) {
        for (continuation[0 .. depth - 1]) |more| {
            try writer.writeAll(if (more)
                (if (options.glyphs == .ascii) "|   " else "│   ")
            else
                "    ");
        }
        const more = continuation[depth - 1];
        try writer.writeAll(if (options.glyphs == .ascii)
            (if (more) "|-- " else "`-- ")
        else
            (if (more) "├── " else "└── "));
    }
    try writeCell(writer, node.label, options.style);
    try writer.writeByte('\n');
    for (node.children, 0..) |child, i| {
        continuation[depth] = i + 1 != node.children.len;
        try renderTree(writer, child, depth + 1, continuation, options);
    }
}
