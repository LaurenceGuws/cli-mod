//! Shared declaration for the module consumer and external shell proof.
const cli = @import("cli");

/// Fixture action identity.
pub const Action = enum { picker, app, status, focus, capture, launch };
/// Fixture grammar type.
pub const G = cli.Grammar(Action);
/// The shared test declaration, never a product command tree.
pub const root: G.Command = .{
    .name = "desk",
    .description = "Desktop control",
    .action = .picker,
    .arguments = &.{.{ .name = "APP", .description = "Application name", .min = 0, .max = 4 }},
    .options = &.{.{ .name = "socket", .short = 's', .description = "Endpoint", .kind = .text, .value_name = "PATH", .inherited = true }},
    .children = &.{
        .{ .name = "apps", .description = "Open an application", .action = .app, .arguments = &.{
            .{ .name = "APP", .description = "Application name", .max = 4 },
        } },
        .{ .name = "window", .aliases = &.{"win"}, .description = "Window commands", .children = &.{
            .{ .name = "status", .description = "Inspect windows", .action = .status },
            .{ .name = "focus", .aliases = &.{"f"}, .description = "Focus a window", .action = .focus, .examples = &.{"desk window focus 42 --agent operator"}, .arguments = &.{
                .{ .name = "ID", .description = "Window ID", .kind = .unsigned },
            }, .options = &.{
                .{ .name = "agent", .short = 'a', .description = "Agent name", .kind = .text, .value_name = "NAME", .required = true },
                .{ .name = "warp", .description = "Warp pointer" },
                .{ .name = "x", .description = "Signed coordinate", .kind = .signed },
            } },
        } },
        .{ .name = "capture", .description = "Capture a region", .action = .capture, .arguments = &.{
            .{ .name = "X", .description = "Signed coordinate", .kind = .signed },
        }, .options = &.{
            .{ .name = "format", .description = "Image encoding", .kind = .text, .choices = &.{
                .{ .value = "ppm", .description = "Portable pixmap" },
                .{ .value = "png", .description = "Portable network graphics" },
            }, .default_value = .{ .text = "ppm" } },
            .{ .name = "grid", .description = "Grid spacing", .kind = .unsigned, .value_syntax = .next_literal, .value_if_omitted = .{ .unsigned = 100 } },
        } },
        .{ .name = "launch", .description = "Forward exact application arguments", .action = .launch, .forward = true, .exclude_inherited = &.{"socket"} },
    },
};
