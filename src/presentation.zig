//! Writer-based human help and diagnostics. No terminal discovery or allocation.
const std = @import("std");
const cli = @import("root.zig");
const Writer = std.Io.Writer;
const Error = Writer.Error;
const label_width = 24;

/// ANSI styling is explicit; plain output adds no escape sequences.
pub const Style = enum { plain, ansi };

/// Resolve automatic color from caller-provided facts without reading the host.
/// Nonempty NO_COLOR, missing/dumb TERM and nonterminal writers select plain.
pub fn autoStyle(is_terminal: bool, no_color: ?[]const u8, term: ?[]const u8) Style {
    if (!is_terminal) return .plain;
    if (no_color) |value| {
        if (value.len != 0) return .plain;
    }
    const terminal = term orelse return .plain;
    if (terminal.len == 0 or std.mem.eql(u8, terminal, "dumb")) return .plain;
    return .ansi;
}

/// Select automatic styling for a caller-selected file without changing its mode.
/// Redirection, disabled color or a terminal without ANSI support selects plain.
pub fn fileStyle(
    file: std.Io.File,
    io: std.Io,
    environ: *const std.process.Environ.Map,
) std.Io.Cancelable!Style {
    if (autoStyle(true, environ.get("NO_COLOR"), environ.get("TERM")) == .plain) return .plain;
    if (!try file.isTty(io) or !try file.supportsAnsiEscapeCodes(io)) return .plain;
    return .ansi;
}

/// Render the canonical path and declarations selected by a successful parse.
/// All output is borrowed; writer failures propagate without retry or flush.
pub fn writeHelp(
    comptime G: type,
    scope: G.Scope,
    w: *Writer,
    style: Style,
) Error!void {
    const command = scope.current();
    try w.print("{s}\n", .{command.description});
    if (scope.len > 1 and command.aliases.len != 0) {
        try w.writeAll("Aliases: ");
        for (command.aliases, 0..) |alias, i| {
            if (i != 0) try w.writeAll(", ");
            try w.writeAll(alias);
        }
        try w.writeByte('\n');
    }
    try section(w, style, "Usage:");
    if (command.action != null) try usage(G, scope, w, style, false);
    if (command.children.len != 0) try usage(G, scope, w, style, true);

    if (command.children.len != 0) {
        try section(w, style, "Commands:");
        for (command.children) |child| {
            try beginLabel(w, style);
            try w.writeAll(child.name);
            var width = child.name.len;
            for (child.aliases) |alias| {
                try w.print(", {s}", .{alias});
                width += 2 + alias.len;
            }
            try endLabel(w, style, width);
            try w.print("{s}\n", .{child.description});
        }
    }

    if (command.arguments.len != 0) {
        try section(w, style, "Arguments:");
        for (command.arguments) |argument| {
            try beginLabel(w, style);
            try w.writeAll(argument.name);
            try endLabel(w, style, argument.name.len);
            try w.writeAll(argument.description);
            std.debug.assert(argument.kind != .flag);
            switch (argument.kind) {
                .text, .flag => {},
                .signed => try w.writeAll("; signed integer"),
                .unsigned => try w.writeAll("; unsigned integer"),
            }
            try writeChoices(w, argument.choices);
            if (argument.min == 0 and argument.max == 1) {
                try w.writeAll("; optional");
            } else if (argument.min != 1 or argument.max != 1) {
                try w.print("; {d} to {d} values", .{ argument.min, argument.max });
            }
            try w.writeByte('\n');
        }
    }

    try section(w, style, "Options:");
    for (scope.path(), 0..) |node, depth| {
        for (node.options) |option| {
            const inherited = depth + 1 != scope.len;
            if (!inherited or option.inherited) try optionRow(w, style, option, inherited);
        }
    }
    try simpleRow(w, style, "-h, --help", "Show this help");
    if (scope.len == 1) try simpleRow(w, style, "-V, --version", "Show the version");

    var has_relations = false;
    for (scope.path()) |node| {
        if (node.relations.len != 0 and !has_relations) {
            try section(w, style, "Constraints:");
            has_relations = true;
        }
        for (node.relations) |relation| {
            try w.print("  --{s} {s} --{s}\n", .{
                relation.option,
                if (relation.kind == .conflicts) "conflicts with" else "requires",
                relation.other,
            });
        }
    }

    if (command.examples.len != 0) {
        try section(w, style, "Examples:");
        for (command.examples) |example| try w.print("  {s}\n", .{example});
    }
    if (command.children.len != 0) {
        try w.writeAll("\nUse ");
        const root_scope = scope.path()[0];
        try w.print("{s} help", .{root_scope.name});
        for (scope.path()[1..]) |node| try w.print(" {s}", .{node.name});
        try w.writeAll(" COMMAND for command-specific help.\n");
    }
    if (command.forward) {
        try w.writeAll("\nArguments after -- are forwarded unchanged.\n");
    } else if (command.arguments.len != 0) {
        try w.writeAll("\nUse -- before literal positional arguments that begin with a dash.\n");
        if (command.children.len != 0) {
            try w.writeAll("Use -- to bypass subcommand matching.\n");
        }
    }
}

/// Render a syntax failure from the parser. No offending argv bytes are read.
/// The subject is an immutable declaration label, not an argument value.
pub fn writeDiagnostic(
    comptime G: type,
    failure: G.Failure,
    w: *Writer,
    style: Style,
) Error!void {
    if (style == .ansi) try w.writeAll("\x1b[1;31m");
    try w.writeAll("error:");
    if (style == .ansi) try w.writeAll("\x1b[0m");
    const message: []const u8 = switch (failure.code) {
        .too_many_tokens => "too many arguments",
        .too_many_bytes => "argument byte budget exceeded",
        .storage_exhausted => "caller-provided binding storage exhausted",
        .candidate_storage_exhausted => "caller-provided completion storage exhausted",
        .unknown_command => "unknown command",
        .unknown_option => "unknown option",
        .duplicate_option => "duplicate option",
        .too_many_occurrences => "too many occurrences of option",
        .conflicting_options => "conflicting options",
        .required_by_option => "option",
        .missing_value => "missing value for option",
        .unexpected_value => "unexpected value for option",
        .invalid_value => "invalid value for",
        .missing_argument => "missing required argument",
        .unexpected_argument => "unexpected argument",
        .missing_option => "missing required option",
        .unexpected_delimiter => "unexpected delimiter",
    };
    try w.print(" {s}", .{message});
    if (failure.subject) |subject| {
        const prefix: []const u8 = switch (failure.code) {
            .duplicate_option, .too_many_occurrences, .conflicting_options, .required_by_option, .missing_value, .unexpected_value, .missing_option => "--",
            else => "",
        };
        try w.print(" {s}{s}", .{ prefix, subject });
    }
    if (failure.related) |related| {
        try w.print(" {s} --{s}", .{ if (failure.code == .conflicting_options) "and" else "requires", related });
    }
    if (failure.index) |index| try w.print(" (argv[{d}])", .{index});
    try w.writeByte('\n');
    switch (failure.code) {
        .too_many_tokens, .too_many_bytes, .storage_exhausted, .candidate_storage_exhausted => {},
        else => {
            try w.writeAll("  See: ");
            try path(G, failure.scope, w, style);
            try w.writeAll(" --help\n");
        },
    }
}

fn section(w: *Writer, style: Style, name: []const u8) Error!void {
    try w.writeByte('\n');
    if (style == .ansi) try w.writeAll("\x1b[1m");
    try w.writeAll(name);
    if (style == .ansi) try w.writeAll("\x1b[0m");
    try w.writeByte('\n');
}

fn path(comptime G: type, scope: G.Scope, w: *Writer, style: Style) Error!void {
    if (style == .ansi) try w.writeAll("\x1b[36m");
    for (scope.path(), 0..) |node, i| {
        if (i != 0) try w.writeByte(' ');
        try w.writeAll(node.name);
    }
    if (style == .ansi) try w.writeAll("\x1b[0m");
}

fn usage(comptime G: type, scope: G.Scope, w: *Writer, style: Style, group: bool) Error!void {
    const command = scope.current();
    try w.writeAll("  ");
    try path(G, scope, w, style);
    var optional = false;
    for (scope.path(), 0..) |node, depth| {
        for (node.options) |option| {
            if (depth + 1 != scope.len and !option.inherited) continue;
            if (!option.required) {
                optional = true;
                continue;
            }
            try w.print(" --{s}", .{option.name});
            if (option.kind != .flag) try w.print(" {s}", .{valueName(option)});
        }
    }
    if (optional) try w.writeAll(" [OPTIONS]");
    if (group) {
        try w.writeAll(" <COMMAND>\n");
        return;
    }
    for (command.arguments) |argument| {
        try w.writeByte(' ');
        if (argument.min == 0) try w.writeByte('[');
        try w.writeAll(argument.name);
        if (argument.max > 1) try w.writeAll("...");
        if (argument.min == 0) try w.writeByte(']');
    }
    if (command.forward) try w.writeAll(" [-- ARGV...]");
    try w.writeByte('\n');
}

fn valueName(option: cli.Option) []const u8 {
    return option.value_name orelse switch (option.kind) {
        .flag => "",
        .text => "TEXT",
        .signed => "INT",
        .unsigned => "UINT",
    };
}

fn beginLabel(w: *Writer, style: Style) Error!void {
    try w.writeAll("  ");
    if (style == .ansi) try w.writeAll("\x1b[36m");
}

fn endLabel(w: *Writer, style: Style, width: usize) Error!void {
    if (style == .ansi) try w.writeAll("\x1b[0m");
    if (width <= label_width) {
        try w.splatByteAll(' ', label_width - width + 2);
    } else {
        try w.writeByte('\n');
        try w.splatByteAll(' ', label_width + 4);
    }
}

fn simpleRow(w: *Writer, style: Style, label: []const u8, description: []const u8) Error!void {
    try beginLabel(w, style);
    try w.writeAll(label);
    try endLabel(w, style, label.len);
    try w.print("{s}\n", .{description});
}

fn optionRow(w: *Writer, style: Style, option: cli.Option, inherited: bool) Error!void {
    try beginLabel(w, style);
    var width = 2 + option.name.len;
    if (option.short) |short| {
        try w.print("-{c}, ", .{short});
        width += 4;
    }
    try w.print("--{s}", .{option.name});
    if (option.kind != .flag) {
        const label = valueName(option);
        try w.print(" {s}", .{label});
        width += 1 + label.len;
    }
    try endLabel(w, style, width);
    try w.writeAll(option.description);
    try writeChoices(w, option.choices);
    if (option.max_occurrences > 1) try w.print("; up to {d} occurrences", .{option.max_occurrences});
    if (option.default_value) |value| {
        try w.writeAll("; default: ");
        std.debug.assert(value != .flag);
        switch (value) {
            .flag => {},
            .text => |text| try std.json.Stringify.value(text, .{}, w),
            .signed => |number| try w.print("{d}", .{number}),
            .unsigned => |number| try w.print("{d}", .{number}),
        }
    }
    if (option.required) try w.writeAll("; required");
    if (inherited) try w.writeAll("; inherited");
    try w.writeByte('\n');
}

fn writeChoices(w: *Writer, choices: []const cli.Choice) Error!void {
    if (choices.len == 0) return;
    try w.writeAll("; choices: ");
    for (choices, 0..) |choice, i| {
        if (i != 0) try w.writeAll(", ");
        try std.json.Stringify.value(choice.value, .{}, w);
    }
}
