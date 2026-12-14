//! A product-declared CLI grammar with bounded, side-effect-free argument admission.
const std = @import("std");
const presentation = @import("presentation.zig");

/// Explicit rendering style; plain output emits no ANSI styling.
pub const Style = presentation.Style;

/// Select a style from caller-supplied terminal and environment facts.
pub const autoStyle = presentation.autoStyle;

/// Inspect only the caller-selected stream and environment; never enable terminal modes.
pub const fileStyle = presentation.fileStyle;

/// Built-in value syntax. Product-specific meaning stays with the caller.
pub const Kind = enum { flag, text, signed, unsigned };

/// A parsed value; text borrows its original argument.
pub const Value = union(Kind) {
    flag: void,
    text: []const u8,
    signed: i64,
    unsigned: u64,
};

/// One option. Inherited options remain visible in descendant commands.
pub const Option = struct {
    name: []const u8,
    short: ?u8 = null,
    description: []const u8,
    kind: Kind = .flag,
    /// Display-only label for a valued option; defaults to its kind.
    value_name: ?[]const u8 = null,
    required: bool = false,
    inherited: bool = false,
};

/// A positional slot. Only the final slot may be optional or repeated.
pub const Argument = struct {
    name: []const u8,
    description: []const u8,
    kind: Kind = .text,
    min: usize = 1,
    max: usize = 1,
};

/// Explicit admission budgets, including literal and forwarded arguments.
pub const Limits = struct {
    tokens: usize = 256,
    bytes: usize = 1024 * 1024,
};

/// A syntax failure, separate from product errors.
pub const Code = enum {
    too_many_tokens,
    too_many_bytes,
    storage_exhausted,
    unknown_command,
    unknown_option,
    duplicate_option,
    missing_value,
    unexpected_value,
    invalid_value,
    missing_argument,
    unexpected_argument,
    missing_option,
    unexpected_delimiter,
};

/// One caller-owned scratch entry, borrowing the declaration and argv.
pub const Binding = struct {
    source: union(enum) { option: *const Option, argument: *const Argument },
    value: Value,
};

/// Build a grammar type whose action identity belongs to the consuming product.
/// Declarations are immutable; parsing allocates nothing and performs no I/O.
pub fn Grammar(comptime Action: type) type {
    if (@typeInfo(Action) != .@"enum") @compileError("CLI actions must be an enum");
    return struct {
        /// A node may execute an action, contain subcommands, or do both.
        pub const Command = struct {
            name: []const u8,
            description: []const u8,
            aliases: []const []const u8 = &.{},
            action: ?Action = null,
            children: []const Command = &.{},
            options: []const Option = &.{},
            arguments: []const Argument = &.{},
            forward: bool = false,
            examples: []const []const u8 = &.{},
        };

        /// Canonical resolved path, including the program root.
        pub const Scope = struct {
            nodes: [8]*const Command = undefined,
            len: usize = 0,

            /// Most specific resolved command.
            pub fn current(self: Scope) *const Command {
                std.debug.assert(self.len > 0 and self.len <= self.nodes.len);
                return self.nodes[self.len - 1];
            }

            /// Borrow the canonical path from this scope.
            pub fn path(self: *const Scope) []const *const Command {
                return self.nodes[0..self.len];
            }
        };

        /// Diagnostic contains syntax identity and index, never a copied argument value.
        pub const Failure = struct {
            code: Code,
            scope: Scope,
            index: ?usize = null,
            subject: ?[]const u8 = null,
        };

        /// A successfully parsed action, borrowing argv and caller scratch.
        pub const Invocation = struct {
            action: Action,
            scope: Scope,
            bindings: []const Binding,
            forwarded: []const []const u8 = &.{},

            /// Look up a supplied option by its canonical declaration name.
            pub fn option(self: Invocation, name: []const u8) ?Value {
                for (self.bindings) |binding| switch (binding.source) {
                    .option => |spec| if (eq(spec.name, name)) return binding.value,
                    .argument => {},
                };
                return null;
            }

            /// Look up an admitted positional by its zero-based order.
            pub fn argument(self: Invocation, index: usize) ?Value {
                var at: usize = 0;
                for (self.bindings) |binding| switch (binding.source) {
                    .option => {},
                    .argument => {
                        if (at == index) return binding.value;
                        at += 1;
                    },
                };
                return null;
            }
        };

        /// Offline requests and failed invocations cannot be mistaken for execution.
        pub const Result = union(enum) {
            help: Scope,
            version,
            invoke: Invocation,
            failure: Failure,
        };

        /// Parse argv excluding argv[0]. Scratch may be modified on failure; only an
        /// invoke result publishes bindings. Reusing scratch invalidates that result.
        pub fn parse(
            comptime root: *const Command,
            argv: []const []const u8,
            scratch: []Binding,
            limits: Limits,
        ) Result {
            comptime validate(root);
            var scope: Scope = .{};
            scope.nodes[0] = root;
            scope.len = 1;
            if (argv.len > limits.tokens) return fail(scope, .too_many_tokens, null, null);
            var remaining = limits.bytes;
            for (argv, 0..) |word, index| {
                if (word.len > remaining) return fail(scope, .too_many_bytes, index, null);
                remaining -= word.len;
            }
            if (argv.len == 1 and (eq(argv[0], "--version") or eq(argv[0], "-V"))) {
                return .version;
            }
            if (argv.len != 0 and eq(argv[0], "help")) {
                for (argv[1..], 1..) |word, index| {
                    const child = findChild(scope.current(), word) orelse
                        return fail(scope, .unknown_command, index, null);
                    scope.nodes[scope.len] = child;
                    scope.len += 1;
                }
                return .{ .help = scope };
            }
            var at: usize = 0;
            var used: usize = 0;
            var positional_count: usize = 0;
            var literal = false;
            var forwarded: []const []const u8 = &.{};
            while (at < argv.len) : (at += 1) {
                const word = argv[at];
                const command = scope.current();
                if (!literal and eq(word, "--")) {
                    if (command.action == null) {
                        return fail(scope, .unexpected_delimiter, at, null);
                    }
                    if (command.forward) {
                        forwarded = argv[at + 1 ..];
                        break;
                    }
                    literal = true;
                    continue;
                }
                if (!literal and (eq(word, "-h") or eq(word, "--help"))) {
                    if (at + 1 != argv.len) {
                        return fail(scope, .unexpected_argument, at + 1, null);
                    }
                    return .{ .help = scope };
                }
                const positional = positionalAt(command, positional_count);
                const negative = if (positional) |spec|
                    spec.kind == .signed and isDecimal(word, true)
                else
                    false;
                if (!literal and word.len > 1 and word[0] == '-' and !negative) {
                    const equals = std.mem.indexOfScalar(u8, word, '=');
                    const spelling = word[0 .. equals orelse word.len];
                    const spec = findOption(&scope, spelling) orelse
                        return fail(scope, .unknown_option, at, null);
                    for (scratch[0..used]) |binding| switch (binding.source) {
                        .option => |previous| if (previous == spec) {
                            return fail(scope, .duplicate_option, at, spec.name);
                        },
                        .argument => {},
                    };
                    const option_index = at;
                    const value: Value = if (spec.kind == .flag) blk: {
                        if (equals != null) return fail(scope, .unexpected_value, at, spec.name);
                        break :blk .{ .flag = {} };
                    } else blk: {
                        const text = if (equals) |offset| word[offset + 1 ..] else next: {
                            if (at + 1 == argv.len) {
                                return fail(scope, .missing_value, at, spec.name);
                            }
                            const candidate = argv[at + 1];
                            if (candidate.len > 1 and candidate[0] == '-' and
                                !(spec.kind == .signed and isDecimal(candidate, true)))
                            {
                                return fail(scope, .missing_value, at, spec.name);
                            }
                            at += 1;
                            break :next candidate;
                        };
                        break :blk convert(spec.kind, text) orelse
                            return fail(scope, .invalid_value, at, spec.name);
                    };
                    if (used == scratch.len) return fail(scope, .storage_exhausted, option_index, null);
                    scratch[used] = .{ .source = .{ .option = spec }, .value = value };
                    used += 1;
                    continue;
                }
                if (!literal and positional_count == 0) {
                    if (findChild(command, word)) |child| {
                        scope.nodes[scope.len] = child;
                        scope.len += 1;
                        continue;
                    }
                }
                if (command.action == null) return fail(scope, .unknown_command, at, null);
                const spec = positional orelse return fail(scope, .unexpected_argument, at, null);
                const value = convert(spec.kind, word) orelse
                    return fail(scope, .invalid_value, at, spec.name);
                if (used == scratch.len) return fail(scope, .storage_exhausted, at, null);
                scratch[used] = .{ .source = .{ .argument = spec }, .value = value };
                used += 1;
                positional_count += 1;
            }
            const command = scope.current();
            const action = command.action orelse return .{ .help = scope };
            var required: usize = 0;
            for (command.arguments) |spec| {
                if (spec.min > positional_count - required) {
                    return fail(scope, .missing_argument, null, spec.name);
                }
                required += spec.min;
            }
            for (scope.path(), 0..) |node, depth| {
                for (node.options) |*spec| {
                    if (!spec.required or (depth + 1 != scope.len and !spec.inherited)) continue;
                    for (scratch[0..used]) |binding| switch (binding.source) {
                        .option => |seen| if (seen == spec) break,
                        .argument => {},
                    } else return fail(scope, .missing_option, null, spec.name);
                }
            }
            return .{ .invoke = .{
                .action = action,
                .scope = scope,
                .bindings = scratch[0..used],
                .forwarded = forwarded,
            } };
        }

        /// Write help for a parser-resolved scope without allocating or flushing.
        /// The caller owns the writer and selects plain or ANSI presentation.
        pub fn writeHelp(scope: Scope, output: *std.Io.Writer, style: Style) std.Io.Writer.Error!void {
            return presentation.writeHelp(@This(), scope, output, style);
        }

        /// Write a parser failure and contextual help hint without echoing argv.
        /// The caller owns flushing, stream selection and exit status.
        pub fn writeDiagnostic(
            failure: Failure,
            output: *std.Io.Writer,
            style: Style,
        ) std.Io.Writer.Error!void {
            return presentation.writeDiagnostic(@This(), failure, output, style);
        }

        /// Validate immutable declarations at compile time, independently of parsing.
        pub fn validate(comptime root: *const Command) void {
            @setEvalBranchQuota(200_000);
            validateNode(root, &.{});
        }

        fn validateNode(comptime node: *const Command, comptime parents: []const *const Command) void {
            if (parents.len >= 8) @compileError("CLI command depth exceeds eight");
            if (!validName(node.name)) @compileError("invalid CLI command name");
            if (!validPresentationText(node.description)) @compileError("invalid CLI command description");
            for (node.examples) |example| {
                if (!validPresentationText(example)) @compileError("invalid CLI example");
            }
            if (node.action == null and node.children.len == 0) @compileError("empty CLI command");
            if (node.action == null and (node.arguments.len != 0 or node.forward)) {
                @compileError("non-executable CLI group cannot accept arguments");
            }
            for (node.aliases, 0..) |alias, i| {
                if (!validName(alias) or eq(alias, node.name)) @compileError("invalid CLI alias");
                for (node.aliases[0..i]) |previous| {
                    if (eq(alias, previous)) @compileError("duplicate CLI alias");
                }
            }
            for (node.options, 0..) |spec, i| {
                if (!validName(spec.name) or !validPresentationText(spec.description)) {
                    @compileError("invalid CLI option declaration");
                }
                if (spec.value_name) |label| {
                    if (spec.kind == .flag or !validLabel(label)) {
                        @compileError("invalid CLI option value label");
                    }
                }
                if (spec.short) |short| {
                    if (!std.ascii.isAlphabetic(short) or short == 'h' or short == 'V') {
                        @compileError("invalid or reserved CLI short option");
                    }
                }
                if (node.children.len != 0 and !spec.inherited) {
                    @compileError("options on a CLI group must be inherited");
                }
                for (node.options[0..i]) |previous| {
                    if (optionCollision(spec, previous)) @compileError("duplicate CLI option");
                }
                for (parents) |parent| {
                    for (parent.options) |previous| {
                        if (previous.inherited and optionCollision(spec, previous)) {
                            @compileError("CLI option shadows an inherited option");
                        }
                    }
                }
            }
            for (node.arguments, 0..) |spec, i| {
                if (!validLabel(spec.name) or !validPresentationText(spec.description) or spec.kind == .flag or
                    spec.max == 0 or spec.min > spec.max)
                {
                    @compileError("invalid CLI positional declaration");
                }
                if (i + 1 != node.arguments.len and (spec.min != 1 or spec.max != 1)) {
                    @compileError("only the final CLI positional may be optional or repeated");
                }
            }
            for (node.children, 0..) |*child, i| {
                for (node.children[0..i]) |*previous| {
                    if (commandMatches(previous, child.name) or commandMatches(child, previous.name)) {
                        @compileError("ambiguous CLI command name or alias");
                    }
                    for (child.aliases) |alias| {
                        if (commandMatches(previous, alias)) @compileError("ambiguous CLI alias");
                    }
                }
                validateNode(child, parents ++ &[_]*const Command{node});
            }
        }

        fn fail(scope: Scope, code: Code, index: ?usize, subject: ?[]const u8) Result {
            return .{ .failure = .{
                .scope = scope,
                .code = code,
                .index = index,
                .subject = subject,
            } };
        }

        fn commandMatches(command: *const Command, word: []const u8) bool {
            if (eq(command.name, word)) return true;
            for (command.aliases) |alias| {
                if (eq(alias, word)) return true;
            }
            return false;
        }

        fn findChild(command: *const Command, word: []const u8) ?*const Command {
            for (command.children) |*child| {
                if (commandMatches(child, word)) return child;
            }
            return null;
        }

        fn findOption(scope: *const Scope, spelling: []const u8) ?*const Option {
            for (scope.path(), 0..) |node, depth| {
                for (node.options) |*spec| {
                    if (depth + 1 != scope.len and !spec.inherited) continue;
                    if (std.mem.startsWith(u8, spelling, "--") and eq(spelling[2..], spec.name)) {
                        return spec;
                    }
                    if (spelling.len == 2 and spelling[1] == spec.short) return spec;
                }
            }
            return null;
        }

        fn positionalAt(command: *const Command, index: usize) ?*const Argument {
            if (command.arguments.len == 0) return null;
            const last = command.arguments.len - 1;
            if (index < last) return &command.arguments[index];
            return if (index - last < command.arguments[last].max) &command.arguments[last] else null;
        }
    };
}

fn eq(left: []const u8, right: []const u8) bool {
    return std.mem.eql(u8, left, right);
}

fn validName(name: []const u8) bool {
    if (name.len == 0 or !std.ascii.isAlphanumeric(name[0])) return false;
    if (eq(name, "help") or eq(name, "version")) return false;
    for (name) |byte| {
        if (!std.ascii.isAlphanumeric(byte) and byte != '-' and byte != '_') return false;
    }
    return true;
}

fn validLabel(label: []const u8) bool {
    if (label.len == 0) return false;
    for (label) |byte| {
        if (byte < 33 or byte > 126 or std.mem.indexOfScalar(u8, "[]<>|", byte) != null) {
            return false;
        }
    }
    return true;
}

fn validPresentationText(text: []const u8) bool {
    if (text.len == 0 or !std.unicode.utf8ValidateSlice(text)) return false;
    for (text) |byte| {
        if (byte < 32 or byte == 127) return false;
    }
    return true;
}

fn optionCollision(a: Option, b: Option) bool {
    return eq(a.name, b.name) or (a.short != null and a.short == b.short);
}

fn isDecimal(text: []const u8, signed: bool) bool {
    if (text.len == 0) return false;
    const start: usize = if (signed and text[0] == '-') 1 else 0;
    if (start == text.len) return false;
    for (text[start..]) |byte| {
        if (!std.ascii.isDigit(byte)) return false;
    }
    return true;
}

fn convert(kind: Kind, text: []const u8) ?Value {
    return switch (kind) {
        .flag => null,
        .text => .{ .text = text },
        .signed => if (isDecimal(text, true))
            .{ .signed = std.fmt.parseInt(i64, text, 10) catch return null }
        else
            null,
        .unsigned => if (isDecimal(text, false))
            .{ .unsigned = std.fmt.parseInt(u64, text, 10) catch return null }
        else
            null,
    };
}

test "numeric syntax is exact and bounded" {
    const expect = std.testing.expectEqual;
    try expect(@as(?Value, null), convert(.unsigned, "-1"));
    try expect(@as(?Value, null), convert(.signed, "1_0"));
    try expect(@as(?Value, null), convert(.signed, "+1"));
    try expect(@as(?Value, null), convert(.signed, "9223372036854775808"));
    try expect(@as(?Value, null), convert(.unsigned, "18446744073709551616"));
    try expect(std.math.minInt(i64), convert(.signed, "-9223372036854775808").?.signed);
    try expect(std.math.maxInt(u64), convert(.unsigned, "18446744073709551615").?.unsigned);
    try expect(@as(usize, 0), convert(.text, "").?.text.len);
}
