//! Exercise terminal presentation as a consumer without a grammar declaration.
const std = @import("std");
const cli = @import("cli");
const term = cli.terminal;

test "literal text escaping and measurement agree" {
    const Case = struct { input: []const u8, output: []const u8, columns: usize };
    const cases = [_]Case{
        .{ .input = "", .output = "", .columns = 0 },
        .{ .input = "ASCII text", .output = "ASCII text", .columns = 10 },
        .{ .input = "é日", .output = "é日", .columns = 3 },
        .{ .input = "e\u{301}", .output = "e\u{301}", .columns = 1 },
        .{ .input = "日本語", .output = "日本語", .columns = 6 },
        .{ .input = "😀", .output = "😀", .columns = 2 },
        .{ .input = "│", .output = "│", .columns = 1 },
        .{ .input = "\u{301}", .output = "\\u{301}", .columns = 7 },
        .{ .input = "a \u{301}", .output = "a \\u{301}", .columns = 9 },
        .{ .input = "a\n\r\t\x1b[2J", .output = "a\\n\\r\\t\\x1b[2J", .columns = 14 },
        .{ .input = "\x00\x7f\u{85}", .output = "\\x00\\x7f\\x85", .columns = 12 },
        .{ .input = "a\u{202e}b\u{200d}", .output = "a\\u{202e}b\\u{200d}", .columns = 18 },
        .{ .input = "\u{2028}\u{2029}", .output = "\\u{2028}\\u{2029}", .columns = 16 },
        .{ .input = "x\u{fe0f}", .output = "x\\u{fe0f}", .columns = 9 },
        .{ .input = "\u{378}", .output = "\\u{378}", .columns = 7 },
        .{ .input = "\xff\xc0\xaf\xe2\x82", .output = "\\xff\\xc0\\xaf\\xe2\\x82", .columns = 20 },
        .{ .input = "\xed\xa0\x80", .output = "\\xed\\xa0\\x80", .columns = 12 },
        .{ .input = "\xf4\x90\x80\x80", .output = "\\xf4\\x90\\x80\\x80", .columns = 16 },
    };
    for (cases) |case| {
        var bytes: [256]u8 = undefined;
        var writer = std.Io.Writer.fixed(&bytes);
        try term.writeText(&writer, case.input);
        try std.testing.expectEqualStrings(case.output, writer.buffered());
        try std.testing.expectEqual(case.columns, try term.measure(case.input));
        try std.testing.expectEqual(case.columns, try term.measure(writer.buffered()));
    }
    try std.testing.expectEqualStrings("16.0.0", term.unicode_version);
}

test "alignment pads measured columns rather than UTF-8 bytes" {
    const cases = [_]struct { alignment: term.Alignment, output: []const u8 }{
        .{ .alignment = .left, .output = "日   " },
        .{ .alignment = .right, .output = "   日" },
        .{ .alignment = .center, .output = " 日  " },
    };
    for (cases) |case| {
        var bytes: [64]u8 = undefined;
        var writer = std.Io.Writer.fixed(&bytes);
        try term.writeAligned(&writer, .{ .text = "日" }, 5, case.alignment, .plain);
        try std.testing.expectEqualStrings(case.output, writer.buffered());
    }
    var bytes: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try std.testing.expectError(error.DoesNotFit, term.writeAligned(&writer, .{ .text = "日" }, 1, .left, .plain));
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
}

test "explicit scoped styles never interpret raw escape sequences" {
    var bytes: [128]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    const cell: term.Cell = .{ .text = "ok\x1b[31m", .tone = .success };
    try term.writeCell(&writer, cell, .plain);
    try std.testing.expectEqualStrings("ok\\x1b[31m", writer.buffered());
    writer = .fixed(&bytes);
    try term.writeCell(&writer, cell, .ansi);
    try std.testing.expectEqualStrings("\x1b[32mok\\x1b[31m\x1b[0m", writer.buffered());
    try std.testing.expectEqual(cli.Style.ansi, term.autoStyle(true, null, "xterm"));
    try std.testing.expectEqual(cli.Style.plain, term.autoStyle(true, "1", "xterm"));
    try std.testing.expectEqual(cli.Style.plain, term.autoStyle(false, null, "xterm"));
}

const columns = [_]term.Column{
    .{ .heading = .{ .text = "Job", .tone = .bold } },
    .{ .heading = .{ .text = "State", .tone = .bold } },
    .{ .heading = .{ .text = "PID", .tone = .bold }, .alignment = .right },
};

const rows: []const []const term.Cell = &.{
    &.{ .{ .text = "home" }, .{ .text = "ready", .tone = .success }, .{ .text = "12345" } },
    &.{ .{ .text = "日本語" }, .{ .text = "idle", .tone = .muted }, .{ .text = "7" } },
    &.{ .{ .text = "e\u{301}" }, .{ .text = "stopped", .tone = .failure }, .{ .text = "42" } },
};

test "table has stable left and right columns and no trailing layout padding" {
    var bytes: [512]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try term.writeTable(&writer, &columns, rows, .{ .columns = 22 });
    const expected =
        \\Job     State      PID
        \\home    ready    12345
        \\日本語  idle         7
        \\é       stopped     42
        \\
    ;
    try std.testing.expectEqualStrings(expected, writer.buffered());
    var lines = std.mem.splitScalar(u8, writer.buffered(), '\n');
    for (0..4) |_| {
        try std.testing.expectEqual(@as(usize, 22), try term.measure(lines.next().?));
    }
    writer = .fixed(&bytes);
    try term.writeTable(&writer, &columns, &.{}, .{});
    try std.testing.expectEqualStrings("Job  State  PID\n", writer.buffered());
}

test "table invalid shape and over-budget input refuse before writing" {
    var bytes: [512]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try std.testing.expectError(error.DoesNotFit, term.writeTable(&writer, &columns, rows, .{ .columns = 21 }));
    try std.testing.expectError(error.InvalidShape, term.writeTable(&writer, &columns, &.{&.{.{ .text = "x" }}}, .{}));
    try std.testing.expectError(error.InvalidShape, term.writeTable(&writer, &.{}, &.{}, .{}));
    const too_many: [33]term.Column = @splat(.{ .heading = .{ .text = "X" } });
    try std.testing.expectError(error.TooManyColumns, term.writeTable(&writer, &too_many, &.{}, .{}));
    try std.testing.expectError(error.WidthOverflow, term.writeTable(&writer, &columns, rows, .{ .gap = std.math.maxInt(usize) }));
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
}

test "key-value records align after the widest safe key" {
    const fields: []const term.Field = &.{
        .{ .key = .{ .text = "Node", .tone = .accent }, .value = .{ .text = "home" } },
        .{ .key = .{ .text = "Status" }, .value = .{ .text = "ready", .tone = .success } },
        .{ .key = .{ .text = "日" }, .value = .{ .text = "\n" } },
    };
    var bytes: [256]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try term.writeFields(&writer, fields, .{ .columns = 14, .gap = 2 });
    try std.testing.expectEqualStrings("Node:    home\nStatus:  ready\n日:      \\n\n", writer.buffered());
    writer = .fixed(&bytes);
    try std.testing.expectError(error.DoesNotFit, term.writeFields(&writer, fields, .{ .columns = 13 }));
    try std.testing.expectError(error.InvalidShape, term.writeFields(&writer, &.{.{ .key = .{ .text = "" }, .value = .{ .text = "x" } }}, .{}));
    try term.writeFields(&writer, &.{}, .{});
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
}

const tree: term.Node = .{
    .label = .{ .text = "Fleet" },
    .children = &.{
        .{ .label = .{ .text = "home" }, .children = &.{
            .{ .label = .{ .text = "wayspot" } },
            .{ .label = .{ .text = "snowman" } },
        } },
        .{ .label = .{ .text = "kitten" }, .children = &.{
            .{ .label = .{ .text = "probe\n" } },
        } },
    },
};

test "tree preserves sibling continuation and escaped labels" {
    const ascii =
        \\Fleet
        \\|-- home
        \\|   |-- wayspot
        \\|   `-- snowman
        \\`-- kitten
        \\    `-- probe\n
        \\
    ;
    const unicode =
        \\Fleet
        \\├── home
        \\│   ├── wayspot
        \\│   └── snowman
        \\└── kitten
        \\    └── probe\n
        \\
    ;
    var bytes: [512]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try term.writeTree(&writer, tree, .{ .columns = 15 });
    try std.testing.expectEqualStrings(ascii, writer.buffered());
    writer = .fixed(&bytes);
    try term.writeTree(&writer, tree, .{ .columns = 15, .glyphs = .unicode });
    try std.testing.expectEqualStrings(unicode, writer.buffered());
    writer = .fixed(&bytes);
    try std.testing.expectError(error.DoesNotFit, term.writeTree(&writer, tree, .{ .columns = 14 }));
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
}

test "tree bounds depth even with a cyclic caller-owned structure" {
    var nodes: [33]term.Node = undefined;
    nodes[nodes.len - 1] = .{ .label = .{ .text = "x" } };
    var i: usize = nodes.len - 1;
    while (i != 0) {
        i -= 1;
        nodes[i] = .{ .label = .{ .text = "x" }, .children = nodes[i + 1 .. i + 2] };
    }
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try term.writeTree(&writer, nodes[1], .{});
    try std.testing.expect(writer.buffered().len > 0);
    writer = .fixed(&bytes);
    try std.testing.expectError(error.TooDeep, term.writeTree(&writer, nodes[0], .{}));
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    var cyclic: [1]term.Node = undefined;
    cyclic[0] = .{ .label = .{ .text = "cycle" }, .children = &cyclic };
    try std.testing.expectError(error.TooDeep, term.writeTree(&writer, cyclic[0], .{}));
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
}

test "human writer failures propagate instead of silently dropping output" {
    var writer: std.Io.Writer = .failing;
    try std.testing.expectError(error.WriteFailed, term.writeText(&writer, "text"));
    try std.testing.expectError(error.WriteFailed, term.writeCell(&writer, .{ .text = "x", .tone = .accent }, .ansi));
    try std.testing.expectError(error.WriteFailed, term.writeTable(&writer, &columns, rows, .{}));
    try std.testing.expectError(error.WriteFailed, term.writeFields(&writer, &.{.{ .key = .{ .text = "x" }, .value = .{ .text = "y" } }}, .{}));
    try std.testing.expectError(error.WriteFailed, term.writeTree(&writer, tree, .{}));
}
