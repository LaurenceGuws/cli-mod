//! Exercises the public package boundary with a small desktop-like command tree.
const std = @import("std");
const cli = @import("cli");

const Action = enum { picker, app, status, focus, capture, launch };
const G = cli.Grammar(Action);
const root: G.Command = .{
    .name = "desk",
    .description = "Desktop control",
    .action = .picker,
    .arguments = &.{.{ .name = "APP", .description = "Application name", .min = 0, .max = 4 }},
    .options = &.{.{ .name = "socket", .short = 's', .description = "Endpoint", .kind = .text, .inherited = true }},
    .children = &.{
        .{ .name = "apps", .description = "Open an application", .action = .app, .arguments = &.{
            .{ .name = "APP", .description = "Application name", .max = 4 },
        } },
        .{ .name = "window", .aliases = &.{"win"}, .description = "Window commands", .children = &.{
            .{ .name = "status", .description = "Inspect windows", .action = .status },
            .{ .name = "focus", .description = "Focus a window", .action = .focus, .arguments = &.{
                .{ .name = "ID", .description = "Window ID", .kind = .unsigned },
            }, .options = &.{
                .{ .name = "agent", .short = 'a', .description = "Agent name", .kind = .text, .required = true },
                .{ .name = "warp", .description = "Warp pointer" },
                .{ .name = "x", .description = "Signed coordinate", .kind = .signed },
            } },
        } },
        .{ .name = "capture", .description = "Capture a region", .action = .capture, .arguments = &.{
            .{ .name = "X", .description = "Signed coordinate", .kind = .signed },
        } },
        .{ .name = "launch", .description = "Forward exact application arguments", .action = .launch, .forward = true },
    },
};

fn parse(argv: []const []const u8, scratch: []cli.Binding) G.Result {
    return G.parse(&root, argv, scratch, .{});
}

fn expectFailure(argv: []const []const u8, code: cli.Code, index: ?usize, subject: ?[]const u8) !void {
    var scratch: [16]cli.Binding = undefined;
    const result = parse(argv, &scratch);
    try std.testing.expect(result == .failure);
    try std.testing.expectEqual(code, result.failure.code);
    try std.testing.expectEqual(index, result.failure.index);
    if (subject) |name| {
        try std.testing.expectEqualStrings(name, result.failure.subject.?);
    } else {
        try std.testing.expect(result.failure.subject == null);
    }
}

test "nested aliases and inherited options resolve to the same typed action" {
    var scratch: [8]cli.Binding = undefined;
    const parsed = parse(&.{
        "-s", "/socket", "win", "focus", "42", "--warp", "--x", "-12", "-a", "operator",
    }, &scratch);
    try std.testing.expect(parsed == .invoke);
    const call = parsed.invoke;
    try std.testing.expectEqual(Action.focus, call.action);
    try std.testing.expectEqual(@as(usize, 3), call.scope.len);
    try std.testing.expectEqualStrings("window", call.scope.path()[1].name);
    try std.testing.expectEqualStrings("/socket", call.option("socket").?.text);
    try std.testing.expectEqualStrings("operator", call.option("agent").?.text);
    try std.testing.expectEqual(@as(i64, -12), call.option("x").?.signed);
    try std.testing.expect(call.option("warp").? == .flag);
    try std.testing.expectEqual(@as(u64, 42), call.argument(0).?.unsigned);
    try std.testing.expect(call.argument(1) == null);
    try std.testing.expect(call.option("unknown") == null);
}

test "default action and literal arguments preserve product routing" {
    var scratch: [4]cli.Binding = undefined;
    try std.testing.expectEqual(Action.picker, parse(&.{}, &scratch).invoke.action);
    const default = parse(&.{ "Alpha", "Editor" }, &scratch).invoke;
    try std.testing.expectEqual(Action.picker, default.action);
    try std.testing.expectEqualStrings("Editor", default.argument(1).?.text);
    const literal = parse(&.{ "--", "window", "--help", "" }, &scratch).invoke;
    try std.testing.expectEqual(Action.picker, literal.action);
    try std.testing.expectEqualStrings("window", literal.argument(0).?.text);
    try std.testing.expectEqualStrings("--help", literal.argument(1).?.text);
    try std.testing.expectEqualStrings("", literal.argument(2).?.text);
    const app = parse(&.{ "apps", "--", "-literal" }, &scratch).invoke;
    try std.testing.expectEqual(Action.app, app.action);
    try std.testing.expectEqualStrings("-literal", app.argument(0).?.text);
}

test "forwarded arguments borrow the exact tail without interpretation" {
    var scratch: [1]cli.Binding = undefined;
    const argv: []const []const u8 = &.{
        "launch", "--", "/bin/demo", "--help", "", "-x", "--", "white space",
    };
    const call = parse(argv, &scratch).invoke;
    try std.testing.expectEqual(Action.launch, call.action);
    try std.testing.expectEqual(@as(usize, 0), call.bindings.len);
    try std.testing.expectEqual(@as(usize, 6), call.forwarded.len);
    try std.testing.expectEqual(argv[2..].ptr, call.forwarded.ptr);
    for (argv[2..], call.forwarded) |expected, actual| {
        try std.testing.expectEqualStrings(expected, actual);
    }
}

test "help and version do not require scratch or required command values" {
    var scratch: [0]cli.Binding = .{};
    try std.testing.expect(parse(&.{"--version"}, &scratch) == .version);
    try std.testing.expect(parse(&.{"-V"}, &scratch) == .version);
    try std.testing.expect(parse(&.{"--help"}, &scratch) == .help);
    const prefix = parse(&.{ "help", "win", "focus" }, &scratch).help;
    const suffix = parse(&.{ "window", "focus", "--help" }, &scratch).help;
    try std.testing.expectEqual(prefix.current(), suffix.current());
    try std.testing.expectEqualStrings("focus", prefix.current().name);
    const group = parse(&.{"window"}, &scratch).help;
    try std.testing.expectEqualStrings("window", group.current().name);
}

test "syntax failures identify exact location and never publish an invocation" {
    try expectFailure(&.{ "window", "missing" }, .unknown_command, 1, null);
    try expectFailure(&.{ "window", "focus", "--wat" }, .unknown_option, 2, null);
    try expectFailure(&.{ "window", "focus", "--agent", "--warp" }, .missing_value, 2, "agent");
    try expectFailure(&.{ "window", "focus", "--agent" }, .missing_value, 2, "agent");
    try expectFailure(&.{ "window", "focus", "--warp=true" }, .unexpected_value, 2, "warp");
    try expectFailure(&.{ "window", "focus", "--warp", "--warp" }, .duplicate_option, 3, "warp");
    try expectFailure(&.{ "-s", "a", "window", "status", "--socket=b" }, .duplicate_option, 4, "socket");
    try expectFailure(&.{ "window", "focus", "not-a-number" }, .invalid_value, 2, "ID");
    try expectFailure(&.{ "window", "focus", "1", "--x", "abc" }, .invalid_value, 4, "x");
    try expectFailure(&.{ "window", "focus" }, .missing_argument, null, "ID");
    try expectFailure(&.{ "window", "focus", "1" }, .missing_option, null, "agent");
    try expectFailure(&.{ "window", "status", "extra" }, .unexpected_argument, 2, null);
    try expectFailure(&.{ "window", "--" }, .unexpected_delimiter, 1, null);
    try expectFailure(&.{ "window", "--help", "focus" }, .unexpected_argument, 2, null);
    try expectFailure(&.{ "window", "status", "--agent=x" }, .unknown_option, 2, null);
    try expectFailure(&.{ "apps", "1", "2", "3", "4", "5" }, .unexpected_argument, 5, null);
}

test "input and scratch capacities fail before an invocation is published" {
    var scratch: [1]cli.Binding = undefined;
    const args: []const []const u8 = &.{ "apps", "one", "two" };
    try std.testing.expectEqual(cli.Code.too_many_tokens, G.parse(&root, args, &scratch, .{ .tokens = 2 }).failure.code);
    const bytes = G.parse(&root, args, &scratch, .{ .bytes = 6 }).failure;
    try std.testing.expectEqual(cli.Code.too_many_bytes, bytes.code);
    try std.testing.expectEqual(@as(?usize, 1), bytes.index);
    try std.testing.expectEqual(cli.Code.storage_exhausted, parse(args, &scratch).failure.code);
    const forwarded = G.parse(&root, &.{ "launch", "--", "huge" }, &scratch, .{ .bytes = 9 });
    try std.testing.expectEqual(cli.Code.too_many_bytes, forwarded.failure.code);
}

test "signed positional and attached values remain explicit" {
    var scratch: [4]cli.Binding = undefined;
    const capture = parse(&.{ "capture", "-42" }, &scratch).invoke;
    try std.testing.expectEqual(@as(i64, -42), capture.argument(0).?.signed);
    const focus = parse(&.{ "window", "focus", "--agent=-secret", "--x=-7", "42" }, &scratch).invoke;
    try std.testing.expectEqualStrings("-secret", focus.option("agent").?.text);
    try std.testing.expectEqual(@as(i64, -7), focus.option("x").?.signed);
}

test "arbitrary argv either produces an admitted invocation or an exact diagnostic" {
    try std.testing.fuzz({}, fuzz, .{});
}

fn fuzz(_: void, smith: *std.testing.Smith) !void {
    const vocabulary = [_][]const u8{
        "window",   "win",  "focus",     "status", "apps",   "launch", "capture",
        "--socket", "-s",   "--agent",   "-a",     "--warp", "--x",    "--",
        "--help",   "help", "--version", "",       "-8",     "42",     "name",
        "--x=12",
    };
    var argv: [16][]const u8 = undefined;
    const count = smith.valueRangeAtMost(u8, 0, argv.len);
    for (argv[0..count]) |*word| {
        word.* = vocabulary[smith.valueRangeAtMost(u8, 0, vocabulary.len - 1)];
    }
    var scratch: [16]cli.Binding = undefined;
    switch (parse(argv[0..count], &scratch)) {
        .invoke => |call| {
            try std.testing.expect(call.scope.current().action == call.action);
            try std.testing.expect(call.bindings.len <= count);
            try std.testing.expect(call.forwarded.len <= count);
        },
        .failure => |failure| {
            if (failure.index) |index| try std.testing.expect(index < count);
            try std.testing.expect(failure.scope.len > 0);
        },
        .help => |scope| try std.testing.expect(scope.len > 0),
        .version => try std.testing.expectEqual(@as(usize, 1), count),
    }
}

fn wideCommands() [64]G.Command {
    @setEvalBranchQuota(200_000);
    var commands: [64]G.Command = undefined;
    for (&commands, 0..) |*command, i| {
        command.* = .{
            .name = std.fmt.comptimePrint("command{d}", .{i}),
            .description = "A leaf command",
            .action = .status,
        };
    }
    return commands;
}

test "a wide command tree compiles and resolves its final leaf" {
    const commands = comptime wideCommands();
    const wide: G.Command = .{
        .name = "wide",
        .description = "Many sibling commands",
        .children = &commands,
    };
    var scratch: [0]cli.Binding = .{};
    const result = G.parse(&wide, &.{"command63"}, &scratch, .{});
    try std.testing.expectEqual(Action.status, result.invoke.action);
    try std.testing.expectEqualStrings("command63", result.invoke.scope.current().name);
}
