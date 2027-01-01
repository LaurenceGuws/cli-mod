//! Consumer-owned declarations for closed values, explicit defaults and presence relations.
const std = @import("std");
const cli = @import("cli");
const G = cli.Grammar(enum { run, inspect, capture });
const Profile = enum { linear, smooth };
const root: G.Command = .{
    .name = "demo",
    .description = "Feature test grammar",
    .options = &.{
        .{ .name = "socket", .description = "Endpoint", .kind = .text, .inherited = true, .default_value = .{ .text = "/default" } },
        .{ .name = "one", .description = "One", .inherited = true },
        .{ .name = "two", .description = "Two", .inherited = true },
        .{ .name = "tag", .short = 't', .description = "Label", .kind = .text, .max_occurrences = 3, .inherited = true },
    },
    .children = &.{
        .{
            .name = "run",
            .description = "Run with options",
            .action = .run,
            .arguments = &.{.{ .name = "TARGET", .description = "Target", .choices = &.{
                .{ .value = "monitor", .description = "Physical monitor" },
                .{ .value = "workspace" },
                .{ .value = "--literal" },
            } }},
            .options = &.{
                .{ .name = "profile", .short = 'p', .description = "Drag profile", .kind = .text, .choices = cli.enumChoices(Profile), .default_value = .{ .text = "linear" } },
                .{ .name = "duration", .description = "Duration", .kind = .unsigned, .default_value = .{ .unsigned = 300 } },
                .{ .name = "x", .description = "X coordinate", .kind = .signed },
                .{ .name = "y", .description = "Y coordinate", .kind = .signed, .default_value = .{ .signed = 0 } },
                .{ .name = "file", .description = "Output file", .kind = .text },
                .{ .name = "stdout", .description = "Binary output" },
                .{ .name = "verbose", .short = 'v', .description = "Verbosity", .max_occurrences = 2 },
            },
            .relations = &.{
                .{ .kind = .conflicts, .option = "file", .other = "stdout" },
                .{ .kind = .conflicts, .option = "one", .other = "two" },
                .{ .kind = .requires, .option = "x", .other = "y" },
                .{ .kind = .requires, .option = "y", .other = "x" },
            },
        },
        .{ .name = "inspect", .description = "Inspect", .action = .inspect },
        .{
            .name = "capture",
            .description = "Capture",
            .action = .capture,
            .options = &.{.{ .name = "output", .description = "Output", .kind = .text, .required = true, .max_occurrences = 2 }},
            .relations = &.{.{ .kind = .requires, .option = "output", .other = "socket" }},
        },
    },
};

fn parse(argv: []const []const u8, scratch: []cli.Binding) G.Result {
    return G.parse(&root, argv, scratch, .{});
}

fn complete(argv: []const []const u8, prefix: []const u8, scratch: []cli.Binding, candidates: []cli.Candidate) G.CompletionResult {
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
    }
}

test "enum choices use immutable declarations and exact consumer enum tags" {
    try std.testing.expectEqual(@as(usize, 2), cli.enumChoices(Profile).len);
    try std.testing.expectEqualStrings("smooth", cli.enumChoices(Profile)[1].value);
    var scratch: [8]cli.Binding = undefined;
    const explicit = parse(&.{ "run", "monitor", "--profile=smooth" }, &scratch).invoke;
    try std.testing.expectEqual(Profile.smooth, explicit.option("profile").?.asEnum(Profile).?);
    try std.testing.expectEqualStrings("monitor", explicit.argument(0).?.text);
    try std.testing.expect((cli.Value{ .unsigned = 0 }).asEnum(Profile) == null);
    try std.testing.expect((cli.Value{ .text = "other" }).asEnum(Profile) == null);
    for ([_][]const []const u8{
        &.{ "run", "monitor", "--profile=SMOOTH" },
        &.{ "run", "monitor", "-p", "bogus" },
        &.{ "run", "other" },
    }) |argv| {
        try std.testing.expectEqual(cli.Code.invalid_value, parse(argv, &scratch).failure.code);
    }
    try std.testing.expectEqualStrings("--literal", parse(&.{ "run", "--", "--literal" }, &scratch).invoke.argument(0).?.text);
}

test "fallbacks consume no binding storage and never pretend to be explicit" {
    var scratch: [1]cli.Binding = undefined;
    const call = parse(&.{ "run", "monitor" }, &scratch).invoke;
    try std.testing.expectEqual(@as(usize, 1), call.bindings.len);
    try std.testing.expect(call.option("profile") == null);
    try std.testing.expectEqual(@as(usize, 0), call.optionCount("profile"));
    try std.testing.expectEqual(Profile.linear, call.effectiveOption("profile").?.asEnum(Profile).?);
    try std.testing.expectEqual(@as(u64, 300), call.effectiveOption("duration").?.unsigned);
    try std.testing.expectEqualStrings("/default", call.effectiveOption("socket").?.text);
    try std.testing.expect(call.effectiveOption("unmapped") == null);
    try std.testing.expect(call.effectiveOption("stdout") == null);
    const inspect = parse(&.{"inspect"}, scratch[0..0]).invoke;
    try std.testing.expect(inspect.effectiveOption("profile") == null);
    try std.testing.expectEqualStrings("/default", inspect.effectiveOption("socket").?.text);
    var explicit_scratch: [4]cli.Binding = undefined;
    const explicit = parse(&.{ "--socket=/custom", "run", "workspace", "--profile=smooth", "--duration", "0" }, &explicit_scratch).invoke;
    try std.testing.expectEqualStrings("/custom", explicit.effectiveOption("socket").?.text);
    try std.testing.expectEqual(Profile.smooth, explicit.effectiveOption("profile").?.asEnum(Profile).?);
    try std.testing.expectEqual(@as(u64, 0), explicit.effectiveOption("duration").?.unsigned);
}

test "bounded repetitions retain input order across aliases and inherited scopes" {
    var scratch: [8]cli.Binding = undefined;
    const call = parse(&.{ "-t", "first", "run", "monitor", "--tag=second", "-t", "third", "-v", "--verbose" }, &scratch).invoke;
    try std.testing.expectEqual(@as(usize, 3), call.optionCount("tag"));
    try std.testing.expectEqualStrings("first", call.option("tag").?.text);
    try std.testing.expectEqualStrings("second", call.optionAt("tag", 1).?.text);
    try std.testing.expectEqualStrings("third", call.optionAt("tag", 2).?.text);
    try std.testing.expect(call.optionAt("tag", 3) == null);
    try std.testing.expectEqual(@as(usize, 2), call.optionCount("verbose"));
    try std.testing.expect(call.optionAt("verbose", 1).? == .flag);
    const overflow = parse(&.{ "-t", "1", "inspect", "--tag=2", "-t", "3", "--tag=4" }, &scratch).failure;
    try std.testing.expectEqual(cli.Code.too_many_occurrences, overflow.code);
    try std.testing.expectEqual(@as(?usize, 6), overflow.index);
    try std.testing.expectEqualStrings("tag", overflow.subject.?);
    const duplicate = parse(&.{ "run", "monitor", "-p", "linear", "--profile=smooth" }, &scratch).failure;
    try std.testing.expectEqual(cli.Code.duplicate_option, duplicate.code);
    try std.testing.expectEqual(cli.Code.missing_option, parse(&.{"capture"}, &scratch).failure.code);
    const required = parse(&.{ "capture", "--output", "a", "--socket=/custom" }, &scratch).invoke;
    try std.testing.expectEqual(@as(usize, 1), required.optionCount("output"));
}

test "conflicts are symmetric and dependency checks require explicit presence" {
    var scratch: [8]cli.Binding = undefined;
    for ([_][]const []const u8{
        &.{ "run", "monitor", "--file=output", "--stdout" },
        &.{ "run", "monitor", "--stdout", "--file=output" },
    }) |argv| {
        const failure = parse(argv, &scratch).failure;
        try std.testing.expectEqual(cli.Code.conflicting_options, failure.code);
        try std.testing.expectEqualStrings("file", failure.subject.?);
        try std.testing.expectEqualStrings("stdout", failure.related.?);
        try std.testing.expectEqual(@as(?usize, 3), failure.index);
    }
    const early = parse(&.{ "--one", "--two", "run", "monitor" }, &scratch).failure;
    try std.testing.expectEqual(cli.Code.conflicting_options, early.code);
    try std.testing.expectEqual(@as(?usize, 2), early.index);
    try std.testing.expect(parse(&.{ "--one", "--two", "inspect" }, &scratch) == .invoke);
    const missing = parse(&.{ "run", "monitor", "--x=-5" }, &scratch).failure;
    try std.testing.expectEqual(cli.Code.required_by_option, missing.code);
    try std.testing.expectEqualStrings("x", missing.subject.?);
    try std.testing.expectEqualStrings("y", missing.related.?);
    try std.testing.expect(missing.index == null);
    try std.testing.expectEqual(cli.Code.required_by_option, parse(&.{ "capture", "--output=a" }, &scratch).failure.code);
    const paired = parse(&.{ "run", "--y=0", "monitor", "--x", "-5" }, &scratch).invoke;
    try std.testing.expectEqual(@as(i64, -5), paired.option("x").?.signed);
    try std.testing.expectEqual(@as(i64, 0), paired.option("y").?.signed);
    try std.testing.expect(parse(&.{ "run", "--x=2", "--help" }, &scratch) == .help);
    try std.testing.expectEqual(cli.Code.conflicting_options, parse(&.{ "run", "--stdout", "--file=out", "--help" }, &scratch).failure.code);
}

test "closed choice completions carry attached values and original descriptions" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const positional = complete(&.{"run"}, "m", &scratch, &candidates).suggestions;
    try expectCandidates(positional, &.{"monitor"});
    try std.testing.expectEqualStrings("Physical monitor", positional.candidates[0].description);
    try std.testing.expect(positional.value == null);
    const literal = complete(&.{ "run", "--" }, "--l", &scratch, &candidates).suggestions;
    try expectCandidates(literal, &.{"--literal"});
    const separate = complete(&.{ "run", "monitor", "--profile" }, "", &scratch, &candidates).suggestions;
    try expectCandidates(separate, &.{ "linear", "smooth" });
    try std.testing.expectEqualStrings("Drag profile", separate.candidates[1].description);
    const attached = complete(&.{ "run", "monitor" }, "-p=s", &scratch, &candidates).suggestions;
    try expectCandidates(attached, &.{"-p=smooth"});
    try std.testing.expect(attached.value == null);
    var buffer: [128]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    var records: cli.shell.Records = .{ .writer = &writer };
    try records.writeStatic(attached.candidates[0]);
    try std.testing.expectEqualStrings("-p=smooth\tDrag profile\n", writer.buffered());
    try std.testing.expectEqual(cli.Code.candidate_storage_exhausted, complete(&.{ "run", "monitor", "-p" }, "", &scratch, candidates[0..1]).failure.code);
    const bounded = G.complete(&root, &.{ "run", "monitor" }, "-p=s", &scratch, &candidates, .{ .bytes = 14 }).suggestions;
    try expectCandidates(bounded, &.{});
}

test "completion omits saturated and conflicting options but permits missing dependencies" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    try expectCandidates(complete(&.{ "run", "monitor", "--stdout" }, "--f", &scratch, &candidates).suggestions, &.{});
    try std.testing.expect(complete(&.{ "run", "monitor", "--stdout" }, "--file=", &scratch, &candidates).suggestions.value == null);
    try expectCandidates(complete(&.{ "--tag=1", "run", "monitor", "-t", "2" }, "--ta", &scratch, &candidates).suggestions, &.{"--tag"});
    try expectCandidates(complete(&.{ "--tag=1", "run", "monitor", "-t", "2", "--tag=3" }, "--ta", &scratch, &candidates).suggestions, &.{});
    try expectCandidates(complete(&.{ "run", "monitor", "--x=1" }, "--y", &scratch, &candidates).suggestions, &.{"--y"});
    const refused = complete(&.{ "run", "--stdout", "--file=out" }, "", &scratch, &candidates).failure;
    try std.testing.expectEqual(cli.Code.conflicting_options, refused.code);
    try expectCandidates(complete(&.{ "--one", "--two" }, "r", &scratch, &candidates).suggestions, &.{});
    try expectCandidates(complete(&.{ "--one", "--two" }, "i", &scratch, &candidates).suggestions, &.{"inspect"});
    try std.testing.expectEqual(cli.Code.conflicting_options, complete(&.{ "--one", "--two", "run" }, "", &scratch, &candidates).failure.code);
}

test "help and diagnostic render the same choices defaults repetitions and constraints" {
    var scratch: [8]cli.Binding = undefined;
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try G.writeHelp(parse(&.{ "help", "run" }, &scratch).help, &writer, .plain);
    const help = writer.buffered();
    for ([_][]const u8{
        "choices: \"linear\", \"smooth\"; default: \"linear\"",
        "default: 300",
        "default: \"/default\"; inherited",
        "up to 3 occurrences; inherited",
        "choices: \"monitor\", \"workspace\", \"--literal\"",
        "Constraints:\n  --file conflicts with --stdout",
        "--x requires --y",
    }) |expected| {
        try std.testing.expect(std.mem.indexOf(u8, help, expected) != null);
    }
    writer = .fixed(&bytes);
    try G.writeDiagnostic(parse(&.{ "run", "monitor", "--x=2" }, &scratch).failure, &writer, .plain);
    try std.testing.expectEqualStrings("error: option --x requires --y\n  See: demo run --help\n", writer.buffered());
    writer = .fixed(&bytes);
    try G.writeDiagnostic(parse(&.{ "run", "--stdout", "--file=secret" }, &scratch).failure, &writer, .plain);
    try std.testing.expectEqualStrings("error: conflicting options --file and --stdout (argv[2])\n  See: demo run --help\n", writer.buffered());
}

const Strict = cli.Grammar(enum { check, scan, version });
const strict_root: Strict.Command = .{
    .name = "audit",
    .description = "Audit source",
    .version_options = &.{ "-v", "--version" },
    .children = &.{
        .{ .name = "check", .description = "Check", .action = .check, .delimiter = .forbidden, .help_standalone = true, .options = &.{
            .{ .name = "verbose", .short = 'v', .description = "Verbose" },
            .{ .name = "config", .description = "Config", .kind = .text, .value_syntax = .next_literal },
        } },
        .{ .name = "scan", .description = "Scan", .action = .scan, .delimiter = .leading, .help_standalone = true, .arguments = &.{
            .{ .name = "PATH", .description = "Path", .max = std.math.maxInt(usize) },
        } },
        .{ .name = "version", .description = "Version", .action = .version, .delimiter = .forbidden },
    },
};

test "scoped version options and literal-next values preserve distinct command syntax" {
    var scratch: [16]cli.Binding = undefined;
    try std.testing.expect(Strict.parse(&strict_root, &.{"-v"}, &scratch, .{}) == .version);
    try std.testing.expectEqual(Strict.parse(&strict_root, &.{"-V"}, &scratch, .{}).failure.code, .unknown_option);
    try std.testing.expectEqualStrings("version", Strict.parse(&strict_root, &.{ "-v", "--help" }, &scratch, .{}).help.current().name);
    try std.testing.expectEqualStrings("version", Strict.parse(&strict_root, &.{ "help", "version" }, &scratch, .{}).help.current().name);
    try std.testing.expect(Strict.parse(&strict_root, &.{"version"}, &scratch, .{}) == .invoke);
    try std.testing.expect(Strict.parse(&strict_root, &.{ "check", "-v" }, &scratch, .{}).invoke.option("verbose").? == .flag);
    try std.testing.expectEqualStrings("--help", Strict.parse(&strict_root, &.{ "check", "--config", "--help" }, &scratch, .{}).invoke.option("config").?.text);
    try std.testing.expectEqualStrings("--", Strict.parse(&strict_root, &.{ "check", "--config", "--" }, &scratch, .{}).invoke.option("config").?.text);
    try std.testing.expectEqual(cli.Code.unexpected_value, Strict.parse(&strict_root, &.{ "check", "--config=path" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unexpected_argument, Strict.parse(&strict_root, &.{ "check", "-v", "--help" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unexpected_delimiter, Strict.parse(&strict_root, &.{ "check", "--" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unexpected_delimiter, Strict.parse(&strict_root, &.{ "scan", "a", "--", "b" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unknown_option, Strict.parse(&strict_root, &.{ "scan", "-" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unknown_option, Strict.parse(&strict_root, &.{ "scan", "-2" }, &scratch, .{}).failure.code);
    const literal = Strict.parse(&strict_root, &.{ "scan", "--", "--help", "-", "--" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("--help", literal.argument(0).?.text);
    try std.testing.expectEqualStrings("-", literal.argument(1).?.text);
    try std.testing.expectEqualStrings("--", literal.argument(2).?.text);
}

test "strict completion and introspection expose the same syntax policies" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    const next = Strict.complete(&strict_root, &.{ "check", "--config" }, "-", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(next.value.?.accepts(next.scope, "--help"));
    try std.testing.expect(Strict.complete(&strict_root, &.{"check"}, "--config=", &scratch, &candidates, .{}).suggestions.value == null);
    const after = Strict.complete(&strict_root, &.{ "scan", "a" }, "-", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 0), after.candidates.len);
    try std.testing.expect(after.value == null);
    const scan = Strict.complete(&strict_root, &.{"scan"}, "", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(!scan.value.?.accepts(scan.scope, "-"));
    const literal = Strict.complete(&strict_root, &.{ "scan", "--" }, "-", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(literal.value.?.accepts(literal.scope, "-"));
    const help = Strict.complete(&strict_root, &.{"-v"}, "--h", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), help.candidates.len);

    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Strict.writeSchema(&strict_root, .{}, &writer);
    for ([_][]const u8{
        "\"version_options\":[\"-v\",\"--version\"]",
        "\"delimiter_policy\":\"leading\"",
        "\"help_standalone\":true",
        "\"value_syntax\":\"next_literal\"",
    }) |part| try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), part) != null);
}

const Literal = cli.Grammar(enum { open, list, status, watch });
const literal_root: Literal.Command = .{
    .name = "launcher",
    .description = "Launcher",
    .action = .open,
    .literal_arguments = true,
    .version_options = &.{},
    .arguments = &.{.{ .name = "APP", .description = "Exact name", .min = 0, .max = 8 }},
    .children = &.{
        .{ .name = "apps", .description = "Search", .action = .list, .literal_arguments = true, .arguments = &.{
            .{ .name = "TERM", .description = "Literal search", .min = 0, .max = 7 },
        } },
        .{ .name = "resident", .description = "Resident", .action = .open, .literal_arguments = true, .arguments = &.{
            .{ .name = "CONFIG", .description = "Config" },
        }, .children = &.{.{ .name = "status", .description = "Status", .action = .status, .delimiter = .forbidden }} },
        .{ .name = "clipboard", .description = "Clipboard", .require_child = true, .children = &.{
            .{ .name = "watch", .description = "Watch", .action = .watch, .literal_arguments = true, .arguments = &.{
                .{ .name = "DIR", .description = "Directory" },
            } },
        } },
    },
};

test "literal positionals preserve raw tokens and child precedence" {
    var scratch: [8]cli.Binding = undefined;
    try std.testing.expect(Literal.parse(&literal_root, &.{}, &scratch, .{}).invoke.action == .open);
    const open = Literal.parse(&literal_root, &.{ "Alpha", "apps", "--", "-h", "--version", "" }, &scratch, .{}).invoke;
    try std.testing.expect(open.action == .open);
    try std.testing.expectEqualStrings("apps", open.argument(1).?.text);
    try std.testing.expectEqualStrings("--", open.argument(2).?.text);
    try std.testing.expectEqualStrings("-h", open.argument(3).?.text);
    const search = Literal.parse(&literal_root, &.{ "apps", "--help", "--", "help" }, &scratch, .{}).invoke;
    try std.testing.expect(search.action == .list);
    try std.testing.expectEqualStrings("--help", search.argument(0).?.text);
    try std.testing.expectEqualStrings("help", search.argument(2).?.text);
    try std.testing.expect(Literal.parse(&literal_root, &.{"--help"}, &scratch, .{}) == .help);
    try std.testing.expectEqualStrings("apps", Literal.parse(&literal_root, &.{ "help", "apps" }, &scratch, .{}).help.current().name);
    try std.testing.expect(Literal.parse(&literal_root, &.{ "resident", "status" }, &scratch, .{}).invoke.action == .status);
    try std.testing.expect(Literal.parse(&literal_root, &.{ "resident", "--" }, &scratch, .{}).invoke.action == .open);
    try std.testing.expectEqual(cli.Code.missing_argument, Literal.parse(&literal_root, &.{"clipboard"}, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unexpected_argument, Literal.parse(&literal_root, &.{ "resident", "status", "extra" }, &scratch, .{}).failure.code);
}

test "literal completion respects child and root request precedence" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    const root_request = Literal.complete(&literal_root, &.{}, "", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(!root_request.value.?.accepts(root_request.scope, "apps"));
    try std.testing.expect(!root_request.value.?.accepts(root_request.scope, "--help"));
    try std.testing.expect(root_request.value.?.accepts(root_request.scope, "--version"));
    const query = Literal.complete(&literal_root, &.{ "apps", "Alpha" }, "--", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 0), query.candidates.len);
    try std.testing.expect(query.value.?.accepts(query.scope, "--help"));
    const resident = Literal.complete(&literal_root, &.{"resident"}, "", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), resident.candidates.len);
    try std.testing.expect(!resident.value.?.accepts(resident.scope, "status"));
    try std.testing.expect(resident.value.?.accepts(resident.scope, "--config"));
    var buffer: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    try Literal.writeSchema(&literal_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"literal_arguments\":true") != null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"require_child\":true") != null);
}

const Ordered = cli.Grammar(enum { edit, gc, lookup });
const ordered_root: Ordered.Command = .{
    .name = "ordered",
    .description = "Ordered input",
    .children = &.{
        .{ .name = "edit", .description = "Edit", .action = .edit, .positionals_first = true, .delimiter = .forbidden, .arguments = &.{.{ .name = "NAME", .description = "Name" }}, .options = &.{.{ .name = "value", .description = "Value", .kind = .text, .value_syntax = .next_literal, .required = true }} },
        .{ .name = "lookup", .description = "Lookup exact text", .action = .lookup, .positionals_first = true, .literal_required_positionals = true, .help_standalone = true, .delimiter = .forbidden, .arguments = &.{.{ .name = "TEXT", .description = "Literal text" }}, .options = &.{.{ .name = "all", .description = "All" }} },
        .{ .name = "gc", .description = "Collect", .action = .gc, .positionals_first = true, .delimiter = .forbidden, .arguments = &.{.{ .name = "NAME", .description = "Name", .min = 0 }}, .options = &.{.{ .name = "all", .description = "All" }} },
    },
};

test "ordered positionals enforce the same prefix admission and help" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    try std.testing.expectEqual(cli.Code.positional_order, Ordered.parse(&ordered_root, &.{ "edit", "--value", "x", "name" }, &scratch, .{}).failure.code);
    try std.testing.expect(Ordered.parse(&ordered_root, &.{ "edit", "name", "--value", "--help" }, &scratch, .{}) == .invoke);
    try std.testing.expectEqual(cli.Code.positional_order, Ordered.parse(&ordered_root, &.{ "gc", "--all", "name" }, &scratch, .{}).failure.code);
    try std.testing.expect(Ordered.parse(&ordered_root, &.{ "gc", "--all" }, &scratch, .{}) == .invoke);
    const early = Ordered.complete(&ordered_root, &.{"edit"}, "--v", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 0), early.candidates.len);
    const after = Ordered.complete(&ordered_root, &.{ "gc", "--all" }, "", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(after.value == null);
    const help = Ordered.parse(&ordered_root, &.{ "help", "edit" }, &scratch, .{}).help;
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Ordered.writeHelp(help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "ordered edit NAME --value TEXT") != null);
    writer = .fixed(&bytes);
    try Ordered.writeSchema(&ordered_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"positionals_first\":true") != null);
}

test "literal required positionals preserve option-shaped data before normal options" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    for ([_][]const u8{ "--help", "-h", "--all", "--", "--all=x", "", "a b", "-1" }) |text| {
        const call = Ordered.parse(&ordered_root, &.{ "lookup", text, "--all" }, &scratch, .{}).invoke;
        try std.testing.expectEqualStrings(text, call.argument(0).?.text);
        try std.testing.expect(call.option("all") != null);
        const partial = Ordered.complete(&ordered_root, &.{"lookup"}, text, &scratch, &candidates, .{}).suggestions;
        try std.testing.expectEqual(@as(usize, 0), partial.candidates.len);
        try std.testing.expect(partial.value.?.accepts(partial.scope, text));
    }
    try std.testing.expect(Ordered.parse(&ordered_root, &.{ "lookup", "text", "--help" }, &scratch, .{}) == .failure);
    try std.testing.expect(Ordered.parse(&ordered_root, &.{"lookup"}, &scratch, .{}) == .failure);
    const next = Ordered.complete(&ordered_root, &.{ "lookup", "--help" }, "--a", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), next.candidates.len);
    try std.testing.expect(next.value == null);
    const help = Ordered.parse(&ordered_root, &.{ "help", "lookup" }, &scratch, .{}).help;
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Ordered.writeHelp(help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Use ordered help lookup for help.") != null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Required positional arguments are literal") != null);
    writer = .fixed(&bytes);
    try Ordered.writeSchema(&ordered_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"literal_required_positionals\":true") != null);
}

const Optional = cli.Grammar(enum { capture });
const optional_root: Optional.Command = .{
    .name = "demo",
    .description = "Optional value example",
    .children = &.{.{
        .name = "capture",
        .description = "Capture",
        .action = .capture,
        .help_standalone = true,
        .delimiter = .forbidden,
        .options = &.{
            .{ .name = "grid", .description = "Grid spacing", .kind = .unsigned, .value_name = "SPACING", .value_syntax = .next_literal, .value_if_omitted = .{ .unsigned = 100 }, .max_occurrences = 2 },
            .{ .name = "label", .short = 'l', .description = "Label", .kind = .text, .value_syntax = .next_literal, .value_if_omitted = .{ .text = "auto" }, .default_value = .{ .text = "none" } },
            .{ .name = "output", .short = 'o', .description = "Output", .kind = .text, .value_syntax = .next_literal },
            .{ .name = "plain", .description = "No grid" },
        },
        .relations = &.{.{ .kind = .conflicts, .option = "grid", .other = "plain" }},
    }},
};

test "optional literal next values distinguish absence presence and explicit value" {
    var scratch: [8]cli.Binding = undefined;
    const absent = Optional.parse(&optional_root, &.{"capture"}, &scratch, .{}).invoke;
    try std.testing.expect(absent.option("grid") == null);
    try std.testing.expectEqualStrings("none", absent.effectiveOption("label").?.text);
    const bare = Optional.parse(&optional_root, &.{ "capture", "--grid" }, &scratch, .{}).invoke;
    try std.testing.expectEqual(@as(u64, 100), bare.option("grid").?.unsigned);
    try std.testing.expectEqual(@as(usize, 1), bare.optionCount("grid"));
    const repeated = Optional.parse(&optional_root, &.{ "capture", "--grid", "--output", "--literal", "--grid", "50" }, &scratch, .{}).invoke;
    try std.testing.expectEqual(@as(u64, 100), repeated.optionAt("grid", 0).?.unsigned);
    try std.testing.expectEqual(@as(u64, 50), repeated.optionAt("grid", 1).?.unsigned);
    try std.testing.expectEqualStrings("--literal", repeated.option("output").?.text);
    const omitted = Optional.parse(&optional_root, &.{ "capture", "--label" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("auto", omitted.effectiveOption("label").?.text);
    for ([_][]const u8{ "", "-h", "-o", "-", "two words" }) |text| {
        const explicit = Optional.parse(&optional_root, &.{ "capture", "--label", text }, &scratch, .{}).invoke;
        try std.testing.expectEqualStrings(text, explicit.option("label").?.text);
    }
    for ([_][]const []const u8{
        &.{ "capture", "--grid", "-1" },
        &.{ "capture", "--grid", "" },
        &.{ "capture", "--grid", "-h" },
        &.{ "capture", "--grid", "oops" },
        &.{ "capture", "--grid", "18446744073709551616" },
        &.{ "capture", "--grid", "--unknown" },
        &.{ "capture", "--grid", "--help" },
        &.{ "capture", "--grid", "--" },
        &.{ "capture", "--grid=50" },
        &.{ "capture", "--grid", "--plain" },
        &.{ "capture", "--grid", "--grid", "--grid" },
    }) |argv| try std.testing.expect(Optional.parse(&optional_root, argv, &scratch, .{}) == .failure);
    try std.testing.expectEqual(cli.Code.storage_exhausted, Optional.parse(&optional_root, &.{ "capture", "--grid" }, scratch[0..0], .{}).failure.code);
}

test "optional literal next completion preserves both admission paths" {
    var scratch: [8]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    const blank = Optional.complete(&optional_root, &.{ "capture", "--grid" }, "", &scratch, &candidates, .{}).suggestions;
    try expectCandidatesOptional(blank, &.{ "--grid", "--label", "--output" });
    try std.testing.expect(blank.value.?.accepts(blank.scope, "50"));
    try std.testing.expect(!blank.value.?.accepts(blank.scope, "--output"));
    const minus = Optional.complete(&optional_root, &.{ "capture", "--grid" }, "-", &scratch, &candidates, .{}).suggestions;
    try expectCandidatesOptional(minus, &.{ "--grid", "--label", "--output" });
    const long = Optional.complete(&optional_root, &.{ "capture", "--grid" }, "--o", &scratch, &candidates, .{}).suggestions;
    try expectCandidatesOptional(long, &.{"--output"});
    try std.testing.expect(long.value == null);
    const value = Optional.complete(&optional_root, &.{ "capture", "--grid" }, "5", &scratch, &candidates, .{}).suggestions;
    try expectCandidatesOptional(value, &.{});
    try std.testing.expect(value.value.?.accepts(value.scope, "50"));
    const label = Optional.complete(&optional_root, &.{ "capture", "--label" }, "", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(label.value.?.accepts(label.scope, "-o"));
    try std.testing.expect(!label.value.?.accepts(label.scope, "--output"));
    try expectCandidatesOptional(label, &.{ "--grid", "--output", "--plain" });
}

fn expectCandidatesOptional(result: Optional.Completion, expected: []const []const u8) !void {
    try std.testing.expectEqual(expected.len, result.candidates.len);
    for (result.candidates, expected) |candidate, word| {
        var bytes: [128]u8 = undefined;
        var writer = std.Io.Writer.fixed(&bytes);
        try candidate.writeValue(&writer);
        try std.testing.expectEqualStrings(word, writer.buffered());
    }
}

test "optional literal next help and discovery describe present omitted value" {
    var scratch: [8]cli.Binding = undefined;
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    const help = Optional.parse(&optional_root, &.{ "help", "capture" }, &scratch, .{}).help;
    try Optional.writeHelp(help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--grid [SPACING]") != null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "if omitted: 100") != null);
    writer = .fixed(&bytes);
    try Optional.writeSchema(&optional_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"value_if_omitted\":100,\"default_value\":null") != null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"value_if_omitted\":\"auto\",\"default_value\":\"none\"") != null);
}

const Prefix = cli.Grammar(enum { move, lookup, nested });
const prefix_root: Prefix.Command = .{
    .name = "prefix",
    .description = "Prefix-only inherited options",
    .options = &.{
        .{ .name = "seat", .description = "Seat path", .kind = .text, .value_name = "PATH", .inherited = true, .prefix_only = true, .value_syntax = .next_literal, .default_value = .{ .text = "physical" } },
    },
    .children = &.{
        .{
            .name = "move",
            .description = "Move",
            .action = .move,
            .positionals_first = true,
            .literal_required_positionals = true,
            .help_standalone = true,
            .delimiter = .forbidden,
            .arguments = &.{ .{ .name = "X", .description = "X", .kind = .signed }, .{ .name = "Y", .description = "Y", .kind = .signed } },
            .options = &.{.{ .name = "speed", .description = "Speed", .kind = .unsigned, .value_syntax = .next_literal }},
        },
        .{ .name = "lookup", .description = "Lookup", .action = .lookup, .literal_arguments = true, .arguments = &.{.{ .name = "TEXT", .description = "Literal" }} },
        .{ .name = "group", .description = "Nested group", .options = &.{.{ .name = "scope", .description = "Scope", .prefix_only = true, .inherited = true, .required = true }}, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .nested }} },
    },
};

test "prefix-only options remain bound after child selection without accepting late spelling" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    const parsed = Prefix.parse(&prefix_root, &.{ "--seat", "--help", "move", "-1", "2", "--speed", "5" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("--help", parsed.option("seat").?.text);
    try std.testing.expectEqual(@as(i64, -1), parsed.argument(0).?.signed);
    try std.testing.expectEqual(@as(u64, 5), parsed.option("speed").?.unsigned);
    const absent = Prefix.parse(&prefix_root, &.{ "move", "1", "2" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("physical", absent.effectiveOption("seat").?.text);
    const literal = Prefix.parse(&prefix_root, &.{ "--seat", "private", "lookup", "--seat" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("private", literal.option("seat").?.text);
    try std.testing.expectEqualStrings("--seat", literal.argument(0).?.text);
    try std.testing.expectEqual(cli.Code.unknown_option, Prefix.parse(&prefix_root, &.{ "move", "1", "2", "--seat", "private" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.unknown_option, Prefix.parse(&prefix_root, &.{ "group", "--seat", "private", "--scope", "leaf" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.missing_option, Prefix.parse(&prefix_root, &.{ "group", "leaf" }, &scratch, .{}).failure.code);
    try std.testing.expect(Prefix.parse(&prefix_root, &.{ "--seat", "private", "group", "--scope", "leaf" }, &scratch, .{}) == .invoke);
    try std.testing.expectEqual(cli.Code.unknown_option, Prefix.parse(&prefix_root, &.{ "group", "leaf", "--scope" }, &scratch, .{}).failure.code);
    try std.testing.expect(Prefix.parse(&prefix_root, &.{ "--seat", "private", "--seat", "other", "move", "1", "2" }, &scratch, .{}) == .failure);
    try std.testing.expect(Prefix.parse(&prefix_root, &.{ "--seat=private", "move", "1", "2" }, &scratch, .{}) == .failure);
    const root_suggestions = Prefix.complete(&prefix_root, &.{}, "--sea", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), root_suggestions.candidates.len);
    const values = Prefix.complete(&prefix_root, &.{"--seat"}, "--help", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(values.value.?.accepts(values.scope, "--help"));
    const child_suggestions = Prefix.complete(&prefix_root, &.{ "move", "1", "2" }, "--sea", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 0), child_suggestions.candidates.len);
    const coordinates = Prefix.complete(&prefix_root, &.{ "--seat", "private", "move" }, "-1", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(coordinates.value.?.accepts(coordinates.scope, "-1"));
    const later = Prefix.complete(&prefix_root, &.{ "--seat", "private", "move", "1", "2" }, "--sp", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), later.candidates.len);
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    const help = Prefix.parse(&prefix_root, &.{ "help", "move" }, &scratch, .{}).help;
    try Prefix.writeHelp(help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "prefix [--seat PATH] move X Y [OPTIONS]") != null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "before subcommand only") != null);
    writer = .fixed(&bytes);
    try Prefix.writeSchema(&prefix_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"inherited\":true,\"prefix_only\":true") != null);
}

const Launcher = cli.Grammar(enum { launch, completion, shadow });
const launcher_root: Launcher.Command = .{
    .name = "launcher",
    .description = "Launch or generate shell completion",
    .action = .launch,
    .forward = true,
    .options = &.{
        .{ .name = "profile", .description = "Launch profile", .kind = .text, .default_value = .{ .text = "local" } },
        .{ .name = "cwd", .description = "Launch directory", .kind = .text, .value_name = "DIRECTORY" },
        .{ .name = "shared", .description = "Shared mode", .inherited = true },
        .{ .name = "trace", .description = "Trace", .inherited = true },
    },
    .relations = &.{
        .{ .kind = .requires, .option = "shared", .other = "profile" },
        .{ .kind = .conflicts, .option = "profile", .other = "cwd" },
        .{ .kind = .conflicts, .option = "shared", .other = "trace" },
    },
    .children = &.{
        .{ .name = "completion", .description = "Shell completion", .action = .completion, .delimiter = .forbidden, .arguments = &.{.{ .name = "SHELL", .description = "Shell", .choices = &.{.{ .value = "fish" }} }} },
        .{ .name = "shadow", .description = "Independent child options", .action = .shadow, .options = &.{
            .{ .name = "profile", .description = "Independent profile", .kind = .text },
            .{ .name = "cwd", .description = "Independent directory", .kind = .text },
        }, .relations = &.{.{ .kind = .requires, .option = "cwd", .other = "profile" }} },
    },
};

test "executable group local options never leak into a selected child" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const direct = Launcher.parse(&launcher_root, &.{ "--profile", "remote", "--", "editor", "--help", "", "--" }, &scratch, .{}).invoke;
    try std.testing.expect(direct.action == .launch);
    try std.testing.expectEqualStrings("remote", direct.option("profile").?.text);
    try std.testing.expectEqual(@as(usize, 4), direct.forwarded.len);
    for (direct.forwarded, [_][]const u8{ "editor", "--help", "", "--" }) |actual, wanted| try std.testing.expectEqualStrings(wanted, actual);
    const no_args = Launcher.parse(&launcher_root, &.{}, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("local", no_args.effectiveOption("profile").?.text);
    const before_child = Launcher.parse(&launcher_root, &.{ "--profile", "remote", "completion", "fish" }, &scratch, .{}).failure;
    try std.testing.expectEqual(cli.Code.unexpected_argument, before_child.code);
    try std.testing.expectEqual(@as(?usize, 2), before_child.index);
    try std.testing.expectEqualStrings("launcher", before_child.scope.current().name);
    try std.testing.expectEqual(cli.Code.unknown_option, Launcher.parse(&launcher_root, &.{ "completion", "fish", "--cwd", "/" }, &scratch, .{}).failure.code);
    const child = Launcher.parse(&launcher_root, &.{ "--shared", "completion", "fish" }, &scratch, .{}).invoke;
    try std.testing.expect(child.action == .completion);
    try std.testing.expect(child.option("shared") != null);
    try std.testing.expect(child.effectiveOption("profile") == null);
    try std.testing.expectEqual(cli.Code.required_by_option, Launcher.parse(&launcher_root, &.{"--shared"}, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.conflicting_options, Launcher.parse(&launcher_root, &.{ "--shared", "completion", "fish", "--trace" }, &scratch, .{}).failure.code);
    try std.testing.expect(Launcher.parse(&launcher_root, &.{ "shadow", "--profile", "child", "--cwd", "/" }, &scratch, .{}) == .invoke);
    try std.testing.expectEqual(cli.Code.required_by_option, Launcher.parse(&launcher_root, &.{ "shadow", "--cwd", "/" }, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.conflicting_options, Launcher.parse(&launcher_root, &.{ "--profile", "root", "--cwd", "/" }, &scratch, .{}).failure.code);

    const root_options = Launcher.complete(&launcher_root, &.{}, "--pr", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), root_options.candidates.len);
    const no_child = Launcher.complete(&launcher_root, &.{ "--profile", "remote" }, "comp", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 0), no_child.candidates.len);
    const child_options = Launcher.complete(&launcher_root, &.{"completion"}, "--pr", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 0), child_options.candidates.len);
    const shadow_options = Launcher.complete(&launcher_root, &.{ "shadow", "--profile", "child" }, "--cw", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), shadow_options.candidates.len);
    const child_choice = Launcher.complete(&launcher_root, &.{ "--shared", "completion" }, "fi", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), child_choice.candidates.len);

    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Launcher.writeHelp(Launcher.parse(&launcher_root, &.{"--help"}, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Launch profile; default: \"local\"; direct action only") != null);
    writer = .fixed(&bytes);
    try Launcher.writeHelp(Launcher.parse(&launcher_root, &.{ "help", "completion" }, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--profile") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--cwd") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--shared conflicts with --trace") != null);
    writer = .fixed(&bytes);
    try Launcher.writeSchema(&launcher_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"name\":\"profile\",\"short\":null,\"description\":\"Launch profile\",\"kind\":\"text\",\"value_name\":null,\"required\":false,\"inherited\":false") != null);
}

const required_launcher: Launcher.Command = .{
    .name = "launch",
    .description = "Required only for direct action",
    .action = .launch,
    .options = &.{.{ .name = "id", .description = "Initial identifier", .kind = .text, .required = true }},
    .children = &.{.{ .name = "completion", .description = "Completion", .action = .completion }},
};

test "required direct option appears only in executable usage" {
    var scratch: [8]cli.Binding = undefined;
    try std.testing.expectEqual(cli.Code.missing_option, Launcher.parse(&required_launcher, &.{}, &scratch, .{}).failure.code);
    try std.testing.expect(Launcher.parse(&required_launcher, &.{"completion"}, &scratch, .{}) == .invoke);
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Launcher.writeHelp(Launcher.parse(&required_launcher, &.{"--help"}, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "  launch --id TEXT\n  launch <COMMAND>\n") != null);
}

const Scoped = cli.Grammar(enum { scan, forward });
const scoped_root: Scoped.Command = .{
    .name = "scoped",
    .description = "Scoped input placement",
    .options = &.{
        .{ .name = "socket", .description = "Socket", .kind = .text, .required = true, .inherited = true, .prefix_only = true },
        .{ .name = "global", .description = "Global", .inherited = true },
    },
    .children = &.{
        .{ .name = "scan", .description = "Scan", .action = .scan, .delimiter = .leading, .help_standalone = true, .arguments = &.{.{ .name = "PATH", .description = "Path" }}, .options = &.{.{ .name = "flag", .description = "Flag" }} },
        .{ .name = "forward", .description = "Forward", .action = .forward, .delimiter = .leading, .forward = true },
    },
};

test "leading delimiter and standalone help count inputs in the selected scope" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    const actual = Scoped.parse(&scoped_root, &.{ "--socket", "owner", "--global", "scan", "--", "-file" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("-file", actual.argument(0).?.text);
    try std.testing.expectEqualStrings("owner", actual.option("socket").?.text);
    for ([_][]const []const u8{
        &.{ "--socket", "owner", "scan", "--global", "--", "-file" },
        &.{ "--socket", "owner", "scan", "--flag", "--", "-file" },
        &.{ "--socket", "owner", "scan", "path", "--", "-file" },
    }) |argv| try std.testing.expectEqual(cli.Code.unexpected_delimiter, Scoped.parse(&scoped_root, argv, &scratch, .{}).failure.code);
    try std.testing.expect(Scoped.parse(&scoped_root, &.{ "--socket", "owner", "scan", "--help" }, &scratch, .{}) == .help);
    try std.testing.expectEqual(cli.Code.unexpected_argument, Scoped.parse(&scoped_root, &.{ "--socket", "owner", "scan", "--flag", "--help" }, &scratch, .{}).failure.code);
    const suggestions = Scoped.complete(&scoped_root, &.{ "--socket", "owner", "scan" }, "--", &scratch, &candidates, .{}).suggestions;
    var leading = false;
    var help = false;
    for (suggestions.candidates) |candidate| {
        var buf: [64]u8 = undefined;
        var writer = std.Io.Writer.fixed(&buf);
        try candidate.writeValue(&writer);
        if (std.mem.eql(u8, writer.buffered(), "--")) leading = true;
        if (std.mem.eql(u8, writer.buffered(), "--help")) help = true;
    }
    try std.testing.expect(leading and help);
    const late = Scoped.complete(&scoped_root, &.{ "--socket", "owner", "scan", "--flag" }, "--", &scratch, &candidates, .{}).suggestions;
    for (late.candidates) |candidate| {
        var buf: [64]u8 = undefined;
        var writer = std.Io.Writer.fixed(&buf);
        try candidate.writeValue(&writer);
        try std.testing.expect(!std.mem.eql(u8, writer.buffered(), "--") and !std.mem.eql(u8, writer.buffered(), "--help"));
    }
    const forward = Scoped.parse(&scoped_root, &.{ "--socket", "owner", "forward", "--", "x", "" }, &scratch, .{}).invoke;
    try std.testing.expectEqual(@as(usize, 2), forward.forwarded.len);
    try std.testing.expectEqualStrings("", forward.forwarded[1]);
}

const Hc = cli.Grammar(enum { scan });
const hc_shape: Hc.Command = .{
    .name = "hc",
    .description = "HC shape",
    .version_options = &.{ "-v", "--version" },
    .delimiter = .forbidden,
    .children = &.{.{ .name = "debris", .description = "Debris", .children = &.{.{
        .name = "scan",
        .description = "Scan",
        .action = .scan,
        .delimiter = .forbidden,
        .options = &.{
            .{ .name = "path", .description = "Path", .kind = .text, .required = true, .max_occurrences = 12, .value_syntax = .next_literal },
            .{ .name = "json", .description = "JSON" },
        },
    }} }},
};

test "HC repeatable option shape generates exactly one help candidate" {
    var scratch: [16]cli.Binding = undefined;
    var candidates: [16]cli.Candidate = undefined;
    const s = Hc.complete(&hc_shape, &.{ "debris", "scan" }, "--", &scratch, &candidates, .{}).suggestions;
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    var records: cli.shell.Records = .{ .writer = &writer };
    for (s.candidates) |candidate| try records.writeStatic(candidate);
    try std.testing.expectEqualStrings("--path\tPath\n--json\tJSON\n--help\tShow this help\n", writer.buffered());
}

const Client = cli.Grammar(enum { server, sessions, prompt });
const client_root: Client.Command = .{
    .name = "comrade",
    .description = "Client and explicit server",
    .options = &.{.{ .name = "port", .description = "Client destination", .kind = .unsigned, .value_syntax = .next_literal, .inherited = true, .prefix_only = true, .default_value = .{ .unsigned = 18838 } }},
    .children = &.{
        .{ .name = "server", .aliases = &.{"serve"}, .description = "Foreground listener", .action = .server, .exclude_inherited = &.{"port"}, .arguments = &.{.{ .name = "PORT", .description = "Listener port", .kind = .unsigned, .min = 0 }} },
        .{ .name = "sessions", .description = "List sessions", .action = .sessions },
        .{
            .name = "prompt",
            .description = "Literal prompt",
            .action = .prompt,
            .positionals_first = true,
            .delimiter = .forbidden,
            .literal_required_positionals = true,
            .help_standalone = true,
            .arguments = &.{
                .{ .name = "ID", .description = "Session ID", .kind = .unsigned },
                .{ .name = "TEXT", .description = "Exact text" },
            },
            .options = &.{.{ .name = "instructions", .description = "Instructions", .kind = .text, .value_syntax = .next_literal }},
        },
    },
};

test "client-only prefix selects clients but never starts a server" {
    var scratch: [32]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    const client = Client.parse(&client_root, &.{ "--port", "8000", "sessions" }, &scratch, .{}).invoke;
    try std.testing.expect(client.action == .sessions);
    try std.testing.expectEqual(@as(u64, 8000), client.option("port").?.unsigned);
    try std.testing.expectEqual(@as(u64, 18838), Client.parse(&client_root, &.{"sessions"}, &scratch, .{}).invoke.effectiveOption("port").?.unsigned);
    const server = Client.parse(&client_root, &.{ "server", "8000" }, &scratch, .{}).invoke;
    try std.testing.expect(server.action == .server);
    try std.testing.expectEqual(@as(u64, 8000), server.argument(0).?.unsigned);
    try std.testing.expect(server.option("port") == null and server.effectiveOption("port") == null);
    try std.testing.expect(Client.parse(&client_root, &.{"server"}, &scratch, .{}) == .invoke);
    try std.testing.expectEqual(cli.Code.unknown_option, Client.parse(&client_root, &.{ "server", "--port", "8000" }, &scratch, .{}).failure.code);
    for ([_][]const u8{ "server", "serve" }) |child| {
        const rejected = Client.parse(&client_root, &.{ "--port", "8000", child }, &scratch, .{}).failure;
        try std.testing.expectEqual(cli.Code.unexpected_argument, rejected.code);
        try std.testing.expectEqual(@as(?usize, 2), rejected.index);
        try std.testing.expectEqualStrings("comrade", rejected.scope.current().name);
        try std.testing.expect(Client.complete(&client_root, &.{ "--port", "8000", child }, "", &scratch, &candidates, .{}) == .failure);
    }
    const prompt = Client.parse(&client_root, &.{ "--port", "8000", "prompt", "1", "--help", "--instructions", "--literal" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("--help", prompt.argument(1).?.text);
    try std.testing.expectEqualStrings("--literal", prompt.option("instructions").?.text);
    const after_port = Client.complete(&client_root, &.{ "--port", "8000" }, "s", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 1), after_port.candidates.len);
    try std.testing.expectEqualStrings("sessions", after_port.candidates[0].spelling.word);
    try std.testing.expectEqual(@as(usize, 0), Client.complete(&client_root, &.{"server"}, "--po", &scratch, &candidates, .{}).suggestions.candidates.len);
    const unbound = Client.complete(&client_root, &.{}, "serv", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqual(@as(usize, 2), unbound.candidates.len);
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Client.writeHelp(Client.parse(&client_root, &.{ "help", "server" }, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--port") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "comrade server [PORT]") != null);
    writer = .fixed(&bytes);
    try Client.writeHelp(Client.parse(&client_root, &.{"--help"}, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Foreground listener; excludes inherited --port") != null);
    writer = .fixed(&bytes);
    try Client.writeSchema(&client_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"exclude_inherited\":[\"port\"]") != null);
}

const Branch = cli.Grammar(enum { sessions, leaf, literal, ordered });
const branch_root: Branch.Command = .{
    .name = "branch",
    .description = "Subtree visibility",
    .options = &.{
        .{ .name = "port", .short = 'p', .description = "Ancestor port", .kind = .text, .inherited = true, .default_value = .{ .text = "ancestor" } },
        .{ .name = "guard", .description = "Required for sessions", .inherited = true, .required = true },
        .{ .name = "trace", .description = "Trace", .inherited = true },
    },
    .relations = &.{.{ .kind = .requires, .option = "trace", .other = "port" }},
    .children = &.{
        .{ .name = "sessions", .description = "Sessions", .action = .sessions },
        .{
            .name = "isolated",
            .description = "Isolated subtree",
            .exclude_inherited = &.{ "port", "guard" },
            .options = &.{.{ .name = "port", .short = 'p', .description = "Replacement port", .kind = .text, .inherited = true, .default_value = .{ .text = "replacement" } }},
            .relations = &.{.{ .kind = .requires, .option = "port", .other = "trace" }},
            .children = &.{
                .{ .name = "leaf", .description = "Leaf", .action = .leaf },
                .{ .name = "literal", .description = "Literal", .action = .literal, .exclude_inherited = &.{ "port", "trace" }, .literal_arguments = true, .arguments = &.{.{ .name = "TEXT", .description = "Literal" }} },
                .{ .name = "ordered", .description = "Ordered", .action = .ordered, .exclude_inherited = &.{ "port", "trace" }, .positionals_first = true, .delimiter = .forbidden, .arguments = &.{.{ .name = "TEXT", .description = "Text" }} },
            },
        },
    },
};

test "subtree exclusions remove required values defaults relations aliases and original identities" {
    var scratch: [32]cli.Binding = undefined;
    var candidates: [32]cli.Candidate = undefined;
    try std.testing.expectEqual(cli.Code.missing_option, Branch.parse(&branch_root, &.{"sessions"}, &scratch, .{}).failure.code);
    try std.testing.expectEqual(cli.Code.required_by_option, Branch.parse(&branch_root, &.{ "--guard", "--trace", "sessions" }, &scratch, .{}).failure.code);
    try std.testing.expect(Branch.parse(&branch_root, &.{ "--guard", "--trace", "--port", "client", "sessions" }, &scratch, .{}) == .invoke);
    for ([_][]const []const u8{
        &.{ "--port", "ancestor", "isolated", "leaf" },
        &.{ "-p", "ancestor", "isolated", "leaf" },
        &.{ "--guard", "isolated", "leaf" },
        &.{ "--trace", "isolated", "literal", "text" },
        &.{ "isolated", "--port", "replacement", "literal", "text" },
    }) |argv| try std.testing.expectEqual(cli.Code.unexpected_argument, Branch.parse(&branch_root, argv, &scratch, .{}).failure.code);
    const child = Branch.parse(&branch_root, &.{ "isolated", "leaf", "--trace" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("replacement", child.effectiveOption("port").?.text);
    try std.testing.expect(child.option("port") == null and child.effectiveOption("guard") == null);
    try std.testing.expectEqual(cli.Code.required_by_option, Branch.parse(&branch_root, &.{ "isolated", "leaf", "-p", "replace" }, &scratch, .{}).failure.code);
    const replacement = Branch.parse(&branch_root, &.{ "isolated", "-p", "replace", "--trace", "leaf" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("replace", replacement.option("port").?.text);
    try std.testing.expectEqual(cli.Code.unknown_option, Branch.parse(&branch_root, &.{ "isolated", "leaf", "--guard" }, &scratch, .{}).failure.code);
    const literal = Branch.parse(&branch_root, &.{ "isolated", "literal", "--port" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("--port", literal.argument(0).?.text);
    try std.testing.expect(literal.effectiveOption("port") == null and literal.effectiveOption("trace") == null);
    try std.testing.expect(Branch.parse(&branch_root, &.{ "isolated", "ordered", "value" }, &scratch, .{}) == .invoke);
    try std.testing.expectEqual(@as(usize, 0), Branch.complete(&branch_root, &.{"--guard"}, "iso", &scratch, &candidates, .{}).suggestions.candidates.len);
    try std.testing.expectEqual(@as(usize, 0), Branch.complete(&branch_root, &.{ "isolated", "--port", "replace" }, "lit", &scratch, &candidates, .{}).suggestions.candidates.len);
    try std.testing.expectEqual(@as(usize, 1), Branch.complete(&branch_root, &.{ "isolated", "leaf" }, "--po", &scratch, &candidates, .{}).suggestions.candidates.len);
    var bytes: [4096]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Branch.writeHelp(Branch.parse(&branch_root, &.{ "help", "isolated", "leaf" }, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Ancestor port") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--guard") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--trace requires --port") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--port requires --trace") != null);
    writer = .fixed(&bytes);
    try Branch.writeHelp(Branch.parse(&branch_root, &.{ "help", "isolated", "literal" }, &scratch, .{}).help, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--port") == null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "--trace") == null);
}

const AttachedLiteral = cli.Grammar(enum { capture });
const attached_literal_root: AttachedLiteral.Command = .{
    .name = "demo",
    .description = "Literal values",
    .children = &.{.{
        .name = "capture",
        .description = "Capture",
        .action = .capture,
        .options = &.{
            .{ .name = "region", .short = 'r', .description = "Rectangle", .kind = .text, .value_syntax = .literal },
            .{ .name = "grid", .description = "Grid", .kind = .unsigned, .value_syntax = .literal, .value_if_omitted = .{ .unsigned = 100 } },
            .{ .name = "label", .description = "Label", .kind = .text, .value_syntax = .literal, .value_if_omitted = .{ .text = "auto" } },
            .{ .name = "title", .description = "Title", .kind = .text },
            .{ .name = "path", .description = "Path", .kind = .text, .value_syntax = .next_literal },
            .{ .name = "quiet", .description = "Quiet" },
        },
    }},
};

test "completion and parsing agree on equals-attached values" {
    var scratch: [1]cli.Binding = undefined;
    var candidates: [4]cli.Candidate = undefined;
    for ([_][]const u8{ "--title=-2", "-r=-2", "--path=-2", "--quiet=-2" }, [_]bool{ true, true, false, false }) |token, admitted| {
        const result = AttachedLiteral.complete(&attached_literal_root, &.{"capture"}, token, &scratch, &candidates, .{}).suggestions;
        try std.testing.expectEqual(admitted, result.value != null);
        if (result.value) |request| try std.testing.expect(request.accepts(result.scope, "-2"));
        const parsed = AttachedLiteral.parse(&attached_literal_root, &.{ "capture", token }, &scratch, .{});
        if (admitted) {
            try std.testing.expect(parsed == .invoke);
        } else {
            try std.testing.expectEqual(cli.Code.unexpected_value, parsed.failure.code);
        }
    }
}

test "literal policy admits attached and separate tokens and keeps explicit defaults distinct" {
    var scratch: [16]cli.Binding = undefined;
    for ([_][]const []const u8{
        &.{ "capture", "--region", "-2,0,10,10" },
        &.{ "capture", "--region=-2,0,10,10" },
        &.{ "capture", "-r=-2,0,10,10" },
    }) |argv| {
        const parsed = AttachedLiteral.parse(&attached_literal_root, argv, &scratch, .{}).invoke;
        try std.testing.expectEqualStrings("-2,0,10,10", parsed.option("region").?.text);
    }
    const attached = AttachedLiteral.parse(&attached_literal_root, &.{ "capture", "--grid=42", "--label=--literal", "--quiet" }, &scratch, .{}).invoke;
    try std.testing.expectEqual(@as(u64, 42), attached.option("grid").?.unsigned);
    try std.testing.expectEqualStrings("--literal", attached.option("label").?.text);
    try std.testing.expect(attached.option("quiet").? == .flag);
    const empty = AttachedLiteral.parse(&attached_literal_root, &.{ "capture", "--label=" }, &scratch, .{}).invoke;
    try std.testing.expectEqualStrings("", empty.option("label").?.text);
    const omitted = AttachedLiteral.parse(&attached_literal_root, &.{ "capture", "--grid", "--quiet" }, &scratch, .{}).invoke;
    try std.testing.expectEqual(@as(u64, 100), omitted.option("grid").?.unsigned);
    for ([_][]const u8{ "--grid=", "--grid=oops", "--grid=-1" }) |arg|
        try std.testing.expectEqual(cli.Code.invalid_value, AttachedLiteral.parse(&attached_literal_root, &.{ "capture", arg, "--quiet" }, &scratch, .{}).failure.code);
    var candidates: [16]cli.Candidate = undefined;
    const result = AttachedLiteral.complete(&attached_literal_root, &.{"capture"}, "--region=-", &scratch, &candidates, .{}).suggestions;
    try std.testing.expectEqualStrings("-", result.value.?.prefix);
    try std.testing.expectEqualStrings("--region=", result.value.?.attachment);
    try std.testing.expect(result.value.?.accepts(result.scope, "-2,0,10,10"));
    const label = AttachedLiteral.complete(&attached_literal_root, &.{"capture"}, "--label=--", &scratch, &candidates, .{}).suggestions;
    try std.testing.expect(label.value.?.accepts(label.scope, "--literal"));
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try label.value.?.writeReplacement(label.scope, "--literal", &writer);
    try std.testing.expectEqualStrings("--label=--literal", writer.buffered());
    writer = .fixed(&bytes);
    try AttachedLiteral.writeSchema(&attached_literal_root, .{}, &writer);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "\"value_syntax\":\"literal\"") != null);
    writer = .fixed(&bytes);
    try AttachedLiteral.writeHelp(label.scope, &writer, .plain);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Rectangle; literal separate or equals-attached value") != null);
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "Path; separate literal value") != null);
}
