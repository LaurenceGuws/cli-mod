//! Exercises the public package boundary with a small desktop-like command tree.
const std = @import("std");
const cli = @import("cli");

const fixture = @import("fixture.zig");
const Action = fixture.Action;
const G = fixture.G;
const root = fixture.root;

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

test "a non-digit inside an attached coordinate identifies the exact option and scope" {
    var scratch: [3]cli.Binding = undefined;
    var option = "--x=-1?2".*;
    for (1..256) |byte| {
        if (byte >= '0' and byte <= '9') continue;
        option["--x=-1".len] = @intCast(byte);
        const result = parse(&.{ "win", "f", "42", "--agent=operator", &option }, &scratch);
        try std.testing.expect(result == .failure);
        const failure = result.failure;
        try std.testing.expectEqual(cli.Code.invalid_value, failure.code);
        try std.testing.expectEqual(@as(?usize, 4), failure.index);
        try std.testing.expectEqualStrings("x", failure.subject orelse return error.MissingSubject);
        const path = failure.scope.path();
        try std.testing.expectEqual(@as(usize, 3), path.len);
        try std.testing.expectEqualStrings("desk", path[0].name);
        try std.testing.expectEqualStrings("window", path[1].name);
        try std.testing.expectEqualStrings("focus", path[2].name);
    }
}

test "argv sampled from a fixed vocabulary preserves routing and result bounds" {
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
    \\  launch                    Forward exact application arguments; excludes inherited --socket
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
    \\  desk launch [-- ARGV...]
    \\
    \\Options:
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

fn complete(
    argv: []const []const u8,
    prefix: []const u8,
    scratch: []cli.Binding,
    candidates: []cli.Candidate,
) G.CompletionResult {
    return G.complete(&root, argv, prefix, scratch, candidates, .{});
}

fn expectCandidates(result: G.Completion, expected: []const []const u8) !void {
    try std.testing.expectEqual(expected.len, result.candidates.len);
    for (result.candidates, expected) |candidate, word| {
        var bytes: [128]u8 = undefined;
        var writer = std.Io.Writer.fixed(&bytes);
        try candidate.writeValue(&writer);
        try std.testing.expectEqualStrings(word, writer.buffered());
        try std.testing.expectEqual(word.len, candidate.byteLen());
        try std.testing.expect(candidate.description.len != 0);
    }
}

test "completion resolves root and nested aliases without executing an action" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const first = complete(&.{}, "wi", &scratch, &candidates).suggestions;
    try expectCandidates(first, &.{ "window", "win" });
    try std.testing.expectEqualStrings("APP", first.value.?.source.argument.name);
    try std.testing.expect(!first.value.?.accepts(first.scope, "window"));
    try std.testing.expect(!first.value.?.accepts(first.scope, "help"));
    try std.testing.expect(first.value.?.accepts(first.scope, "Window Editor"));
    const group = complete(&.{"win"}, "f", &scratch, &candidates).suggestions;
    try expectCandidates(group, &.{ "focus", "f" });
    try std.testing.expectEqualStrings("window", group.scope.current().name);
    try std.testing.expect(group.value == null);
    const help = complete(&.{ "help", "win" }, "", &scratch, &candidates).suggestions;
    try expectCandidates(help, &.{ "status", "focus", "f" });
    try std.testing.expect(help.value == null);
}

test "completion offers only unused options visible in the resolved scope" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const first = complete(&.{ "win", "f" }, "--", &scratch, &candidates).suggestions;
    try expectCandidates(first, &.{ "--socket", "--agent", "--warp", "--x", "--help", "--" });
    const after = complete(&.{ "-s", "endpoint", "win", "f", "--agent=operator", "42", "--warp" }, "-", &scratch, &candidates).suggestions;
    try expectCandidates(after, &.{ "--x", "--help", "-h" });
    try std.testing.expectEqual(@as(usize, 4), after.bindings.len);
    try std.testing.expect(after.value == null);
    const group = complete(&.{"win"}, "-", &scratch, &candidates).suggestions;
    try expectCandidates(group, &.{ "--socket", "-s", "--help", "-h" });
    const root_version = complete(&.{}, "--v", &scratch, &candidates).suggestions;
    try expectCandidates(root_version, &.{"--version"});
    try std.testing.expect(complete(&.{"win"}, "--v", &scratch, &candidates).suggestions.candidates.len == 0);
}

test "dynamic option requests distinguish attached and separate values" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const separate = complete(&.{ "win", "f", "-a" }, "op", &scratch, &candidates).suggestions;
    try std.testing.expectEqual(@as(usize, 0), separate.candidates.len);
    try std.testing.expectEqualStrings("agent", separate.value.?.source.option.name);
    try std.testing.expectEqualStrings("op", separate.value.?.prefix);
    try std.testing.expectEqualStrings("", separate.value.?.attachment);
    try std.testing.expect(!separate.value.?.accepts(separate.scope, "--warp"));
    try std.testing.expect(separate.value.?.accepts(separate.scope, "operator name"));

    const attached = complete(&.{ "win", "f" }, "--agent=op", &scratch, &candidates).suggestions;
    try std.testing.expectEqualStrings("--agent=", attached.value.?.attachment);
    try std.testing.expectEqualStrings("op", attached.value.?.prefix);
    try std.testing.expect(attached.value.?.accepts(attached.scope, "-operator"));
    try std.testing.expect(!attached.value.?.accepts(attached.scope, "bad\x00value"));
    var bytes: [128]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try attached.value.?.writeReplacement(attached.scope, "operator name", &writer);
    try std.testing.expectEqualStrings("--agent=operator name", writer.buffered());

    const signed = complete(&.{ "win", "f" }, "--x=-", &scratch, &candidates).suggestions;
    try std.testing.expectEqualStrings("--x=", signed.value.?.attachment);
    try std.testing.expectEqualStrings("-", signed.value.?.prefix);
    try std.testing.expect(signed.value.?.accepts(signed.scope, "-42"));
    try std.testing.expect(!signed.value.?.accepts(signed.scope, "42x"));
    writer = .fixed(&bytes);
    try std.testing.expectError(error.InvalidCandidate, signed.value.?.writeReplacement(signed.scope, "42x", &writer));
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    try std.testing.expect(complete(&.{ "win", "f" }, "--warp=", &scratch, &candidates).suggestions.value == null);
    try std.testing.expect(complete(&.{ "win", "f", "--agent=op" }, "--agent=", &scratch, &candidates).suggestions.value == null);
}

test "dynamic positional requests preserve prior values and literal mode" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const apps = complete(&.{ "apps", "Alpha" }, "Ed", &scratch, &candidates).suggestions;
    try std.testing.expectEqualStrings("APP", apps.value.?.source.argument.name);
    try std.testing.expectEqualStrings("Ed", apps.value.?.prefix);
    try std.testing.expectEqualStrings("Alpha", apps.bindings[0].value.text);
    try std.testing.expect(apps.value.?.accepts(apps.scope, "Editor with spaces"));
    // Matching can be fuzzy: validity is not a second prefix filter.
    try std.testing.expect(apps.value.?.accepts(apps.scope, "Ghostty"));
    try std.testing.expect(!apps.value.?.accepts(apps.scope, "--help"));
    const literal = complete(&.{"--"}, "-", &scratch, &candidates).suggestions;
    try std.testing.expect(literal.value.?.literal);
    try std.testing.expectEqual(@as(usize, 0), literal.candidates.len);
    try std.testing.expect(literal.value.?.accepts(literal.scope, "--help"));
    try std.testing.expect(literal.value.?.accepts(literal.scope, "window"));
    const signed = complete(&.{"capture"}, "-", &scratch, &candidates).suggestions;
    try std.testing.expect(signed.value.?.accepts(signed.scope, "-17"));
    try std.testing.expect(!signed.value.?.accepts(signed.scope, "unsigned text"));
    const after_root_option = complete(&.{ "-s", "endpoint" }, "he", &scratch, &candidates).suggestions;
    try std.testing.expect(after_root_option.value.?.accepts(after_root_option.scope, "help"));
    const full = complete(&.{ "apps", "a", "b", "c", "d" }, "", &scratch, &candidates).suggestions;
    try std.testing.expect(full.value == null);
}

test "completion stops interpreting after forwarding or terminal help and version" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const forwarded = complete(&.{ "launch", "--", "/bin/demo", "--help", "" }, "--s", &scratch, &candidates).suggestions;
    try std.testing.expectEqual(@as(usize, 3), forwarded.forwarded.?.len);
    try std.testing.expectEqualStrings("--help", forwarded.forwarded.?[1]);
    try std.testing.expectEqualStrings("", forwarded.forwarded.?[2]);
    try std.testing.expectEqual(@as(usize, 0), forwarded.candidates.len);
    try std.testing.expect(forwarded.value == null);
    const empty_tail = complete(&.{ "launch", "--" }, "", &scratch, &candidates).suggestions;
    try std.testing.expect(empty_tail.forwarded != null);
    try std.testing.expectEqual(@as(usize, 0), empty_tail.forwarded.?.len);
    for ([_][]const []const u8{ &.{"--version"}, &.{ "win", "f", "--help" } }) |argv| {
        const closed = complete(argv, "", &scratch, &candidates).suggestions;
        try std.testing.expectEqual(@as(usize, 0), closed.candidates.len);
        try std.testing.expect(closed.value == null);
        try std.testing.expect(closed.forwarded == null);
    }
}

test "partial scan shares hard failures with the complete parser" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    for ([_][]const []const u8{
        &.{ "win", "missing" },
        &.{ "win", "f", "--warp", "--warp" },
        &.{ "win", "f", "--agent", "--warp" },
        &.{ "win", "f", "bad" },
        &.{ "win", "--" },
        &.{ "help", "missing" },
    }) |argv| {
        const full = parse(argv, &scratch).failure;
        const partial = complete(argv, "", &scratch, &candidates).failure;
        try std.testing.expectEqual(full.code, partial.code);
        try std.testing.expectEqual(full.index, partial.index);
        try std.testing.expectEqual(full.scope.current(), partial.scope.current());
    }
    // Only genuinely incomplete syntax becomes a completion context.
    try std.testing.expectEqual(cli.Code.missing_value, parse(&.{ "win", "f", "--agent" }, &scratch).failure.code);
    try std.testing.expect(complete(&.{ "win", "f", "--agent" }, "", &scratch, &candidates).suggestions.value != null);
}

test "completion capacity failures publish no partial list and respect replacement budgets" {
    var scratch: [4]cli.Binding = undefined;
    var candidates: [1]cli.Candidate = undefined;
    try std.testing.expectEqual(cli.Code.candidate_storage_exhausted, complete(&.{}, "wi", &scratch, &candidates).failure.code);
    try std.testing.expectEqual(cli.Code.too_many_tokens, G.complete(&root, &.{"win"}, "", &scratch, &candidates, .{ .tokens = 1 }).failure.code);
    try std.testing.expectEqual(cli.Code.too_many_bytes, G.complete(&root, &.{"win"}, "abc", &scratch, &candidates, .{ .bytes = 5 }).failure.code);
    const short = G.complete(&root, &.{}, "wi", &scratch, &candidates, .{ .bytes = 3 }).suggestions;
    try expectCandidates(short, &.{"win"});
    try std.testing.expect(!short.value.?.accepts(short.scope, "longer"));
    const attached = G.complete(&root, &.{ "win", "f" }, "--x=", &scratch, &candidates, .{ .bytes = 10 }).suggestions;
    try std.testing.expectEqual(@as(usize, 2), attached.value.?.max_bytes);
    try std.testing.expect(attached.value.?.accepts(attached.scope, "-1"));
    try std.testing.expect(!attached.value.?.accepts(attached.scope, "-12"));
    var none: [0]cli.Binding = .{};
    try std.testing.expectEqual(cli.Code.storage_exhausted, complete(&.{ "-s", "endpoint" }, "", &none, &candidates).failure.code);
    const failure = complete(&.{}, "wi", &scratch, &candidates).failure;
    var bytes: [128]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try G.writeDiagnostic(failure, &writer, .plain);
    try std.testing.expectEqualStrings("error: caller-provided completion storage exhausted\n", writer.buffered());
}

test "shell record writer preserves raw tokens and rejects invalid framing" {
    var bytes: [256]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    var records: cli.shell.Records = .{ .writer = &writer };
    try records.writeStatic(.{ .spelling = .{ .long = "agent" }, .description = "Agent" });
    try records.writeAttached("--agent=", "two words", "Dynamic");
    try records.write("日本語;$(literal)", "");
    const expected = "--agent\tAgent\n--agent=two words\tDynamic\n日本語;$(literal)\t\n";
    try std.testing.expectEqualStrings(expected, writer.buffered());
    try std.testing.expectEqual(expected.len, records.bytes);
    try std.testing.expectEqual(@as(usize, 3), records.count);
    for ([_][]const u8{ "", "a\x00b", "a\tb", "a\nb", "a\rb", "a\x7fb", "\xc2\x85", "\xe2\x80\xa8", "\xff" }) |invalid| {
        try std.testing.expectError(error.InvalidRecord, records.write(invalid, "label"));
    }
    try std.testing.expectError(error.InvalidRecord, records.write("valid", "bad\tlabel"));
    try std.testing.expectEqualStrings(expected, writer.buffered());
    try std.testing.expectEqual(expected.len, records.bytes);
    try std.testing.expectEqual(@as(usize, 3), records.count);
}

test "shell response limits are exact and refused before another record is written" {
    var bytes: [cli.shell.max_bytes]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    var records: cli.shell.Records = .{ .writer = &writer };
    const value: [cli.shell.max_bytes - 2]u8 = @splat('a');
    try records.write(&value, "");
    try std.testing.expectEqual(cli.shell.max_bytes, records.bytes);
    try std.testing.expectError(error.ResponseLimit, records.write("x", ""));
    try std.testing.expectEqual(cli.shell.max_bytes, writer.buffered().len);
    try std.testing.expectEqual(@as(usize, 1), records.count);

    writer = .fixed(&bytes);
    records = .{ .writer = &writer };
    for (0..cli.shell.max_records) |_| try records.write("x", "");
    try std.testing.expectError(error.ResponseLimit, records.write("y", ""));
    try std.testing.expectEqual(cli.shell.max_records, records.count);
    try std.testing.expectEqual(cli.shell.max_records * 3, writer.buffered().len);
}

test "Bash registration accepts only literal executable names" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    for ([_][]const u8{ "", "-unsafe", "some name", "cmd;echo", "cmd$(x)", "../cmd", "a/b", "a\nb" }) |invalid| {
        try std.testing.expectError(error.InvalidProgram, cli.shell.writeBash(invalid, &writer));
    }
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    try cli.shell.writeBash("my-cli.v1", &writer);
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "complete -o noquote -o nosort -F _cli_mod_complete_v1 -- my-cli.v1\n"));
}

test "Fish registration accepts only literal executable names" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    for ([_][]const u8{ "", "-unsafe", "some name", "cmd;echo", "cmd$(x)", "../cmd", "a/b", "a\nb" }) |invalid| {
        try std.testing.expectError(error.InvalidProgram, cli.shell.writeFish(invalid, &writer));
    }
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    try cli.shell.writeFish("my-cli.v1", &writer);
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "complete -c my-cli.v1 -f -k -a '(_cli_mod_fish_complete_v1 my-cli.v1)'\n"));
}

test "Zsh registration accepts only literal executable names" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    for ([_][]const u8{ "", "-unsafe", "some name", "cmd;echo", "cmd$(x)", "../cmd", "a/b", "a\nb" }) |invalid| {
        try std.testing.expectError(error.InvalidProgram, cli.shell.writeZsh(invalid, &writer));
    }
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    try cli.shell.writeZsh("my-cli.v1", &writer);
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "compdef '_cli_mod_zsh_complete_v1 my-cli.v1' my-cli.v1\n"));
}

test "Nushell generation accepts only literal executable names" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    for ([_][]const u8{ "", "-unsafe", "some name", "cmd;echo", "cmd$(x)", "../cmd", "a/b", "a\nb" }) |invalid| {
        try std.testing.expectError(error.InvalidProgram, cli.shell.writeNu(invalid, &writer));
    }
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    try cli.shell.writeNu("my-cli.v1", &writer);
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "def \"cli-mod complete my-cli.v1\" [place: record] { _cli_mod_nu_complete_v1 \"my-cli.v1\" $place }\n"));
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "extern my-cli.v1") == null);
}

test "PowerShell generation accepts only literal executable names" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    for ([_][]const u8{ "", "-unsafe", "some name", "cmd;echo", "cmd$(x)", "../cmd", "a/b", "a\nb" }) |invalid| {
        try std.testing.expectError(error.InvalidProgram, cli.shell.writePwsh(invalid, &writer));
    }
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
    try cli.shell.writePwsh("my-cli.v1", &writer);
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "Register-ArgumentCompleter -Native -CommandName 'my-cli.v1' -ScriptBlock { param($wordToComplete, $commandAst, $cursorPosition); Invoke-CliModCompletionV1 'my-cli.v1' $wordToComplete $commandAst $cursorPosition }\n"));
}
