//! A non-installed consumer using only terminal presentation, not CLI parsing.
const std = @import("std");
const term = @import("cli").terminal;

/// Demonstrate actual human output and selected-stream style detection.
pub fn main(init: std.process.Init) !void {
    const file = std.Io.File.stdout();
    const style = try term.fileStyle(file, init.io, init.environ_map);
    var bytes: [4096]u8 = undefined;
    var stream = file.writer(init.io, &bytes);
    const writer = &stream.interface;
    const options: term.Options = .{ .style = style, .columns = 40, .glyphs = .unicode };
    try term.writeTable(writer, &.{
        .{ .heading = .{ .text = "Job", .tone = .bold } },
        .{ .heading = .{ .text = "State", .tone = .bold } },
        .{ .heading = .{ .text = "PID", .tone = .bold }, .alignment = .right },
    }, &.{
        &.{ .{ .text = "home" }, .{ .text = "ready", .tone = .success }, .{ .text = "12345" } },
        &.{ .{ .text = "日本語" }, .{ .text = "idle", .tone = .muted }, .{ .text = "7" } },
        &.{ .{ .text = "e\u{301}" }, .{ .text = "stopped", .tone = .failure }, .{ .text = "42" } },
    }, options);
    try writer.writeByte('\n');
    try term.writeFields(writer, &.{
        .{ .key = .{ .text = "Node", .tone = .accent }, .value = .{ .text = "home" } },
        .{ .key = .{ .text = "Status", .tone = .accent }, .value = .{ .text = "ready", .tone = .success } },
        .{ .key = .{ .text = "Message", .tone = .accent }, .value = .{ .text = "hello\x1b[2J\n" } },
    }, options);
    try writer.writeByte('\n');
    try term.writeTree(writer, .{
        .label = .{ .text = "Fleet", .tone = .bold },
        .children = &.{
            .{ .label = .{ .text = "home" }, .children = &.{
                .{ .label = .{ .text = "wayspot" } },
                .{ .label = .{ .text = "snowman" } },
            } },
            .{ .label = .{ .text = "kitten" } },
        },
    }, options);
    try writer.flush();
}
