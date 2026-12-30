//! Non-installed synthetic executable for real shell argument and result transport.
const std = @import("std");
const cli = @import("cli");
const fixture = @import("fixture.zig");
const G = fixture.G;

const Item = struct { value: []const u8, description: []const u8 };

/// Emits only fixture JSON, never executes the parsed product action.
pub fn main(init: std.process.Init) !void {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    if (argv.len < 2) return error.InvalidFixtureInvocation;
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const writer = &stdout.interface;
    var bindings: [32]cli.Binding = undefined;
    if (std.mem.eql(u8, argv[1], cli.introspection.endpoint)) {
        if (argv.len != 2) return error.InvalidFixtureInvocation;
        try G.writeSchema(&fixture.root, .{}, writer);
    } else if (std.mem.eql(u8, argv[1], "admit")) {
        const result = G.parse(&fixture.root, argv[2..], &bindings, .{});
        switch (result) {
            .invoke => |call| {
                var path: [8][]const u8 = undefined;
                for (call.scope.path(), 0..) |node, i| path[i] = node.name;
                try std.json.Stringify.value(.{
                    .result = "invoke",
                    .path = path[0..call.scope.len],
                    .forwarded = call.forwarded,
                }, .{}, writer);
            },
            .help => |scope| {
                var path: [8][]const u8 = undefined;
                for (scope.path(), 0..) |node, i| path[i] = node.name;
                try std.json.Stringify.value(.{ .result = "help", .path = path[0..scope.len] }, .{}, writer);
            },
            .version => try std.json.Stringify.value(.{ .result = "version" }, .{}, writer),
            .failure => |failure| try std.json.Stringify.value(.{ .result = "failure", .code = @tagName(failure.code) }, .{}, writer),
        }
        try writer.writeByte('\n');
    } else if (std.mem.eql(u8, argv[1], "bash-script")) {
        try cli.shell.writeBash("cli-mod-shell-probe", writer);
    } else if (std.mem.eql(u8, argv[1], "fish-script")) {
        try cli.shell.writeFish("cli-mod-shell-probe", writer);
    } else if (std.mem.eql(u8, argv[1], "zsh-script")) {
        try cli.shell.writeZsh("cli-mod-shell-probe", writer);
    } else if (std.mem.eql(u8, argv[1], "nu-script")) {
        try cli.shell.writeNu("cli-mod-shell-probe", writer);
    } else if (std.mem.eql(u8, argv[1], "pwsh-script")) {
        try cli.shell.writePwsh("cli-mod-shell-probe", writer);
    } else if (std.mem.eql(u8, argv[1], "complete") or std.mem.eql(u8, argv[1], cli.shell.endpoint)) {
        if (argv.len < 3) return error.InvalidFixtureInvocation;
        const is_shell_endpoint = std.mem.eql(u8, argv[1], cli.shell.endpoint);
        const prefix = argv[argv.len - 1];
        // Deliberately malformed synthetic endpoint responses exercise refusal.
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testfail")) {
            try writer.writeAll("Testfail-candidate\tfirst\n");
            try writer.flush();
            return error.SyntheticProviderFailed;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testmalformed")) {
            try writer.writeAll("Testmalformed-candidate\tfirst\nmalformed\n");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testpartial")) {
            try writer.writeAll("Testpartial-candidate\tfirst");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testnul")) {
            try writer.writeAll("Testnul-candidate\tfirst\n\x00");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testbadutf8")) {
            try writer.writeAll("Testbadutf8-candidate\tfirst\nTestbadutf8-bad\t\xff\n");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Teststall")) {
            try writer.writeAll("Teststall-candidate\tfirst\n");
            try writer.flush();
            try std.Io.sleep(init.io, .fromSeconds(15), .awake);
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Teststderr")) {
            var stderr_buffer: [4096]u8 = undefined;
            var stderr = std.Io.File.stderr().writer(init.io, &stderr_buffer);
            const block: [4096]u8 = @splat('e');
            for (0..64) |_| try stderr.interface.writeAll(&block);
            try stderr.interface.flush();
            try writer.writeAll("Teststderr-candidate\tDrained stderr\n");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testsmart")) {
            var records: cli.shell.Records = .{ .writer = writer };
            try records.write("Testsmart ’quote‘", "Smart quotes");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Teststop")) {
            var records: cli.shell.Records = .{ .writer = writer };
            try records.write("--%", "Stop parsing");
            try records.write("Teststop-candidate", "Ordinary candidate");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testcwd")) {
            const cwd = try std.process.currentPathAlloc(init.io, init.arena.allocator());
            var records: cli.shell.Records = .{ .writer = writer };
            try records.write("Testcwd-candidate", cwd);
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testlarge")) {
            try writer.writeAll("Testlarge-candidate\tfirst\n");
            const block: [1024]u8 = @splat('a');
            for (0..65) |_| try writer.writeAll(&block);
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testcount")) {
            for (0..257) |_| try writer.writeAll("Testcount-candidate\tfirst\n");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testcontrol")) {
            try writer.writeAll("Testcontrol-candidate\tfirst\nTestcontrol-bad\tbad\tfield\n");
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testedge")) {
            const token = "Testedge-candidate";
            const description: [cli.shell.max_bytes - token.len - 2]u8 = @splat('a');
            var records: cli.shell.Records = .{ .writer = writer };
            try records.write(token, &description);
            try writer.flush();
            return;
        }
        if (is_shell_endpoint and std.mem.eql(u8, prefix, "Testedgecount")) {
            var records: cli.shell.Records = .{ .writer = writer };
            for (0..cli.shell.max_records) |i| {
                var token: [64]u8 = undefined;
                const value = try std.fmt.bufPrint(&token, "Testedgecount-{d}", .{i});
                try records.write(value, "");
            }
            try writer.flush();
            return;
        }
        var records: cli.shell.Records = .{ .writer = writer };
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
            if (is_shell_endpoint) {
                try records.writeStatic(candidate);
                continue;
            }
            var bytes: [1024]u8 = undefined;
            var token = std.Io.Writer.fixed(&bytes);
            try candidate.writeValue(&token);
            try emit(writer, .{ .value = token.buffered(), .description = candidate.description });
        }
        if (suggestions.value) |request| {
            if (is_shell_endpoint and request.accepts(suggestions.scope, "Fish (printf SUBSTITUTED)") and
                std.mem.startsWith(u8, "Fish (printf SUBSTITUTED)", request.prefix) and
                request.source == .argument and request.source.argument.kind == .text)
            {
                try records.writeAttached(request.attachment, "Fish (printf SUBSTITUTED)", "Synthetic dynamic candidate");
            }
            const values: []const []const u8 = switch (request.source) {
                .argument => |arg| if (arg.kind == .text)
                    &.{
                        "Alpha Editor",                 "Alpha's \"Editor\"",            "Alpha $(printf inert)", "Alpha;*",
                        "Alpha 日本語",
                        "Dollar $(printf SUBSTITUTED)", "Backtick `printf SUBSTITUTED`", "Bang!missing",          "Quote \"ending\"",
                        "Single'ending'",               "Colon:value",                   "Equals=value",          "Slash \\path",
                        "Hash #literal",                "Semi; printf SUBSTITUTED",      "Glob *literal?",
                        "Unicode 日本語",
                        "Space trailing ",
                    }
                else
                    &.{ "-42", "42" },
                .option => |opt| if (std.mem.eql(u8, opt.name, "agent"))
                    &.{ "operator one", "operator's \"desk\"" }
                else
                    &.{ "-42", "42" },
            };
            for (values) |value| {
                if (!std.mem.startsWith(u8, value, request.prefix) or !request.accepts(suggestions.scope, value)) continue;
                if (is_shell_endpoint) {
                    try records.writeAttached(request.attachment, value, "Synthetic dynamic candidate");
                    continue;
                }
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
    } else {
        // Observes actual Readline-inserted argv; never executes a fixture action.
        try writer.writeAll("CLI_MOD_ARGV:");
        try std.json.Stringify.value(argv[1..], .{}, writer);
        try writer.writeByte('\n');
    }
    try writer.flush();
}

fn emit(writer: *std.Io.Writer, item: Item) !void {
    try std.json.Stringify.value(item, .{}, writer);
    try writer.writeByte('\n');
}
