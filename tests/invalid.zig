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
    else => @compileError("unknown negative test scenario"),
};

test "invalid declaration is rejected at compile time" {
    comptime G.validate(&root);
}
