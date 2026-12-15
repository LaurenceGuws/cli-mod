//! A product-declared CLI grammar with bounded, side-effect-free argument admission.
const std = @import("std");
const presentation = @import("presentation.zig");
const completion = @import("completion.zig");

/// Optional versioned shell completion transport and registration writers.
pub const shell = @import("shell.zig");

/// Optional caller-driven bounded path completion discovery.
pub const paths = @import("paths.zig");

/// Optional machine-readable grammar discovery contract.
pub const introspection = @import("introspection.zig");

/// Independent human output primitives; no grammar or product dependency.
pub const terminal = @import("terminal.zig");

/// Explicit rendering style; plain output emits no ANSI styling.
pub const Style = terminal.Style;

/// Select a style from caller-supplied terminal and environment facts.
pub const autoStyle = terminal.autoStyle;

/// Inspect only the caller-selected stream and environment; never enable terminal modes.
pub const fileStyle = terminal.fileStyle;

/// Built-in value syntax. Product-specific meaning stays with the caller.
pub const Kind = enum { flag, text, signed, unsigned };

/// A parsed value; text borrows its original argument.
pub const Value = union(Kind) {
    flag: void,
    text: []const u8,
    signed: i64,
    unsigned: u64,

    /// Convert an admitted text value to an exact consumer-owned enum tag.
    pub fn asEnum(self: Value, comptime E: type) ?E {
        return if (self == .text) std.meta.stringToEnum(E, self.text) else null;
    }
};

/// One member of a closed text value set. Empty descriptions inherit the slot description.
pub const Choice = struct {
    value: []const u8,
    description: []const u8 = "",
};

/// Derive an immutable choice set from the exact names of a consumer-owned enum.
pub fn enumChoices(comptime E: type) []const Choice {
    const choices = comptime blk: {
        const names = @typeInfo(E).@"enum".field_names;
        if (names.len == 0) @compileError("CLI enum choices require at least one named tag");
        var values: [names.len]Choice = undefined;
        for (names, 0..) |name, i| {
            values[i] = .{ .value = name };
        }
        break :blk values;
    };
    return &choices;
}

/// A syntax relation between explicitly supplied canonical option names.
pub const Relation = struct {
    kind: enum { conflicts, requires },
    option: []const u8,
    other: []const u8,
};

/// Option value token admission. Both literal policies consume exact separate
/// tokens; literal additionally admits an explicit equals-attached value.
pub const ValueSyntax = enum { standard, next_literal, literal };

/// Delimiter placement and dash-prefixed positional admission.
pub const Delimiter = enum { anywhere, leading, forbidden };

/// Default standalone root version spellings.
pub const default_version_options: []const []const u8 = &.{ "-V", "--version" };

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
    /// Inherited group option admitted only in its declaring scope, before child selection.
    /// The binding, default and relations remain visible to descendants.
    prefix_only: bool = false,
    /// Maximum number of explicit occurrences (one by default).
    max_occurrences: usize = 1,
    /// Closed set of admissible text values; empty means unrestricted.
    choices: []const Choice = &.{},
    /// Constant fallback for an optional single-valued option, not a supplied binding.
    default_value: ?Value = null,
    /// Literal-next mode is valid only for a valued option.
    value_syntax: ValueSyntax = .standard,
    /// Explicit value for a present literal-policy option when the next token
    /// is absent or begins with "--". Unlike default_value, this binds an occurrence.
    value_if_omitted: ?Value = null,
};

/// A positional slot. Only the final slot may be optional or repeated.
pub const Argument = struct {
    name: []const u8,
    description: []const u8,
    kind: Kind = .text,
    min: usize = 1,
    max: usize = 1,
    /// Closed set of admissible text values; empty means unrestricted.
    choices: []const Choice = &.{},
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
    candidate_storage_exhausted,
    unknown_command,
    unknown_option,
    duplicate_option,
    too_many_occurrences,
    conflicting_options,
    required_by_option,
    missing_value,
    unexpected_value,
    invalid_value,
    missing_argument,
    unexpected_argument,
    missing_option,
    unexpected_delimiter,
    positional_order,
};

/// The immutable declaration associated with an admitted or unfinished value.
pub const Source = union(enum) { option: *const Option, argument: *const Argument };

/// A static completion candidate, written as one replacement token.
pub const Candidate = completion.Candidate;

/// One caller-owned scratch entry, borrowing the declaration and argv.
pub const Binding = struct {
    source: Source,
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
            /// Canonical ancestor option names removed at this child boundary.
            /// Exclusions persist through descendants; a new local declaration may reuse the spelling.
            exclude_inherited: []const []const u8 = &.{},
            arguments: []const Argument = &.{},
            forward: bool = false,
            examples: []const []const u8 = &.{},
            /// Applies here and, if both operands are inherited, in descendants.
            relations: []const Relation = &.{},
            /// Optional root-only override of standalone version option spellings.
            version_options: ?[]const []const u8 = null,
            /// Restrict the delimiter to before any explicit input in this scope, or forbid it.
            delimiter: Delimiter = .anywhere,
            /// Help is available only before any explicit inputs in this scope.
            help_standalone: bool = false,
            /// Route a child before the first positional, otherwise consume exact
            /// positional tokens, including dashes. Local help uses the help path.
            /// Root standalone help/version requests retain their meanings.
            literal_arguments: bool = false,
            /// Reject a group invocation without a selected child.
            require_child: bool = false,
            /// Leaf command requires positional arguments before options.
            /// After any option is admitted, no further positionals are accepted.
            positionals_first: bool = false,
            /// On a positional-first leaf, consume required positionals literally
            /// before option parsing. Local help is reached through the root help path.
            literal_required_positionals: bool = false,

            fn excludesInherited(self: Command, name: []const u8) bool {
                for (self.exclude_inherited) |excluded| {
                    if (eq(excluded, name)) return true;
                }
                return false;
            }

            /// Effective root version spellings (call on the root declaration).
            pub fn versionOptions(self: Command) []const []const u8 {
                return self.version_options orelse default_version_options;
            }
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

            /// Whether an option at its declaring path depth remains visible.
            /// Includes prefix-only bindings, independent of where their spelling is admitted.
            pub fn optionVisible(self: Scope, depth: usize, option: Option) bool {
                if (depth + 1 == self.len) return true;
                if (!option.inherited) return false;
                for (self.nodes[depth + 1 .. self.len]) |node| {
                    if (node.excludesInherited(option.name)) return false;
                }
                return true;
            }

            /// Whether a relation declared at this path depth applies in the
            /// selected scope. An excluded/local operand never binds a replacement option.
            pub fn relationVisible(self: Scope, depth: usize, relation: Relation) bool {
                if (depth + 1 == self.len) return true;
                var declared = self;
                declared.len = depth + 1;
                for (declared.path(), 0..) |node, owner| {
                    for (node.options) |spec| {
                        if (!eq(spec.name, relation.option) and !eq(spec.name, relation.other)) continue;
                        if (declared.optionVisible(owner, spec) and !self.optionVisible(owner, spec)) return false;
                    }
                }
                return true;
            }
        };

        /// Diagnostic contains syntax identity and index, never a copied argument value.
        pub const Failure = struct {
            code: Code,
            scope: Scope,
            index: ?usize = null,
            subject: ?[]const u8 = null,
            /// Second immutable option name for a relational syntax failure.
            related: ?[]const u8 = null,
        };

        /// A successfully parsed action, borrowing argv and caller scratch.
        pub const Invocation = struct {
            action: Action,
            scope: Scope,
            bindings: []const Binding,
            forwarded: []const []const u8 = &.{},

            /// Look up the first explicitly supplied option by its canonical name.
            pub fn option(self: Invocation, name: []const u8) ?Value {
                return self.optionAt(name, 0);
            }

            /// Look up an explicit occurrence by zero-based input order.
            pub fn optionAt(self: Invocation, name: []const u8, index: usize) ?Value {
                var at: usize = 0;
                for (self.bindings) |binding| switch (binding.source) {
                    .option => |spec| if (eq(spec.name, name)) {
                        if (at == index) return binding.value;
                        at += 1;
                    },
                    .argument => {},
                };
                return null;
            }

            /// Count explicit occurrences only; a fallback does not count.
            pub fn optionCount(self: Invocation, name: []const u8) usize {
                return countOption(self.bindings, name);
            }

            /// Return the first explicit value, otherwise the declared constant fallback.
            /// Does not create a binding or satisfy a presence relation.
            pub fn effectiveOption(self: Invocation, name: []const u8) ?Value {
                if (self.option(name)) |value| return value;
                const spec = findOptionName(&self.scope, name) orelse return null;
                return spec.default_value;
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

        /// A value-completion request, borrowing the unfinished token and declaration.
        /// The application may query its own bounded dynamic source; no callbacks run here.
        pub const ValueRequest = struct {
            source: Source,
            prefix: []const u8,
            attachment: []const u8 = "",
            literal: bool = false,
            avoid_children: bool = false,
            avoid_help: bool = false,
            max_bytes: usize,

            /// Check that a candidate can occupy this value position. Matching and
            /// ranking are product policy; this validates syntax, not prefix similarity.
            pub fn accepts(self: ValueRequest, scope: Scope, value: []const u8) bool {
                const kind = switch (self.source) {
                    .option => |spec| spec.kind,
                    .argument => |spec| spec.kind,
                };
                if (value.len > self.max_bytes or std.mem.indexOfScalar(u8, value, 0) != null) return false;
                if (convertSource(self.source, value) == null) return false;
                const literal_next = switch (self.source) {
                    .option => |spec| spec.value_syntax != .standard,
                    .argument => false,
                };
                if (self.attachment.len == 0 and self.source == .option and self.source.option.value_if_omitted != null and
                    std.mem.startsWith(u8, value, "--")) return false;
                const strict_positional = self.source == .argument and scope.current().delimiter == .leading;
                if (!self.literal and !literal_next and self.attachment.len == 0 and value.len != 0 and
                    value[0] == '-' and (strict_positional or
                    (value.len > 1 and !(kind == .signed and isDecimal(value, true))))) return false;
                if (self.avoid_children and findChild(scope.current(), value) != null) return false;
                if (self.avoid_help and (eq(value, "help") or isHelp(value) or matchesVersion(scope.path()[0], value))) return false;
                return true;
            }

            /// Write one syntax-valid dynamic replacement token, including any attached
            /// option spelling. Invalid candidates leave the writer untouched.
            pub fn writeReplacement(
                self: ValueRequest,
                scope: Scope,
                value: []const u8,
                writer: *std.Io.Writer,
            ) (error{InvalidCandidate} || std.Io.Writer.Error)!void {
                if (!self.accepts(scope, value)) return error.InvalidCandidate;
                try writer.writeAll(self.attachment);
                try writer.writeAll(value);
            }
        };

        /// Successful completion analysis. Slices borrow argv and caller scratch.
        /// No action has been selected for execution, even for a complete command.
        pub const Completion = struct {
            scope: Scope,
            bindings: []const Binding = &.{},
            candidates: []const Candidate = &.{},
            value: ?ValueRequest = null,
            forwarded: ?[]const []const u8 = null,
        };

        /// Completion never publishes an executable invocation.
        pub const CompletionResult = union(enum) { suggestions: Completion, failure: Failure };

        const ScanState = struct {
            scope: Scope,
            bindings: []const Binding,
            positional_count: usize = 0,
            // Binding index at scope selection; ancestor inputs do not consume local leading placement.
            scope_start: usize = 0,
            literal: bool = false,
            forwarded: ?[]const []const u8 = null,
            pending: ?*const Option = null,
            help_path: bool = false,
            version_alias: bool = false,
            remaining_bytes: usize,
        };
        const ScanResult = union(enum) {
            state: ScanState,
            help: Scope,
            version: Scope,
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
            const state = switch (scan(root, argv, scratch, limits, null)) {
                .state => |value| value,
                .help => |scope| return .{ .help = scope },
                .version => return .version,
                .failure => |failure| return .{ .failure = failure },
            };
            const scope = state.scope;
            const positional_count = state.positional_count;
            const command = scope.current();
            const action = command.action orelse {
                if (command.require_child) return .{ .failure = fail(scope, .missing_argument, null, "COMMAND") };
                return .{ .help = scope };
            };
            var required: usize = 0;
            for (command.arguments) |spec| {
                if (spec.min > positional_count - required) {
                    return .{ .failure = fail(scope, .missing_argument, null, spec.name) };
                }
                required += spec.min;
            }
            for (scope.path(), 0..) |node, depth| {
                for (node.options) |*spec| {
                    if (!spec.required or !scope.optionVisible(depth, spec.*)) continue;
                    if (countOption(state.bindings, spec.name) == 0) {
                        return .{ .failure = fail(scope, .missing_option, null, spec.name) };
                    }
                }
            }
            for (scope.path(), 0..) |node, depth| {
                for (node.relations) |relation| {
                    if (!scope.relationVisible(depth, relation)) continue;
                    if (relation.kind == .requires and countOption(state.bindings, relation.option) != 0 and
                        countOption(state.bindings, relation.other) == 0)
                    {
                        return .{ .failure = relationFailure(scope, .required_by_option, null, relation) };
                    }
                }
            }
            return .{ .invoke = .{
                .action = action,
                .scope = scope,
                .bindings = state.bindings,
                .forwarded = state.forwarded orelse &.{},
            } };
        }

        /// Inspect completed tokens and one unfinished token, excluding argv[0].
        /// Both storage slices are caller-owned; exhaustion returns no suggestions.
        /// The unfinished token counts toward the same admission limits as argv.
        pub fn complete(
            comptime root: *const Command,
            argv: []const []const u8,
            prefix: []const u8,
            scratch: []Binding,
            candidates: []Candidate,
            limits: Limits,
        ) CompletionResult {
            const state = switch (scan(root, argv, scratch, limits, prefix)) {
                .state => |value| value,
                .help, .version => |scope| return .{ .suggestions = .{ .scope = scope } },
                .failure => |failure| return .{ .failure = failure },
            };
            var result: Completion = .{ .scope = state.scope, .bindings = state.bindings };
            var collect: completion.Collector = .{
                .storage = candidates,
                .prefix = prefix,
                .max_bytes = state.remaining_bytes,
            };
            if (state.version_alias) {
                collect.add(.{ .spelling = .{ .long = "help" }, .description = "Show this help" });
                collect.add(.{ .spelling = .{ .short = 'h' }, .description = "Show this help" });
                return finishCompletion(result, &collect);
            }
            if (state.forwarded) |tail| {
                result.forwarded = tail;
                return .{ .suggestions = result };
            }
            var optional_pending = false;
            if (state.pending) |option| {
                result.value = .{ .source = .{ .option = option }, .prefix = prefix, .max_bytes = state.remaining_bytes };
                optional_pending = option.value_if_omitted != null and (prefix.len == 0 or eq(prefix, "-"));
                if (!optional_pending) return finishCompletion(result, &collect);
                // Only long option spellings can follow an omitted value without
                // being consumed as that option's explicit value.
            }
            const command = state.scope.current();
            const literal_required = command.literal_required_positionals and !requiredPositionalsPresent(command, state.positional_count);
            if (!literal_required and !state.literal and !state.help_path and !command.literal_arguments and
                std.mem.startsWith(u8, prefix, "-"))
            {
                if (std.mem.indexOfScalar(u8, prefix, '=')) |offset| {
                    if (findOption(&state.scope, prefix[0..offset])) |option| {
                        if (option.kind != .flag and option.value_syntax != .next_literal and optionAvailable(state, option)) {
                            result.value = .{
                                .source = .{ .option = option },
                                .prefix = prefix[offset + 1 ..],
                                .attachment = prefix[0 .. offset + 1],
                                .max_bytes = state.remaining_bytes - (offset + 1),
                            };
                        }
                    }
                    return finishCompletion(result, &collect);
                }
            }
            if (!state.literal) {
                if (!optional_pending and state.positional_count == 0) {
                    for (state.scope.current().children) |*child| {
                        if (!childAcceptsBindings(child, state.bindings)) continue;
                        var child_scope = state.scope;
                        child_scope.nodes[child_scope.len] = child;
                        child_scope.len += 1;
                        if (!state.help_path and conflict(child_scope, state.bindings, null) != null) continue;
                        collect.add(.{ .spelling = .{ .word = child.name }, .description = child.description });
                        for (child.aliases) |alias| {
                            collect.add(.{ .spelling = .{ .word = alias }, .description = child.description });
                        }
                    }
                }
                if (!state.help_path) {
                    for (state.scope.path(), 0..) |node, depth| {
                        for (node.options) |*option| {
                            if (!state.scope.optionVisible(depth, option.*) or (depth + 1 != state.scope.len and option.prefix_only)) continue;
                            if (!optionAvailable(state, option)) continue;
                            collect.add(.{ .spelling = .{ .long = option.name }, .description = option.description });
                            if (!optional_pending) {
                                if (option.short) |short| {
                                    collect.add(.{ .spelling = .{ .short = short }, .description = option.description });
                                }
                            }
                        }
                    }
                    if (!literal_required and (!command.literal_arguments or argv.len == 0) and
                        (!command.help_standalone or state.bindings.len == state.scope_start))
                    {
                        collect.add(.{ .spelling = .{ .long = "help" }, .description = "Show this help" });
                        if (!optional_pending) collect.add(.{ .spelling = .{ .short = 'h' }, .description = "Show this help" });
                    }
                    if (argv.len == 0) {
                        collect.add(.{ .spelling = .{ .word = "help" }, .description = "Show command help" });
                        for (root.versionOptions()) |spelling| {
                            collect.add(.{ .spelling = .{ .word = spelling }, .description = "Show the version" });
                        }
                    }
                    if (!command.literal_arguments and (!command.positionals_first or requiredPositionalsPresent(command, state.positional_count)) and state.scope.current().action != null and delimiterAllowed(state.scope.current(), state.bindings.len - state.scope_start) and
                        (state.scope.current().forward or positionalAt(state.scope.current(), state.positional_count) != null))
                    {
                        collect.add(.{ .spelling = .{ .word = "--" }, .description = "End option parsing" });
                    }
                }
            }
            if (!optional_pending and !state.help_path and state.scope.current().action != null) {
                if (positionalAt(state.scope.current(), state.positional_count)) |argument| {
                    if (command.positionals_first and hasNonPrefixOption(state.bindings)) return finishCompletion(result, &collect);
                    // A partial minus is useful for signed coordinates and literal text.
                    if (literal_required or state.literal or command.literal_arguments or prefix.len == 0 or prefix[0] != '-' or
                        (state.scope.current().delimiter != .leading and
                            (prefix.len == 1 or (argument.kind == .signed and isDecimal(prefix, true)))))
                    {
                        result.value = .{
                            .source = .{ .argument = argument },
                            .prefix = prefix,
                            .literal = literal_required or state.literal or command.literal_arguments,
                            .avoid_children = !state.literal and state.positional_count == 0,
                            .avoid_help = !state.literal and argv.len == 0,
                            .max_bytes = state.remaining_bytes,
                        };
                    }
                }
            }
            return finishCompletion(result, &collect);
        }

        fn finishCompletion(initial: Completion, collect: *completion.Collector) CompletionResult {
            var result = initial;
            if (result.value) |request| {
                const choices = switch (request.source) {
                    inline else => |spec| spec.choices,
                };
                if (choices.len != 0) {
                    for (choices) |choice| {
                        if (!request.accepts(result.scope, choice.value)) continue;
                        const description = if (choice.description.len != 0) choice.description else switch (request.source) {
                            inline else => |spec| spec.description,
                        };
                        collect.add(.{
                            .spelling = if (request.attachment.len == 0)
                                .{ .word = choice.value }
                            else
                                .{ .attached = .{ .prefix = request.attachment, .value = choice.value } },
                            .description = description,
                        });
                    }
                    // A closed declaration supplies its own candidates, not a dynamic request.
                    result.value = null;
                }
            }
            if (collect.overflow) return .{ .failure = fail(result.scope, .candidate_storage_exhausted, null, null) };
            result.candidates = collect.storage[0..collect.used];
            return .{ .suggestions = result };
        }

        fn optionAvailable(state: ScanState, option: *const Option) bool {
            return (!state.scope.current().positionals_first or requiredPositionalsPresent(state.scope.current(), state.positional_count)) and
                countOption(state.bindings, option.name) < option.max_occurrences and
                conflict(state.scope, state.bindings, option.name) == null;
        }

        fn requiredPositionalsPresent(command: *const Command, count: usize) bool {
            var remaining = count;
            for (command.arguments) |argument| {
                if (argument.min > remaining) return false;
                remaining -= argument.min;
            }
            return true;
        }

        fn childAcceptsBindings(child: *const Command, bindings: []const Binding) bool {
            for (bindings) |binding| {
                if (binding.source == .option) {
                    const spec = binding.source.option;
                    if (!spec.inherited or child.excludesInherited(spec.name)) return false;
                }
            }
            return true;
        }

        fn hasNonPrefixOption(bindings: []const Binding) bool {
            for (bindings) |binding| {
                if (binding.source == .option and !binding.source.option.prefix_only) return true;
            }
            return false;
        }

        fn scan(
            comptime root: *const Command,
            argv: []const []const u8,
            scratch: []Binding,
            limits: Limits,
            prefix: ?[]const u8,
        ) ScanResult {
            comptime validate(root);
            var scope: Scope = .{};
            scope.nodes[0] = root;
            scope.len = 1;
            if (argv.len > limits.tokens or (prefix != null and argv.len == limits.tokens)) return .{ .failure = fail(scope, .too_many_tokens, null, null) };
            var remaining = limits.bytes;
            for (argv, 0..) |word, index| {
                if (word.len > remaining) return .{ .failure = fail(scope, .too_many_bytes, index, null) };
                remaining -= word.len;
            }
            if (prefix) |word| {
                if (word.len > remaining) return .{ .failure = fail(scope, .too_many_bytes, argv.len, null) };
            }
            if (argv.len != 0 and matchesVersion(root, argv[0])) {
                if (argv.len == 1) {
                    if (prefix != null) {
                        if (findChild(root, "version")) |child| {
                            scope.nodes[scope.len] = child;
                            scope.len += 1;
                            return .{ .state = .{ .scope = scope, .bindings = scratch[0..0], .version_alias = true, .remaining_bytes = remaining } };
                        }
                    }
                    return .{ .version = scope };
                }
                // An explicit version command supplies the help topic for its root aliases.
                if (findChild(root, "version")) |child| {
                    scope.nodes[scope.len] = child;
                    scope.len += 1;
                    if (argv.len == 2 and isHelp(argv[1])) return .{ .help = scope };
                    return .{ .failure = fail(scope, .unexpected_argument, 1, null) };
                }
            }
            if (root.literal_arguments and argv.len == 1 and isHelp(argv[0])) {
                return .{ .help = scope };
            }
            if (argv.len != 0 and eq(argv[0], "help")) {
                for (argv[1..], 1..) |word, index| {
                    const child = findChild(scope.current(), word) orelse
                        return .{ .failure = fail(scope, .unknown_command, index, null) };
                    scope.nodes[scope.len] = child;
                    scope.len += 1;
                }
                if (prefix != null) return .{ .state = .{
                    .scope = scope,
                    .bindings = scratch[0..0],
                    .help_path = true,
                    .remaining_bytes = remaining,
                } };
                return .{ .help = scope };
            }
            var at: usize = 0;
            var used: usize = 0;
            var positional_count: usize = 0;
            var scope_start: usize = 0;
            var literal = false;
            var forwarded: ?[]const []const u8 = null;
            var pending: ?*const Option = null;
            while (at < argv.len) : (at += 1) {
                const word = argv[at];
                const command = scope.current();
                const literal_required = command.literal_required_positionals and !requiredPositionalsPresent(command, positional_count);
                if (!literal_required and !literal and !command.literal_arguments and eq(word, "--")) {
                    if (command.action == null or !delimiterAllowed(command, used - scope_start) or
                        (command.positionals_first and !requiredPositionalsPresent(command, positional_count)))
                    {
                        return .{ .failure = fail(scope, .unexpected_delimiter, at, null) };
                    }
                    if (command.forward) {
                        forwarded = argv[at + 1 ..];
                        break;
                    }
                    literal = true;
                    continue;
                }
                if (!literal_required and !literal and !command.literal_arguments and isHelp(word)) {
                    if (command.help_standalone and used != scope_start) {
                        return .{ .failure = fail(scope, .unexpected_argument, at, null) };
                    }
                    if (at + 1 != argv.len) {
                        return .{ .failure = fail(scope, .unexpected_argument, at + 1, null) };
                    }
                    return .{ .help = scope };
                }
                const positional = positionalAt(command, positional_count);
                const negative = if (positional) |spec|
                    command.delimiter != .leading and spec.kind == .signed and isDecimal(word, true)
                else
                    false;
                if (!literal_required and !literal and !command.literal_arguments and word.len != 0 and word[0] == '-' and !negative and (word.len > 1 or command.delimiter == .leading)) {
                    if (command.positionals_first and !requiredPositionalsPresent(command, positional_count)) {
                        return .{ .failure = fail(scope, .positional_order, at, null) };
                    }
                    const equals = std.mem.indexOfScalar(u8, word, '=');
                    const spelling = word[0 .. equals orelse word.len];
                    const spec = findOption(&scope, spelling) orelse
                        return .{ .failure = fail(scope, .unknown_option, at, null) };
                    if (countOption(scratch[0..used], spec.name) >= spec.max_occurrences) {
                        const code: Code = if (spec.max_occurrences == 1) .duplicate_option else .too_many_occurrences;
                        return .{ .failure = fail(scope, code, at, spec.name) };
                    }
                    if (conflict(scope, scratch[0..used], spec.name)) |relation| {
                        return .{ .failure = relationFailure(scope, .conflicting_options, at, relation) };
                    }
                    if (equals != null and spec.value_syntax == .next_literal) {
                        return .{ .failure = fail(scope, .unexpected_value, at, spec.name) };
                    }
                    const option_index = at;
                    const value: Value = if (spec.kind == .flag) blk: {
                        if (equals != null) return .{ .failure = fail(scope, .unexpected_value, at, spec.name) };
                        break :blk .{ .flag = {} };
                    } else blk: {
                        if (spec.value_if_omitted) |value| {
                            if (equals == null and (at + 1 == argv.len or std.mem.startsWith(u8, argv[at + 1], "--"))) {
                                if (at + 1 == argv.len and prefix != null and !std.mem.startsWith(u8, prefix.?, "--")) {
                                    pending = spec;
                                }
                                break :blk value;
                            }
                        }
                        const text = if (equals) |offset| word[offset + 1 ..] else next: {
                            if (at + 1 == argv.len) {
                                if (prefix != null) {
                                    pending = spec;
                                    break;
                                }
                                return .{ .failure = fail(scope, .missing_value, at, spec.name) };
                            }
                            const candidate = argv[at + 1];
                            if (spec.value_syntax == .standard and candidate.len > 1 and candidate[0] == '-' and
                                !(spec.kind == .signed and isDecimal(candidate, true)))
                            {
                                return .{ .failure = fail(scope, .missing_value, at, spec.name) };
                            }
                            at += 1;
                            break :next candidate;
                        };
                        break :blk convertSource(.{ .option = spec }, text) orelse
                            return .{ .failure = fail(scope, .invalid_value, at, spec.name) };
                    };
                    if (used == scratch.len) return .{ .failure = fail(scope, .storage_exhausted, option_index, null) };
                    scratch[used] = .{ .source = .{ .option = spec }, .value = value };
                    used += 1;
                    continue;
                }
                if (!literal and positional_count == 0) {
                    if (findChild(command, word)) |child| {
                        // Never drop an admitted option or let an excluded binding
                        // select another action, even if the spelling is redeclared there.
                        if (!childAcceptsBindings(child, scratch[0..used])) {
                            return .{ .failure = fail(scope, .unexpected_argument, at, null) };
                        }
                        scope.nodes[scope.len] = child;
                        scope.len += 1;
                        scope_start = used;
                        if (conflict(scope, scratch[0..used], null)) |relation| {
                            return .{ .failure = relationFailure(scope, .conflicting_options, at, relation) };
                        }
                        continue;
                    }
                }
                if (command.action == null) return .{ .failure = fail(scope, .unknown_command, at, null) };
                if (command.positionals_first and hasNonPrefixOption(scratch[0..used])) {
                    return .{ .failure = fail(scope, .positional_order, at, null) };
                }
                const spec = positional orelse return .{ .failure = fail(scope, .unexpected_argument, at, null) };
                const value = convertSource(.{ .argument = spec }, word) orelse
                    return .{ .failure = fail(scope, .invalid_value, at, spec.name) };
                if (used == scratch.len) return .{ .failure = fail(scope, .storage_exhausted, at, null) };
                scratch[used] = .{ .source = .{ .argument = spec }, .value = value };
                used += 1;
                positional_count += 1;
                if (command.literal_arguments) literal = true;
            }
            return .{ .state = .{
                .scope = scope,
                .bindings = scratch[0..used],
                .positional_count = positional_count,
                .scope_start = scope_start,
                .literal = literal,
                .forwarded = forwarded,
                .pending = pending,
                .remaining_bytes = remaining,
            } };
        }

        fn countOption(bindings: []const Binding, name: []const u8) usize {
            var count: usize = 0;
            for (bindings) |binding| switch (binding.source) {
                .option => |spec| if (eq(spec.name, name)) {
                    count += 1;
                },
                .argument => {},
            };
            return count;
        }

        fn conflict(scope: Scope, bindings: []const Binding, extra: ?[]const u8) ?Relation {
            for (scope.path(), 0..) |node, depth| {
                for (node.relations) |relation| {
                    if (!scope.relationVisible(depth, relation) or relation.kind != .conflicts) continue;
                    const first = countOption(bindings, relation.option) != 0 or
                        (extra != null and eq(extra.?, relation.option));
                    const second = countOption(bindings, relation.other) != 0 or
                        (extra != null and eq(extra.?, relation.other));
                    if (first and second) return relation;
                }
            }
            return null;
        }

        fn relationFailure(scope: Scope, code: Code, index: ?usize, relation: Relation) Failure {
            var failure = fail(scope, code, index, relation.option);
            failure.related = relation.other;
            return failure;
        }

        /// Describe this validated grammar as a single versioned JSON document.
        /// The supplied limits are the consumer's advertised parser budgets.
        /// The writer is borrowed; no allocation, action dispatch or flush occurs.
        pub fn writeSchema(comptime root: *const Command, limits: Limits, output: *std.Io.Writer) std.Io.Writer.Error!void {
            return introspection.write(@This(), root, limits, output);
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
            var scope: Scope = .{};
            for (parents) |parent| {
                scope.nodes[scope.len] = parent;
                scope.len += 1;
            }
            for (node.exclude_inherited, 0..) |name, i| {
                const spec = findOptionName(&scope, name) orelse @compileError("CLI exclusion requires a visible inherited option");
                if (!spec.inherited) @compileError("CLI exclusion requires a visible inherited option");
                for (node.exclude_inherited[0..i]) |previous| {
                    if (eq(name, previous)) @compileError("duplicate CLI inherited option exclusion");
                }
            }
            scope.nodes[scope.len] = node;
            scope.len += 1;
            if (node.literal_arguments) {
                if (node.action == null or node.arguments.len == 0 or node.options.len != 0 or
                    node.forward or node.delimiter != .anywhere or node.help_standalone)
                {
                    @compileError("invalid CLI literal positional policy");
                }
                for (parents, 0..) |parent, depth| {
                    for (parent.options) |option| {
                        if (scope.optionVisible(depth, option) and !option.prefix_only) @compileError("literal CLI arguments cannot inherit options");
                    }
                }
            }
            if (node.positionals_first) {
                if (node.action == null or node.children.len != 0 or node.literal_arguments or node.arguments.len == 0 or
                    (node.delimiter != .forbidden and !node.forward))
                {
                    @compileError("invalid CLI positional-first policy");
                }
                for (parents, 0..) |parent, depth| {
                    for (parent.options) |option| {
                        if (scope.optionVisible(depth, option) and !option.prefix_only) @compileError("positional-first CLI cannot inherit options");
                    }
                }
            }
            if (node.literal_required_positionals and
                (!node.positionals_first or !node.help_standalone or parents.len == 0 or
                    node.arguments.len == 0 or node.arguments[0].min == 0))
            {
                @compileError("invalid CLI literal required positional policy");
            }
            if (node.require_child and (node.action != null or node.children.len == 0)) {
                @compileError("CLI required child policy needs a non-executable group");
            }
            if (node.version_options != null and parents.len != 0) @compileError("version options belong to the CLI root");
            if (node.forward and node.delimiter == .forbidden) @compileError("CLI forwarding requires a delimiter");
            if (node.forward and node.delimiter == .leading) {
                for (node.arguments) |argument| {
                    if (argument.min != 0) @compileError("CLI leading forwarding cannot require local inputs");
                }
                for (node.options) |option| {
                    if (option.required) @compileError("CLI leading forwarding cannot require local inputs");
                }
            }
            if (parents.len == 0) {
                for (node.versionOptions(), 0..) |spelling, i| {
                    if (!validVersionOption(spelling)) @compileError("invalid CLI version option");
                    for (node.versionOptions()[0..i]) |previous| {
                        if (eq(spelling, previous)) @compileError("duplicate CLI version option");
                    }
                }
                if (findChild(node, "version")) |child| {
                    if (child.name.len != "version".len or !eq(child.name, "version") or
                        child.action == null or child.children.len != 0 or child.arguments.len != 0 or child.options.len != 0 or child.forward)
                    {
                        @compileError("CLI version topic must be a canonical executable leaf without inputs");
                    }
                }
            }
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
                if (!validName(spec.name) or eq(spec.name, "version") or !validPresentationText(spec.description)) {
                    @compileError("invalid CLI option declaration");
                }
                validateChoices(spec.kind, spec.choices);
                if (spec.kind == .flag and spec.value_syntax != .standard) @compileError("CLI flag cannot select value syntax");
                if (parents.len == 0) {
                    for (node.versionOptions()) |spelling| {
                        if ((spelling.len == 2 and spelling[1] == spec.short) or
                            (std.mem.startsWith(u8, spelling, "--") and eq(spelling[2..], spec.name)))
                        {
                            @compileError("CLI root option collides with version option");
                        }
                    }
                }
                if (spec.max_occurrences == 0) @compileError("CLI option occurrence limit must be positive");
                if (spec.default_value) |value| {
                    if (spec.required or spec.max_occurrences != 1 or spec.kind == .flag or
                        std.meta.activeTag(value) != spec.kind or
                        (value == .text and (!shell.validField(value.text) or !choiceAllows(spec.choices, value.text))))
                    {
                        @compileError("invalid CLI option default");
                    }
                }
                if (spec.value_if_omitted) |value| {
                    if (node.children.len != 0 or spec.kind == .flag or spec.value_syntax == .standard or
                        std.meta.activeTag(value) != spec.kind or
                        (value == .text and (!shell.validField(value.text) or !choiceAllows(spec.choices, value.text))))
                    {
                        @compileError("invalid CLI omitted option value");
                    }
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
                if (spec.prefix_only and (!spec.inherited or node.children.len == 0 or node.action != null)) {
                    @compileError("CLI prefix-only option needs an inherited non-executable group option");
                }
                if (node.children.len != 0 and node.action == null and !spec.inherited) {
                    @compileError("options on a non-executable CLI group must be inherited");
                }
                for (node.options[0..i]) |previous| {
                    if (optionCollision(spec, previous)) @compileError("duplicate CLI option");
                }
                for (parents, 0..) |parent, depth| {
                    for (parent.options) |previous| {
                        if (scope.optionVisible(depth, previous) and optionCollision(spec, previous)) {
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
                validateChoices(spec.kind, spec.choices);
                if (i + 1 != node.arguments.len and (spec.min != 1 or spec.max != 1)) {
                    @compileError("only the final CLI positional may be optional or repeated");
                }
            }
            for (node.relations, 0..) |relation, i| {
                if (eq(relation.option, relation.other)) @compileError("invalid CLI option relation");
                const first = findOptionName(&scope, relation.option) orelse @compileError("invalid CLI option relation");
                const second = findOptionName(&scope, relation.other) orelse @compileError("invalid CLI option relation");
                if (relation.kind == .conflicts and first.required and second.required) {
                    @compileError("required CLI options cannot conflict");
                }
                for (node.relations[0..i]) |previous| {
                    validateRelationPair(relation, previous);
                }
                for (parents, 0..) |parent, depth| {
                    for (parent.relations) |previous| {
                        if (scope.relationVisible(depth, previous)) validateRelationPair(relation, previous);
                    }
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

        fn fail(scope: Scope, code: Code, index: ?usize, subject: ?[]const u8) Failure {
            return .{
                .scope = scope,
                .code = code,
                .index = index,
                .subject = subject,
            };
        }

        fn delimiterAllowed(command: *const Command, used: usize) bool {
            return switch (command.delimiter) {
                .anywhere => true,
                .leading => used == 0,
                .forbidden => false,
            };
        }

        fn matchesVersion(root: *const Command, word: []const u8) bool {
            for (root.versionOptions()) |spelling| {
                if (eq(spelling, word)) return true;
            }
            return false;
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

        fn findOptionName(scope: *const Scope, name: []const u8) ?*const Option {
            for (scope.path(), 0..) |node, depth| {
                for (node.options) |*spec| {
                    if (!scope.optionVisible(depth, spec.*)) continue;
                    if (eq(spec.name, name)) return spec;
                }
            }
            return null;
        }

        fn findOption(scope: *const Scope, spelling: []const u8) ?*const Option {
            for (scope.path(), 0..) |node, depth| {
                for (node.options) |*spec| {
                    if (!scope.optionVisible(depth, spec.*) or (depth + 1 != scope.len and spec.prefix_only)) continue;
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
    if (eq(name, "help")) return false;
    for (name) |byte| {
        if (!std.ascii.isAlphanumeric(byte) and byte != '-' and byte != '_') return false;
    }
    return true;
}

fn isHelp(word: []const u8) bool {
    return eq(word, "-h") or eq(word, "--help");
}

fn validVersionOption(spelling: []const u8) bool {
    if (isHelp(spelling)) return false;
    if (spelling.len == 2) return spelling[0] == '-' and std.ascii.isAlphabetic(spelling[1]);
    return std.mem.startsWith(u8, spelling, "--") and validName(spelling[2..]);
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
    return text.len != 0 and shell.validField(text);
}

fn validateChoices(comptime kind: Kind, comptime choices: []const Choice) void {
    if (choices.len != 0 and kind != .text) @compileError("CLI choices require text syntax");
    for (choices, 0..) |choice, i| {
        if (choice.value.len == 0 or !shell.validField(choice.value) or !shell.validField(choice.description)) {
            @compileError("invalid CLI choice");
        }
        for (choices[0..i]) |previous| {
            if (eq(choice.value, previous.value)) @compileError("duplicate CLI choice");
        }
    }
}

fn choiceAllows(choices: []const Choice, value: []const u8) bool {
    if (choices.len == 0) return true;
    for (choices) |choice| {
        if (eq(choice.value, value)) return true;
    }
    return false;
}

fn convertSource(source: Source, text: []const u8) ?Value {
    return switch (source) {
        inline else => |spec| if (choiceAllows(spec.choices, text)) convert(spec.kind, text) else null,
    };
}

fn validateRelationPair(comptime a: Relation, comptime b: Relation) void {
    const same = eq(a.option, b.option) and eq(a.other, b.other);
    const reverse = eq(a.option, b.other) and eq(a.other, b.option);
    if (a.kind == b.kind and (same or (a.kind == .conflicts and reverse))) {
        @compileError("duplicate CLI option relation");
    }
    if (a.kind != b.kind and (same or reverse)) {
        @compileError("contradictory CLI option relation");
    }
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
