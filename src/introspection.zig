//! Versioned machine discovery of immutable grammar declarations, not product state.
const std = @import("std");
const cli = @import("root.zig");
const Json = std.json.Stringify;
const Error = std.Io.Writer.Error;

/// Stable schema identity for the grammar document.
pub const schema = "cli-mod/grammar/v1";
/// Optional consumer-owned offline endpoint; intercept only an exact standalone request.
pub const endpoint = "__cli_describe_v1";

/// Emit one compact JSON document and LF, using the supplied parser input limits.
/// No allocation, runtime discovery, action identity, flushing or dispatch occurs here.
/// The caller owns the writer, output budget, endpoint routing and error handling.
pub fn write(
    comptime G: type,
    comptime root: *const G.Command,
    limits: cli.Limits,
    writer: *std.Io.Writer,
) Error!void {
    comptime G.validate(root);
    var json: Json = .{
        .writer = writer,
        .options = .{ .emit_nonportable_numbers_as_strings = true },
    };
    try json.beginObject();
    try json.objectField("schema");
    try json.write(schema);
    try json.objectField("limits");
    try json.write(.{ .tokens = limits.tokens, .bytes = limits.bytes });
    try json.objectField("syntax");
    try json.write(.{
        .help_command = "help",
        .help_options = [_][]const u8{ "-h", "--help" },
        .version_options = root.versionOptions(),
        .delimiter = "--",
        .long_option_prefix = "--",
        .short_option_prefix = "-",
        .attached_value_separator = "=",
        .separate_values = true,
        .bundled_short_options = false,
        .concatenated_short_values = false,
    });
    try json.objectField("commands");
    try json.beginArray();
    var path: [8][]const u8 = undefined;
    try command(G, root, &path, 0, &json);
    try json.endArray();
    try json.endObject();
    try writer.writeByte('\n');
}

fn command(comptime G: type, node: *const G.Command, path: *[8][]const u8, depth: usize, json: *Json) Error!void {
    std.debug.assert(depth < path.len);
    path[depth] = node.name;
    try json.beginObject();
    try json.objectField("path");
    try json.write(path[0 .. depth + 1]);
    try json.objectField("description");
    try json.write(node.description);
    try json.objectField("aliases");
    try json.write(node.aliases);
    try json.objectField("executable");
    try json.write(node.action != null);
    try json.objectField("forward");
    try json.write(node.forward);
    if (node.delimiter != .anywhere) {
        try json.objectField("delimiter_policy");
        try json.write(@tagName(node.delimiter));
    }
    if (node.help_standalone) {
        try json.objectField("help_standalone");
        try json.write(true);
    }
    if (node.literal_arguments) {
        try json.objectField("literal_arguments");
        try json.write(true);
    }
    if (node.positionals_first) {
        try json.objectField("positionals_first");
        try json.write(true);
    }
    if (node.literal_required_positionals) {
        try json.objectField("literal_required_positionals");
        try json.write(true);
    }
    if (node.require_child) {
        try json.objectField("require_child");
        try json.write(true);
    }
    if (node.exclude_inherited.len != 0) {
        try json.objectField("exclude_inherited");
        try json.write(node.exclude_inherited);
    }
    try json.objectField("examples");
    try json.write(node.examples);
    try json.objectField("options");
    try json.beginArray();
    for (node.options) |option| {
        try json.beginObject();
        try json.objectField("name");
        try json.write(option.name);
        try json.objectField("short");
        if (option.short) |short| {
            const label = [1]u8{short};
            try json.write(label[0..]);
        } else {
            try json.write(null);
        }
        try json.objectField("description");
        try json.write(option.description);
        try json.objectField("kind");
        try json.write(@tagName(option.kind));
        try json.objectField("value_name");
        try json.write(option.value_name);
        try json.objectField("required");
        try json.write(option.required);
        try json.objectField("inherited");
        try json.write(option.inherited);
        if (option.prefix_only) {
            try json.objectField("prefix_only");
            try json.write(true);
        }
        try json.objectField("max_occurrences");
        try json.write(option.max_occurrences);
        try json.objectField("choices");
        try choices(option.choices, json);
        if (option.value_syntax != .standard) {
            try json.objectField("value_syntax");
            try json.write(@tagName(option.value_syntax));
        }
        if (option.value_if_omitted) |value| {
            try json.objectField("value_if_omitted");
            switch (value) {
                .flag => try json.write(null),
                .text => |text| try json.write(text),
                .signed => |number| try json.write(number),
                .unsigned => |number| try json.write(number),
            }
        }
        try json.objectField("default_value");
        if (option.default_value) |value| {
            std.debug.assert(value != .flag);
            switch (value) {
                .flag => try json.write(null),
                .text => |text| try json.write(text),
                .signed => |number| try json.write(number),
                .unsigned => |number| try json.write(number),
            }
        } else {
            try json.write(null);
        }
        try json.endObject();
    }
    try json.endArray();
    try json.objectField("arguments");
    try json.beginArray();
    for (node.arguments) |argument| {
        try json.beginObject();
        try json.objectField("name");
        try json.write(argument.name);
        try json.objectField("description");
        try json.write(argument.description);
        try json.objectField("kind");
        try json.write(@tagName(argument.kind));
        try json.objectField("min");
        try json.write(argument.min);
        try json.objectField("max");
        try json.write(argument.max);
        try json.objectField("choices");
        try choices(argument.choices, json);
        try json.endObject();
    }
    try json.endArray();
    try json.objectField("relations");
    try json.beginArray();
    for (node.relations) |relation| {
        try json.write(.{
            .kind = @tagName(relation.kind),
            .option = relation.option,
            .other = relation.other,
        });
    }
    try json.endArray();
    try json.endObject();
    for (node.children) |*child| {
        try command(G, child, path, depth + 1, json);
    }
}

fn choices(values: []const cli.Choice, json: *Json) Error!void {
    try json.beginArray();
    for (values) |choice| {
        try json.write(.{ .value = choice.value, .description = choice.description });
    }
    try json.endArray();
}
