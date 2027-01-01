//! Each selected declaration must fail compilation for the stated invariant.
const cli = @import("cli");
const G = cli.Grammar(enum { run });
/// Named compile failures; each field requires a matching declaration below.
pub const cases = .{
    .alias_collision = "ambiguous CLI alias",
    .inherited_shadow = "CLI option shadows an inherited option",
    .optional_before_required = "only the final CLI positional may be optional or repeated",
    .reserved_short = "invalid or reserved CLI short option",
    .excessive_depth = "CLI command depth exceeds eight",
    .description_escape = "invalid CLI command description",
    .positional_label = "invalid CLI positional declaration",
    .flag_value_label = "invalid CLI option value label",
    .example_newline = "invalid CLI example",
    .numeric_choices = "CLI choices require text syntax",
    .duplicate_choice = "duplicate CLI choice",
    .choice_newline = "invalid CLI choice",
    .zero_occurrences = "CLI option occurrence limit must be positive",
    .default_wrong_kind = "invalid CLI option default",
    .default_required = "invalid CLI option default",
    .default_repeated = "invalid CLI option default",
    .default_outside_choices = "invalid CLI option default",
    .flag_default = "invalid CLI option default",
    .missing_relation_target = "invalid CLI option relation",
    .self_relation = "invalid CLI option relation",
    .duplicate_conflict = "duplicate CLI option relation",
    .conflicting_requirement = "contradictory CLI option relation",
    .required_conflict = "required CLI options cannot conflict",
    .inherited_conflict = "duplicate CLI option relation",
    .empty_enum = "CLI enum choices require at least one named tag",
    .reserved_version = "invalid CLI version option",
    .duplicate_version = "duplicate CLI version option",
    .version_collision = "CLI root option collides with version option",
    .child_version = "version options belong to the CLI root",
    .flag_value_syntax = "CLI flag cannot select value syntax",
    .forward_no_delimiter = "CLI forwarding requires a delimiter",
    .version_with_arguments = "CLI version topic must be a canonical executable leaf without inputs",
    .literal_without_arguments = "invalid CLI literal positional policy",
    .literal_with_options = "invalid CLI literal positional policy",
    .literal_inherits_options = "literal CLI arguments cannot inherit options",
    .executable_requires_child = "CLI required child policy needs a non-executable group",
    .positional_first_without_arguments = "invalid CLI positional-first policy",
    .literal_required_order = "invalid CLI literal required positional policy",
    .optional_literal = "invalid CLI literal required positional policy",
    .omitted_without_literal = "invalid CLI omitted option value",
    .omitted_wrong_kind = "invalid CLI omitted option value",
    .omitted_outside_choices = "invalid CLI omitted option value",
    .prefix_on_leaf = "CLI prefix-only option needs an inherited non-executable group option",
    .prefix_not_inherited = "CLI prefix-only option needs an inherited non-executable group option",
    .leading_required_argument = "CLI leading forwarding cannot require local inputs",
    .leading_required_option = "CLI leading forwarding cannot require local inputs",
    .noninherited_group_option = "options on a non-executable CLI group must be inherited",
    .description_nel = "invalid CLI command description",
    .option_line_separator = "invalid CLI option declaration",
    .argument_paragraph_separator = "invalid CLI positional declaration",
    .example_csi = "invalid CLI example",
    .root_exclusion = "CLI exclusion requires a visible inherited option",
    .missing_exclusion = "CLI exclusion requires a visible inherited option",
    .duplicate_exclusion = "duplicate CLI inherited option exclusion",
    .local_exclusion = "CLI exclusion requires a visible inherited option",
    .repeated_exclusion = "CLI exclusion requires a visible inherited option",
    .excluded_relation = "invalid CLI option relation",
};
const Case = @import("std").meta.FieldEnum(@TypeOf(cases));
const scenario = @field(Case, @import("scenario").name);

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
    .alias_collision => .{ .name = "app", .description = "Application", .children = &.{
        .{ .name = "first", .description = "First", .action = .run, .aliases = &.{"x"} },
        .{ .name = "second", .description = "Second", .action = .run, .aliases = &.{"x"} },
    } },
    .inherited_shadow => .{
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
    .optional_before_required => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .arguments = &.{
            .{ .name = "A", .description = "First", .min = 0 },
            .{ .name = "B", .description = "Second" },
        },
    },
    .reserved_short => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .options = &.{.{ .name = "other", .description = "Other", .short = 'h' }},
    },
    .excessive_depth => chain(9),
    .description_escape => .{ .name = "app", .description = "Control\x1b[31m", .action = .run },
    .positional_label => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .arguments = &.{.{ .name = "bad label", .description = "Label" }},
    },
    .flag_value_label => .{
        .name = "app",
        .description = "Application",
        .action = .run,
        .options = &.{.{ .name = "flag", .description = "Flag", .value_name = "VALUE" }},
    },
    .example_newline => .{ .name = "app", .description = "Application", .action = .run, .examples = &.{"app\nother"} },
    .numeric_choices => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .unsigned, .choices = &.{.{ .value = "one" }} },
    } },
    .duplicate_choice => .{ .name = "app", .description = "App", .action = .run, .arguments = &.{
        .{ .name = "VALUE", .description = "Value", .choices = &.{ .{ .value = "a" }, .{ .value = "a" } } },
    } },
    .choice_newline => .{ .name = "app", .description = "App", .action = .run, .arguments = &.{
        .{ .name = "VALUE", .description = "Value", .choices = &.{.{ .value = "a\n" }} },
    } },
    .zero_occurrences => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .max_occurrences = 0 },
    } },
    .default_wrong_kind => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .unsigned, .default_value = .{ .text = "a" } },
    } },
    .default_required => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .required = true, .default_value = .{ .text = "a" } },
    } },
    .default_repeated => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .max_occurrences = 2, .default_value = .{ .text = "a" } },
    } },
    .default_outside_choices => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .choices = &.{.{ .value = "b" }}, .default_value = .{ .text = "a" } },
    } },
    .flag_default => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .default_value = .{ .flag = {} } },
    } },
    .missing_relation_target => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{
        .{ .kind = .requires, .option = "one", .other = "missing" },
    } },
    .self_relation => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{
        .{ .kind = .requires, .option = "one", .other = "one" },
    } },
    .duplicate_conflict => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{ conflict_pair, reverse_conflict } },
    .conflicting_requirement => .{ .name = "app", .description = "App", .action = .run, .options = &pair_options, .relations = &.{ conflict_pair, require_pair } },
    .required_conflict => .{ .name = "app", .description = "App", .action = .run, .options = &default_options, .relations = &.{conflict_pair} },
    .inherited_conflict => .{
        .name = "app",
        .description = "App",
        .options = &pair_options,
        .relations = &.{conflict_pair},
        .children = &.{.{ .name = "run", .description = "Run", .action = .run, .relations = &.{reverse_conflict} }},
    },
    .empty_enum => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "value", .description = "Value", .kind = .text, .choices = cli.enumChoices(enum(u8) { _ }) },
    } },
    .reserved_version => .{ .name = "app", .description = "App", .action = .run, .version_options = &.{"-h"} },
    .duplicate_version => .{ .name = "app", .description = "App", .action = .run, .version_options = &.{ "-v", "-v" } },
    .version_collision => .{ .name = "app", .description = "App", .action = .run, .version_options = &.{"-v"}, .options = &.{
        .{ .name = "verbose", .short = 'v', .description = "Verbose" },
    } },
    .child_version => .{ .name = "app", .description = "App", .children = &.{
        .{ .name = "leaf", .description = "Leaf", .action = .run, .version_options = &.{"-v"} },
    } },
    .flag_value_syntax => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "flag", .description = "Flag", .value_syntax = .next_literal },
    } },
    .forward_no_delimiter => .{ .name = "app", .description = "App", .action = .run, .forward = true, .delimiter = .forbidden },
    .version_with_arguments => .{ .name = "app", .description = "App", .children = &.{
        .{ .name = "version", .description = "Version", .action = .run, .arguments = &.{.{ .name = "ARG", .description = "Arg" }} },
    } },
    .literal_without_arguments => .{ .name = "app", .description = "App", .action = .run, .literal_arguments = true },
    .literal_with_options => .{ .name = "app", .description = "App", .action = .run, .literal_arguments = true, .arguments = &.{
        .{ .name = "ARG", .description = "Arg" },
    }, .options = &pair_options },
    .literal_inherits_options => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{
        .{ .name = "leaf", .description = "Leaf", .action = .run, .literal_arguments = true, .arguments = &.{
            .{ .name = "ARG", .description = "Arg" },
        } },
    } },
    .executable_requires_child => .{ .name = "app", .description = "App", .action = .run, .require_child = true },
    .positional_first_without_arguments => .{ .name = "app", .description = "App", .action = .run, .positionals_first = true },
    .literal_required_order => .{ .name = "app", .description = "App", .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .literal_required_positionals = true, .arguments = &.{.{ .name = "TEXT", .description = "Text" }} }} },
    .optional_literal => .{ .name = "app", .description = "App", .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .positionals_first = true, .literal_required_positionals = true, .help_standalone = true, .delimiter = .forbidden, .arguments = &.{.{ .name = "TEXT", .description = "Text", .min = 0 }} }} },

    .omitted_without_literal => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "grid", .description = "Grid", .kind = .unsigned, .value_if_omitted = .{ .unsigned = 100 } },
    } },
    .omitted_wrong_kind => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "grid", .description = "Grid", .kind = .unsigned, .value_syntax = .next_literal, .value_if_omitted = .{ .text = "100" } },
    } },
    .omitted_outside_choices => .{ .name = "app", .description = "App", .action = .run, .options = &.{
        .{ .name = "grid", .description = "Grid", .kind = .text, .value_syntax = .next_literal, .choices = &.{.{ .value = "a" }}, .value_if_omitted = .{ .text = "b" } },
    } },
    .prefix_on_leaf => .{ .name = "app", .description = "App", .action = .run, .options = &.{.{ .name = "seat", .description = "Seat", .inherited = true, .prefix_only = true }} },
    .prefix_not_inherited => .{ .name = "app", .description = "App", .options = &.{.{ .name = "seat", .description = "Seat", .prefix_only = true }}, .children = &.{.{ .name = "child", .description = "Child", .action = .run }} },
    .leading_required_argument => .{ .name = "app", .description = "App", .action = .run, .positionals_first = true, .forward = true, .delimiter = .leading, .arguments = &.{.{ .name = "TARGET", .description = "Target" }} },
    .leading_required_option => .{ .name = "app", .description = "App", .action = .run, .forward = true, .delimiter = .leading, .options = &.{.{ .name = "id", .description = "ID", .required = true }} },
    .noninherited_group_option => .{ .name = "app", .description = "App", .options = &.{.{ .name = "local", .description = "Local" }}, .children = &.{.{ .name = "child", .description = "Child", .action = .run }} },
    .description_nel => .{ .name = "app", .description = "First\u{85}second", .action = .run },
    .option_line_separator => .{ .name = "app", .description = "App", .action = .run, .options = &.{.{ .name = "path", .description = "First\u{2028}second" }} },
    .argument_paragraph_separator => .{ .name = "app", .description = "App", .action = .run, .arguments = &.{.{ .name = "VALUE", .description = "First\u{2029}second", .choices = &.{.{ .value = "literal" }} }} },
    .example_csi => .{ .name = "app", .description = "App", .action = .run, .examples = &.{"First\u{9b}second"} },
    .root_exclusion => .{ .name = "app", .description = "App", .action = .run, .exclude_inherited = &.{"missing"} },
    .missing_exclusion => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"missing"} }} },
    .duplicate_exclusion => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{ "one", "one" } }} },
    .local_exclusion => .{ .name = "app", .description = "App", .action = .run, .options = &.{.{ .name = "local", .description = "Local" }}, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"local"} }} },
    .repeated_exclusion => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "group", .description = "Group", .exclude_inherited = &.{"one"}, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"one"} }} }} },
    .excluded_relation => .{ .name = "app", .description = "App", .options = &pair_options, .children = &.{.{ .name = "leaf", .description = "Leaf", .action = .run, .exclude_inherited = &.{"one"}, .relations = &.{conflict_pair} }} },
};

test "invalid declaration is rejected at compile time" {
    comptime G.validate(&root);
}
