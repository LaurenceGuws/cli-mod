//! Non-installed synthetic executable for real shell argument and result transport.
const std = @import("std");
const cli = @import("cli");
const fixture = @import("fixture.zig");
const G = fixture.G;

const Item = struct { value: []const u8, description: []const u8 };

/// Emits only fixture JSON, never executes the parsed product action.
pub fn main(init: std.process.Init) !void {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    if (argv.len < 3) return error.InvalidFixtureInvocation;
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const writer = &stdout.interface;
    var bindings: [32]cli.Binding = undefined;
    if (std.mem.eql(u8, argv[1], "complete")) {
        var candidates: [32]cli.Candidate = undefined;
        const analysis = G.complete(
            &fixture.root,
            argv[2 .. argv.len - 1],
            argv[argv.len - 1],
            &bindings,
            &candidates,
            .{},
        );
        const suggestions = switch (analysis) {
            .failure => return error.InvalidFixturePrefix,
            .suggestions => |value| value,
        };
        for (suggestions.candidates) |candidate| {
            var bytes: [1024]u8 = undefined;
            var token = std.Io.Writer.fixed(&bytes);
            try candidate.writeValue(&token);
            try emit(writer, .{ .value = token.buffered(), .description = candidate.description });
        }
        if (suggestions.value) |request| {
            const values: []const []const u8 = switch (request.source) {
                .argument => |arg| if (arg.kind == .text)
                    &.{ "Alpha Editor", "Alpha's \"Editor\"", "Alpha $(printf inert)", "Alpha;*", "Alpha 日本語" }
                else
                    &.{ "-42", "42" },
                .option => |opt| if (std.mem.eql(u8, opt.name, "agent"))
                    &.{ "operator one", "operator's \"desk\"" }
                else
                    &.{ "-42", "42" },
            };
            for (values) |value| {
                if (!std.mem.startsWith(u8, value, request.prefix) or !request.accepts(suggestions.scope, value)) continue;
                var bytes: [1024]u8 = undefined;
                var token = std.Io.Writer.fixed(&bytes);
                try request.writeReplacement(suggestions.scope, value, &token);
                try emit(writer, .{ .value = token.buffered(), .description = "Synthetic dynamic candidate" });
            }
        }
    } else if (std.mem.eql(u8, argv[1], "run")) {
        const invocation = switch (G.parse(&fixture.root, argv[2..], &bindings, .{})) {
            .invoke => |value| value,
            else => return error.InvalidFixtureInvocation,
        };
        if (invocation.action != .launch) return error.InvalidFixtureInvocation;
        try std.json.Stringify.value(invocation.forwarded, .{}, writer);
        try writer.writeByte('\n');
    } else return error.InvalidFixtureInvocation;
    try writer.flush();
}

fn emit(writer: *std.Io.Writer, item: Item) !void {
    try std.json.Stringify.value(item, .{}, writer);
    try writer.writeByte('\n');
}
