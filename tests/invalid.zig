//! Each selected declaration must fail compilation for the stated invariant.
const cli = @import("cli");
const G = cli.Grammar(enum { run });
const scenario = @import("scenario").index;

fn chain(comptime remaining: usize) G.Command {
    return if (remaining == 1)
        .{ .name = "leaf", .description = "Leaf", .action = .run }
    else
        .{ .name = "group", .description = "Group", .children = &.{chain(remaining - 1)} };
}

const default_options = [_]cli.Option{
    .{ .name = "one", .description = "One", .required = true },
    .{ .name = "two", .description = "Two", .required = true },
};

const pair_options = [_]cli.Option{
    .{ .name = "one", .description = "One", .inherited = true },
    .{ .name = "two", .description = "Two", .inherited = true },
};

const conflict_pair: cli.Relation = .{ .kind = .conflicts, .option = "one", .other = "two" };
const reverse_conflict: cli.Relation = .{ .kind = .conflicts, .option = "two", .other = "one" };
const require_pair: cli.Relation = .{ .kind = .requires, .option = "one", .other = "two" };

const root: G.Command = switch (scenario) {
    0 => .{ .name = "app", .description = "Application", .children = &.{
        .{ .name = "first", .description = "First", .action = .run, .aliases = &.{"x"} },
        .{ .name = "second", .description = "Second", .action = .run, .aliases = &.{"x"} },
    } },
    1 => .{
        .name = "app",
        .description = "Application",
        .options = &.{.{ .name = "socket", .description = "Socket", .inherited = true }},
        .children = &.{.{
            .name = "child",
            .description = "Child",
            .action = .run,
            .options = &.{.{ .name = "socket", .description = "Socket" }},
        }},
    },
    2 => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .arguments = &.{
            .{ .name = "A", .description = "First", .min = 0 },
            .{ .name = "B", .description = "Second" },
        },
    },
    3 => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .options = &.{.{ .name = "other", .description = "Other", .short = 'h' }},
    },
    4 => chain(9),
    5 => .{ .name = "app", .description = "Control\x1b[31m", .action = .run },
    6 => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .arguments = &.{.{ .name = "bad label", .description = "Label" }},
    },
    7 => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .options = &.{.{ .name = "flag", .description = "Flag", .value_name = "VALUE" }},
    },
    8 => .{ .name = "app", .description = "Application", .action = .run, .examples = &.{"app\nother"} },
    9 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .unsigned, .choices = &.{.{ .value = "one" }} },
    } },
    10 => .{ .name = "app", .description = "App", .action = .run, .arguments = &.{
        .{ .name = "VALUE", .description = "Value", .choices = &.{ .{ .value = "a" }, .{ .value = "a" } } },
    } },
    11 => .{ .name = "app", .description = "App", .action = .run, .arguments = &.{
        .{ .name = "VALUE", .description = "Value", .choices = &.{.{ .value = "a\n" }} },
    } },
    12 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .max_occurrences = 0 },
    } },
    13 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .unsigned, .default_value = .{ .text = "a" } },
    } },
    14 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .required = true, .default_value = .{ .text = "a" } },
    } },
    15 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .max_occurrences = 2, .default_value = .{ .text = "a" } },
    } },
    16 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .choices = &.{.{ .value = "b" }}, .default_value = .{ .text = "a" } },
    } },
    17 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .default_value = .{ .flag = {} } },
    } },
    18 => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{
        .{ .kind = .requires, .option = "one", .other = "missing" },
    } },
    19 => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{
        .{ .kind = .requires, .option = "one", .other = "one" },
    } },
    20 => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{ conflict_pair, reverse_conflict } },
    21 => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{ conflict_pair, require_pair } },
    22 => .{ .name = "app", .description = "App", .action = .run, .options = &default_options, .relations = &.{conflict_pair} },
    23 => .{
        .name = "app",
        .description = "App",
        .options = &pair_options,
        .relations = &.{conflict_pair},
        .children = &.{.{ .name = "run", .description = "Run", .action = .run, .relations = &.{reverse_conflict} }},
    },
    24 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .choices = cli.enumChoices(enum(u8) { _ }) },
    } },
    25 => .{ .name = "app", .description = "App", .action = .run, .version_options = &.{"-h"} },
    26 => .{ .name = "app", .description = "App", .action = .run, .version_options = &.{ "-v", "-v" } },
    27 => .{ .name = "app", .description = "App", .action = .run, .version_options = &.{"-v"}, .options = &.{
        .{ .name = "verbose", .short = 'v', .description = "Verbose" },
    } },
    28 => .{ .name = "app", .description = "App", .children = &.{
        .{ .name = "leaf", .description = "Leaf", .action = .run, .version_options = &.{"-v"} },
    } },
    29 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "flag", .description = "Flag", .value_syntax = .next_literal },
    } },
    30 => .{ .name = "app", .description = "App", .action = .run, .forward = true, .delimiter = .forbidden },
    31 => .{ .name = "app", .description = "App", .children = &.{
        .{ .name = "version", .description = "Version", .action = .run, .arguments = &.{.{ .name = "ARG", .description = "Arg" }} },
    } },
    32 => .{ .name = "app", .description = "App", .action = .run, .literal_arguments = true },
    33 => .{ .name = "app", .description = "App", .action = .run, .literal_arguments = true, .arguments = &.{
        .{ .name = "ARG", .description = "Arg" },
    }, .options = &pair_options },
    34 => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{
        .{ .name = "leaf", .description = "Leaf", .action = .run, .literal_arguments = true, .arguments = &.{
            .{ .name = "ARG", .description = "Arg" },
        } },
    } },
    35 => .{ .name = "app", .description = "App", .action = .run, .require_child = true },
    36 => .{ .name = "app", .description = "App", .action = .run, .positionals_first = true },
    37 => .{ .name = "app", .description = "App", .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .literal_required_positionals = true, .arguments = &.{.{ .name = "TEXT", .description = "Text" }} }} },
    38 => .{ .name = "app", .description = "App", .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .positionals_first = true, .literal_required_positionals = true, .help_standalone = true, .delimiter = .forbidden, .arguments = &.{.{ .name = "TEXT", .description = "Text", .min = 0 }} }} },

    39 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "grid", .description = "Grid", .kind = .unsigned, .value_if_omitted = .{ .unsigned = 100 } },
    } },
    40 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "grid", .description = "Grid", .kind = .unsigned, .value_syntax = .next_literal, .value_if_omitted = .{ .text = "100" } },
    } },
    41 => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "grid", .description = "Grid", .kind = .text, .value_syntax = .next_literal, .choices = &.{.{ .value = "a" }}, .value_if_omitted = .{ .text = "b" } },
    } },
    42 => .{ .name = "app", .description = "App", .action = .run, .options = &.{.{ .name = "seat", .description = "Seat", .inherited = true, .prefix_only = true }} },
    43 => .{ .name = "app", .description = "App", .options = &.{.{ .name = "seat", .description = "Seat", .prefix_only = true }}, .children = &.{.{ .name = "child", .description = "Child", .action = .run }} },
    44 => .{ .name = "app", .description = "App", .action = .run, .positionals_first = true, .forward = true, .delimiter = .leading, .arguments = &.{.{ .name = "TARGET", .description = "Target" }} },
    45 => .{ .name = "app", .description = "App", .action = .run, .forward = true, .delimiter = .leading, .options = &.{.{ .name = "id", .description = "ID", .required = true }} },
    46 => .{ .name = "app", .description = "App", .options = &.{.{ .name = "local", .description = "Local" }}, .children = &.{.{ .name = "child", .description = "Child", .action = .run }} },
    47 => .{ .name = "app", .description = "First\u{85}second", .action = .run },
    48 => .{ .name = "app", .description = "App", .action = .run, .options = &.{.{ .name = "path", .description = "First\u{2028}second" }} },
    49 => .{ .name = "app", .description = "App", .action = .run, .arguments = &.{.{ .name = "VALUE", .description = "First\u{2029}second", .choices = &.{.{ .value = "literal" }} }} },
    50 => .{ .name = "app", .description = "App", .action = .run, .examples = &.{"First\u{9b}second"} },
    51 => .{ .name = "app", .description = "App", .action = .run, .exclude_inherited = &.{"missing"} },
    52 => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"missing"} }} },
    53 => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{ "one", "one" } }} },
    54 => .{ .name = "app", .description = "App", .action = .run, .options = &.{.{ .name = "local", .description = "Local" }}, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"local"} }} },
    55 => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "group", .description = "Group", .exclude_inherited = &.{"one"}, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"one"} }} }} },
    56 => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"one"}, .relations = &.{conflict_pair} }} },
    else => @compileError("unknown negative test scenario"),
};

test "invalid declaration is rejected at compile time" {
    comptime G.validate(&root);
}
