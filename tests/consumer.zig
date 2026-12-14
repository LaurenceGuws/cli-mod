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
    .options = &.{.{ .name = "socket", .short = 's', .description = "Endpoint", .kind = .text, .value_name = "PATH", .inherited = true }},
    .children = &.{
        .{ .name = "apps", .description = "Open an application", .action = .app, .arguments = &.{
            .{ .name = "APP", .description = "Application name", .max = 4 },
        } },
        .{ .name = "window", .aliases = &.{"win"}, .description = "Window commands", .children = &.{
            .{ .name = "status", .description = "Inspect windows", .action = .status },
            .{ .name = "focus", .aliases = &.{"f"}, .description = "Focus a window", .action = .focus, .examples = &.{"desk window focus 42 --agent operator"}, .arguments = &.{
                .{ .name = "ID", .description = "Window ID", .kind = .unsigned },
            }, .options = &.{
                .{ .name = "agent", .short = 'a', .description = "Agent name", .kind = .text, .value_name = "NAME", .required = true },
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

test "automatic color policy uses explicit facts and rejects real nonterminal files" {
    const expect = std.testing.expectEqual;
    try expect(cli.Style.plain, cli.autoStyle(false, null, "xterm-256color"));
    try expect(cli.Style.plain, cli.autoStyle(true, "1", "xterm-256color"));
    try expect(cli.Style.plain, cli.autoStyle(true, null, null));
    try expect(cli.Style.plain, cli.autoStyle(true, null, ""));
    try expect(cli.Style.plain, cli.autoStyle(true, null, "dumb"));
    try expect(cli.Style.ansi, cli.autoStyle(true, null, "xterm-256color"));
    try expect(cli.Style.ansi, cli.autoStyle(true, "", "xterm-256color"));

    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const file = try temporary.dir.createFile(io, "output", .{});
    defer file.close(io);
    var environ = std.process.Environ.Map.init(std.testing.allocator);
    defer environ.deinit();
    try environ.put("TERM", "xterm-256color");
    try expect(cli.Style.plain, try cli.fileStyle(file, io, &environ));
}

test "canonical leaf help is byte exact and uses inherited and required declarations" {
    var scratch: [0]cli.Binding = .{};
    const scope = parse(&.{ "help", "win", "f" }, &scratch).help;
    var bytes: [4096]u8 = undefined;
    var out = std.Io.Writer.fixed(&bytes);
    try G.writeHelp(scope, &out, .plain);
    try std.testing.expectEqualStrings(leaf_help, out.buffered());

    var second: [4096]u8 = undefined;
    out = .fixed(&second);
    try G.writeHelp(parse(&.{ "window", "focus", "--help" }, &scratch).help, &out, .plain);
    try std.testing.expectEqualStrings(leaf_help, out.buffered());
}

test "root and group help distinguish direct actions from subcommands" {
    var scratch: [0]cli.Binding = .{};
    var bytes: [4096]u8 = undefined;
    var out = std.Io.Writer.fixed(&bytes);
    try G.writeHelp(parse(&.{"--help"}, &scratch).help, &out, .plain);
    try std.testing.expectEqualStrings(root_help, out.buffered());

    out = .fixed(&bytes);
    try G.writeHelp(parse(&.{"win"}, &scratch).help, &out, .plain);
    try std.testing.expectEqualStrings(group_help, out.buffered());

    out = .fixed(&bytes);
    try G.writeHelp(parse(&.{ "launch", "--help" }, &scratch).help, &out, .plain);
    try std.testing.expectEqualStrings(launch_help, out.buffered());
}

test "long labels wrap their description and Unicode prose remains intact" {
    const long: G.Command = .{
        .name = "demo",
        .description = "Résumé",
        .action = .status,
        .arguments = &.{.{ .name = "OPTIONAL", .description = "Optional value", .min = 0 }},
        .options = &.{.{
            .name = "an-extraordinarily-long-option-name",
            .description = "説明",
            .kind = .unsigned,
        }},
    };
    var scratch: [0]cli.Binding = .{};
    const scope = G.parse(&long, &.{"--help"}, &scratch, .{}).help;
    var bytes: [1024]u8 = undefined;
    var out = std.Io.Writer.fixed(&bytes);
    try G.writeHelp(scope, &out, .plain);
    try std.testing.expectEqualStrings(long_help, out.buffered());
}

test "ANSI styling preserves exact plain content and label alignment" {
    var scratch: [0]cli.Binding = .{};
    var colored: [4096]u8 = undefined;
    var out = std.Io.Writer.fixed(&colored);
    try G.writeHelp(parse(&.{ "help", "window", "focus" }, &scratch).help, &out, .ansi);
    const text = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, text, "\x1b[1mUsage:\x1b[0m") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "\x1b[36mdesk window focus\x1b[0m") != null);
    var stripped: [4096]u8 = undefined;
    const len = try removeStyle(text, &stripped);
    try std.testing.expectEqualStrings(leaf_help, stripped[0..len]);
}

fn removeStyle(text: []const u8, output: []u8) !usize {
    const codes = [_][]const u8{ "\x1b[0m", "\x1b[1m", "\x1b[36m", "\x1b[1;31m" };
    var at: usize = 0;
    var used: usize = 0;
    while (at < text.len) {
        if (text[at] == 0x1b) {
            for (codes) |code| {
                if (std.mem.startsWith(u8, text[at..], code)) {
                    at += code.len;
                    break;
                }
            } else return error.UnexpectedStyle;
        } else {
            if (used == output.len) return error.OutputTooSmall;
            output[used] = text[at];
            used += 1;
            at += 1;
        }
    }
    return used;
}

test "diagnostics use canonical scope and never echo untrusted argv bytes" {
    const cases = [_]struct { argv: []const []const u8, expected: []const u8 }{
        .{ .argv = &.{ "win", "f", "--agent" }, .expected = "error: missing value for option --agent (argv[2])\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "f", "--x=private-secret" }, .expected = "error: invalid value for x (argv[2])\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "f", "--\x1b[2Jprivate-secret" }, .expected = "error: unknown option (argv[2])\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "f", "42" }, .expected = "error: missing required option --agent\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "f" }, .expected = "error: missing required argument ID\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "private-secret" }, .expected = "error: unknown command (argv[1])\n  See: desk window --help\n" },
        .{ .argv = &.{ "win", "f", "--warp", "--warp" }, .expected = "error: duplicate option --warp (argv[3])\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "f", "--warp=private-secret" }, .expected = "error: unexpected value for option --warp (argv[2])\n  See: desk window focus --help\n" },
        .{ .argv = &.{ "win", "--" }, .expected = "error: unexpected delimiter (argv[1])\n  See: desk window --help\n" },
        .{ .argv = &.{ "win", "status", "private-secret" }, .expected = "error: unexpected argument (argv[2])\n  See: desk window status --help\n" },
    };
    var scratch: [8]cli.Binding = undefined;
    for (cases) |case| {
        const failure = parse(case.argv, &scratch).failure;
        var bytes: [512]u8 = undefined;
        var out = std.Io.Writer.fixed(&bytes);
        try G.writeDiagnostic(failure, &out, .plain);
        try std.testing.expectEqualStrings(case.expected, out.buffered());
        out = .fixed(&bytes);
        try G.writeDiagnostic(failure, &out, .ansi);
        var stripped: [512]u8 = undefined;
        const len = try removeStyle(out.buffered(), &stripped);
        try std.testing.expectEqualStrings(case.expected, stripped[0..len]);
    }
}

test "capacity diagnostics are honest and writer failures propagate" {
    var scratch: [0]cli.Binding = .{};
    const cases = [_]struct { result: G.Result, expected: []const u8 }{
        .{ .result = G.parse(&root, &.{"window"}, &scratch, .{ .tokens = 0 }), .expected = "error: too many arguments\n" },
        .{ .result = G.parse(&root, &.{"window"}, &scratch, .{ .bytes = 0 }), .expected = "error: argument byte budget exceeded (argv[0])\n" },
        .{ .result = parse(&.{"value"}, &scratch), .expected = "error: caller-provided binding storage exhausted (argv[0])\n" },
    };
    for (cases) |case| {
        var bytes: [256]u8 = undefined;
        var out = std.Io.Writer.fixed(&bytes);
        try G.writeDiagnostic(case.result.failure, &out, .plain);
        try std.testing.expectEqualStrings(case.expected, out.buffered());
    }
    const scope = parse(&.{"--help"}, &scratch).help;
    var failing: std.Io.Writer = .failing;
    try std.testing.expectError(error.WriteFailed, G.writeHelp(scope, &failing, .plain));
    try std.testing.expectError(error.WriteFailed, G.writeDiagnostic(cases[0].result.failure, &failing, .ansi));
    var tiny: [3]u8 = undefined;
    var out = std.Io.Writer.fixed(&tiny);
    try std.testing.expectError(error.WriteFailed, G.writeHelp(scope, &out, .plain));
}

const leaf_help =
    \\Focus a window
    \\Aliases: f
    \\
    \\Usage:
    \\  desk window focus --agent NAME [OPTIONS] ID
    \\
    \\Arguments:
    \\  ID                        Window ID; unsigned integer
    \\
    \\Options:
    \\  -s, --socket PATH         Endpoint; inherited
    \\  -a, --agent NAME          Agent name; required
    \\  --warp                    Warp pointer
    \\  --x INT                   Signed coordinate
    \\  -h, --help                Show this help
    \\
    \\Examples:
    \\  desk window focus 42 --agent operator
    \\
    \\Use -- before literal positional arguments that begin with a dash.
    \\
;

const root_help =
    \\Desktop control
    \\
    \\Usage:
    \\  desk [OPTIONS] [APP...]
    \\  desk [OPTIONS] <COMMAND>
    \\
    \\Commands:
    \\  apps                      Open an application
    \\  window, win               Window commands
    \\  capture                   Capture a region
    \\  launch                    Forward exact application arguments
    \\
    \\Arguments:
    \\  APP                       Application name; 0 to 4 values
    \\
    \\Options:
    \\  -s, --socket PATH         Endpoint
    \\  -h, --help                Show this help
    \\  -V, --version             Show the version
    \\
    \\Use desk help COMMAND for command-specific help.
    \\
    \\Use -- before literal positional arguments that begin with a dash.
    \\Use -- to bypass subcommand matching.
    \\
;

const group_help =
    \\Window commands
    \\Aliases: win
    \\
    \\Usage:
    \\  desk window [OPTIONS] <COMMAND>
    \\
    \\Commands:
    \\  status                    Inspect windows
    \\  focus, f                  Focus a window
    \\
    \\Options:
    \\  -s, --socket PATH         Endpoint; inherited
    \\  -h, --help                Show this help
    \\
    \\Use desk help window COMMAND for command-specific help.
    \\
;

const launch_help =
    \\Forward exact application arguments
    \\
    \\Usage:
    \\  desk launch [OPTIONS] [-- ARGV...]
    \\
    \\Options:
    \\  -s, --socket PATH         Endpoint; inherited
    \\  -h, --help                Show this help
    \\
    \\Arguments after -- are forwarded unchanged.
    \\
;

const long_help =
    \\Résumé
    \\
    \\Usage:
    \\  demo [OPTIONS] [OPTIONAL]
    \\
    \\Arguments:
    \\  OPTIONAL                  Optional value; optional
    \\
    \\Options:
    \\  --an-extraordinarily-long-option-name UINT
    \\                            説明
    \\  -h, --help                Show this help
    \\  -V, --version             Show the version
    \\
    \\Use -- before literal positional arguments that begin with a dash.
    \\
;
