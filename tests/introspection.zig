//! Qualifies the public discovery document without accessing product state.
const std = @import("std");
const cli = @import("cli");
const fixture = @import("fixture.zig");

const G = cli.Grammar(enum { internal_execution_route });
const Deep = cli.Grammar(enum { leaf });
const rich: G.Command = .{
    .name = "demo",
    .description = "Résumé \"quoted\" \\ literal",
    .action = .internal_execution_route,
    .aliases = &.{"d"},
    .arguments = &.{.{ .name = "MODE", .description = "Operating mode", .min = 0, .max = 3, .choices = &.{
        .{ .value = "two words", .description = "Two words" },
        .{ .value = "日本語" },
    } }},
    .options = &.{
        .{ .name = "profile", .short = 'p', .description = "Profile", .kind = .text, .choices = cli.enumChoices(enum { linear, smooth }), .default_value = .{ .text = "linear" } },
        .{ .name = "tag", .description = "Label", .kind = .text, .max_occurrences = 3 },
        .{ .name = "offset", .description = "Offset", .kind = .signed, .default_value = .{ .signed = std.math.minInt(i64) } },
        .{ .name = "limit", .description = "Limit", .kind = .unsigned, .default_value = .{ .unsigned = std.math.maxInt(u64) } },
        .{ .name = "duration", .description = "Duration", .kind = .unsigned, .default_value = .{ .unsigned = 300 } },
        .{ .name = "stdout", .description = "Binary output" },
        .{ .name = "file", .description = "Output file", .kind = .text, .value_name = "PATH" },
    },
    .relations = &.{
        .{ .kind = .conflicts, .option = "file", .other = "stdout" },
        .{ .kind = .requires, .option = "tag", .other = "profile" },
    },
    .examples = &.{"demo --profile=smooth"},
    .forward = true,
};

test "v1 schema is exact, deterministic, lossless and excludes action identity" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try G.writeSchema(&rich, .{ .tokens = 64, .bytes = 8192 }, &writer);
    const expected =
        \\{"schema":"cli-mod/grammar/v1","limits":{"tokens":64,"bytes":8192},"syntax":{"help_command":"help","help_options":["-h","--help"],"version_options":["-V","--version"],"delimiter":"--","long_option_prefix":"--","short_option_prefix":"-","attached_value_separator":"=","separate_values":true,"bundled_short_options":false,"concatenated_short_values":false},"commands":[{"path":["demo"],"description":"Résumé \"quoted\" \\ literal","aliases":["d"],"executable":true,"forward":true,"examples":["demo --profile=smooth"],"options":[{"name":"profile","short":"p","description":"Profile","kind":"text","value_name":null,"required":false,"inherited":false,"max_occurrences":1,"choices":[{"value":"linear","description":""},{"value":"smooth","description":""}],"default_value":"linear"},{"name":"tag","short":null,"description":"Label","kind":"text","value_name":null,"required":false,"inherited":false,"max_occurrences":3,"choices":[],"default_value":null},{"name":"offset","short":null,"description":"Offset","kind":"signed","value_name":null,"required":false,"inherited":false,"max_occurrences":1,"choices":[],"default_value":"-9223372036854775808"},{"name":"limit","short":null,"description":"Limit","kind":"unsigned","value_name":null,"required":false,"inherited":false,"max_occurrences":1,"choices":[],"default_value":"18446744073709551615"},{"name":"duration","short":null,"description":"Duration","kind":"unsigned","value_name":null,"required":false,"inherited":false,"max_occurrences":1,"choices":[],"default_value":300},{"name":"stdout","short":null,"description":"Binary output","kind":"flag","value_name":null,"required":false,"inherited":false,"max_occurrences":1,"choices":[],"default_value":null},{"name":"file","short":null,"description":"Output file","kind":"text","value_name":"PATH","required":false,"inherited":false,"max_occurrences":1,"choices":[],"default_value":null}],"arguments":[{"name":"MODE","description":"Operating mode","kind":"text","min":0,"max":3,"choices":[{"value":"two words","description":"Two words"},{"value":"日本語","description":""}]}],"relations":[{"kind":"conflicts","option":"file","other":"stdout"},{"kind":"requires","option":"tag","other":"profile"}]}]}
        \\
    ;
    try std.testing.expectEqualStrings(expected, writer.buffered());
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "internal_execution_route") == null);
    var again: [8192]u8 = undefined;
    var second = std.Io.Writer.fixed(&again);
    try G.writeSchema(&rich, .{ .tokens = 64, .bytes = 8192 }, &second);
    try std.testing.expectEqualStrings(writer.buffered(), second.buffered());

    const decoded = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, writer.buffered(), .{});
    defer decoded.deinit();
    try std.testing.expectEqualStrings(cli.introspection.schema, decoded.value.object.get("schema").?.string);
    const node = decoded.value.object.get("commands").?.array.items[0].object;
    try std.testing.expectEqualStrings(rich.description, node.get("description").?.string);
    try std.testing.expectEqualStrings("18446744073709551615", node.get("options").?.array.items[3].object.get("default_value").?.string);
}

test "schema walks canonical paths in declaration order without flattening inherited declarations" {
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try fixture.G.writeSchema(&fixture.root, .{}, &writer);
    const parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, writer.buffered(), .{});
    defer parsed.deinit();
    const commands = parsed.value.object.get("commands").?.array.items;
    try std.testing.expectEqual(@as(usize, 7), commands.len);
    const paths = [_][]const []const u8{
        &.{"desk"},
        &.{ "desk", "apps" },
        &.{ "desk", "window" },
        &.{ "desk", "window", "status" },
        &.{ "desk", "window", "focus" },
        &.{ "desk", "capture" },
        &.{ "desk", "launch" },
    };
    for (commands, paths) |entry, expected| {
        const path = entry.object.get("path").?.array.items;
        try std.testing.expectEqual(expected.len, path.len);
        for (path, expected) |segment, name| {
            try std.testing.expectEqualStrings(name, segment.string);
        }
    }
    const root_option = commands[0].object.get("options").?.array.items[0].object;
    try std.testing.expect(root_option.get("inherited").?.bool);
    try std.testing.expectEqualStrings("s", root_option.get("short").?.string);
    try std.testing.expectEqual(@as(usize, 0), commands[2].object.get("options").?.array.items.len);
    try std.testing.expect(!commands[2].object.get("executable").?.bool);
    try std.testing.expectEqualStrings("win", commands[2].object.get("aliases").?.array.items[0].string);
    try std.testing.expectEqualStrings("f", commands[4].object.get("aliases").?.array.items[0].string);
    const focus_options = commands[4].object.get("options").?.array.items;
    try std.testing.expectEqual(@as(usize, 3), focus_options.len);
    try std.testing.expect(focus_options[0].object.get("required").?.bool);
    try std.testing.expect(commands[6].object.get("forward").?.bool);
}

test "schema supports the full declared depth and propagates output failures" {
    const root = comptime chain(8);
    var bytes: [8192]u8 = undefined;
    var writer = std.Io.Writer.fixed(&bytes);
    try Deep.writeSchema(&root, .{ .tokens = 0, .bytes = 0 }, &writer);
    const decoded = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, writer.buffered(), .{});
    defer decoded.deinit();
    const nodes = decoded.value.object.get("commands").?.array.items;
    try std.testing.expectEqual(@as(usize, 8), nodes.len);
    try std.testing.expectEqual(@as(usize, 8), nodes[7].object.get("path").?.array.items.len);
    try std.testing.expectEqualStrings("leaf", nodes[7].object.get("path").?.array.items[7].string);
    try std.testing.expectEqual(@as(i64, 0), decoded.value.object.get("limits").?.object.get("tokens").?.integer);

    var tiny: [16]u8 = undefined;
    var limited = std.Io.Writer.fixed(&tiny);
    try std.testing.expectError(error.WriteFailed, Deep.writeSchema(&root, .{}, &limited));
    var failing: std.Io.Writer = .failing;
    try std.testing.expectError(error.WriteFailed, Deep.writeSchema(&root, .{}, &failing));
}

fn chain(comptime remaining: usize) Deep.Command {
    return if (remaining == 1)
        .{ .name = "leaf", .description = "Leaf", .action = .leaf }
    else
        .{ .name = "group", .description = "Group", .children = &.{chain(remaining - 1)} };
}
