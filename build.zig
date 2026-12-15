//! Exposes the library and qualifies its public interface without installing a program.
const std = @import("std");

/// Registers the cli module and the source-local and consumer tests.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const cli = b.addModule("cli", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tests = b.step("test", "Run module and consumer tests");
    const library_tests = b.addTest(.{ .root_module = cli });
    tests.dependOn(&b.addRunArtifact(library_tests).step);
    for ([_][]const u8{ "tests/consumer.zig", "tests/grammar_features.zig", "tests/introspection.zig", "tests/terminal.zig", "tests/paths.zig" }) |source| {
        const consumer = b.addTest(.{ .root_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "cli", .module = cli }},
        }) });
        tests.dependOn(&b.addRunArtifact(consumer).step);
    }
    const invalid_cases = [_][]const u8{
        "ambiguous CLI alias",
        "CLI option shadows an inherited option",
        "only the final CLI positional may be optional or repeated",
        "invalid or reserved CLI short option",
        "CLI command depth exceeds eight",
        "invalid CLI command description",
        "invalid CLI positional declaration",
        "invalid CLI option value label",
        "invalid CLI example",
        "CLI choices require text syntax",
        "duplicate CLI choice",
        "invalid CLI choice",
        "CLI option occurrence limit must be positive",
        "invalid CLI option default",
        "invalid CLI option default",
        "invalid CLI option default",
        "invalid CLI option default",
        "invalid CLI option default",
        "invalid CLI option relation",
        "invalid CLI option relation",
        "duplicate CLI option relation",
        "contradictory CLI option relation",
        "required CLI options cannot conflict",
        "duplicate CLI option relation",
        "CLI enum choices require at least one named tag",
        "invalid CLI version option",
        "duplicate CLI version option",
        "CLI root option collides with version option",
        "version options belong to the CLI root",
        "CLI flag cannot select value syntax",
        "CLI forwarding requires a delimiter",
        "CLI version topic must be a canonical executable leaf without inputs",
        "invalid CLI literal positional policy",
        "invalid CLI literal positional policy",
        "literal CLI arguments cannot inherit options",
        "CLI required child policy needs a non-executable group",
        "invalid CLI positional-first policy",
        "invalid CLI literal required positional policy",
        "invalid CLI literal required positional policy",
        "invalid CLI omitted option value",
        "invalid CLI omitted option value",
        "invalid CLI omitted option value",
        "CLI prefix-only option needs an inherited non-executable group option",
        "CLI prefix-only option needs an inherited non-executable group option",
        "CLI leading forwarding cannot require local inputs",
        "CLI leading forwarding cannot require local inputs",
        "options on a non-executable CLI group must be inherited",
        "invalid CLI command description",
        "invalid CLI option declaration",
        "invalid CLI positional declaration",
        "invalid CLI example",
        "CLI exclusion requires a visible inherited option",
        "CLI exclusion requires a visible inherited option",
        "duplicate CLI inherited option exclusion",
        "CLI exclusion requires a visible inherited option",
        "CLI exclusion requires a visible inherited option",
        "invalid CLI option relation",
    };
    for (invalid_cases, 0..) |message, index| {
        const scenario = b.addOptions();
        scenario.addOption(usize, "index", index);
        const negative = b.addTest(.{
            .name = b.fmt("invalid-grammar-{d}", .{index}),
            .root_module = b.createModule(.{
                .root_source_file = b.path("tests/invalid.zig"),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "cli", .module = cli }},
            }),
        });
        negative.root_module.addOptions("scenario", scenario);
        negative.expect_errors = .{ .contains = message };
        tests.dependOn(&negative.step);
    }
    const shell_probe = b.addExecutable(.{
        .name = "cli-mod-shell-probe",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/shell_probe.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "cli", .module = cli }},
        }),
    });
    const schema_consumer = b.addSystemCommand(&.{ "python3", "-B" });
    schema_consumer.addFileArg(b.path("tests/schema_consumer.py"));
    schema_consumer.addArtifactArg(shell_probe);
    schema_consumer.setCwd(b.path("."));
    b.step("schema-test", "Qualify a JSON-discovering external grammar consumer").dependOn(&schema_consumer.step);
    const shell_matrix = b.addSystemCommand(&.{"python3"});
    shell_matrix.addFileArg(b.path("tests/shell_matrix.py"));
    shell_matrix.addArtifactArg(shell_probe);
    shell_matrix.setCwd(b.path("."));
    b.step("shell-test", "Qualify exact invocation and completion transport in six installed shells").dependOn(&shell_matrix.step);
    const bash_pty = b.addSystemCommand(&.{ "python3", "-B" });
    bash_pty.addFileArg(b.path("tests/bash_pty.py"));
    bash_pty.addArtifactArg(shell_probe);
    bash_pty.setCwd(b.path("."));
    b.step("bash-test", "Qualify native Bash Readline completion in a private PTY").dependOn(&bash_pty.step);
    const fish_pty = b.addSystemCommand(&.{ "python3", "-B" });
    fish_pty.addFileArg(b.path("tests/fish_pty.py"));
    fish_pty.addArtifactArg(shell_probe);
    fish_pty.setCwd(b.path("."));
    b.step("fish-test", "Qualify native Fish completion queries and insertion in a private PTY").dependOn(&fish_pty.step);
    const zsh_pty = b.addSystemCommand(&.{ "python3", "-B" });
    zsh_pty.addFileArg(b.path("tests/zsh_pty.py"));
    zsh_pty.addArtifactArg(shell_probe);
    zsh_pty.setCwd(b.path("."));
    b.step("zsh-test", "Qualify native Zsh completion and insertion in a private PTY").dependOn(&zsh_pty.step);
    const nu_pty = b.addSystemCommand(&.{ "python3", "-B" });
    nu_pty.addFileArg(b.path("tests/nu_pty.py"));
    nu_pty.addArtifactArg(shell_probe);
    nu_pty.setCwd(b.path("."));
    b.step("nu-test", "Qualify native Nushell completion queries and Reedline insertion in a private PTY").dependOn(&nu_pty.step);
    const pwsh_pty = b.addSystemCommand(&.{ "python3", "-B" });
    pwsh_pty.addFileArg(b.path("tests/pwsh_pty.py"));
    pwsh_pty.addArtifactArg(shell_probe);
    pwsh_pty.setCwd(b.path("."));
    b.step("pwsh-test", "Qualify native PowerShell completion and PSReadLine insertion in a private PTY").dependOn(&pwsh_pty.step);
    const width_test = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/terminal_width.zig"),
        .target = target,
        .optimize = optimize,
    }) });
    tests.dependOn(&b.addRunArtifact(width_test).step);
    const terminal_probe = b.addExecutable(.{
        .name = "cli-mod-terminal-probe",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/terminal_probe.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "cli", .module = cli }},
        }),
    });
    const terminal_test = b.addSystemCommand(&.{ "python3", "-B" });
    terminal_test.addFileArg(b.path("tests/terminal_test.py"));
    terminal_test.addArtifactArg(terminal_probe);
    terminal_test.setCwd(b.path("."));
    const width_check = b.addSystemCommand(&.{ "python3", "-B" });
    width_check.addFileArg(b.path("tools/generate_width.py"));
    width_check.addArg("--check");
    const terminal_gate = b.step("terminal-test", "Qualify generated Unicode data and actual terminal/redirected output");
    terminal_gate.dependOn(&terminal_test.step);
    terminal_gate.dependOn(&width_check.step);
    b.default_step.dependOn(tests);
    const format = b.addFmt(.{
        .paths = &.{ b.path("build.zig"), b.path("build.zig.zon"), b.path("src"), b.path("tests") },
        .check = true,
    });
    const audit = b.step("audit", "Audit all owned Zig source in the checkout");
    const audit_command = b.addSystemCommand(&.{ "zig-audit", "check" });
    audit_command.setCwd(b.path("."));
    audit.dependOn(&audit_command.step);
    const check = b.step("check", "Run formatting, audit and tests");
    check.dependOn(&format.step);
    check.dependOn(audit);
    check.dependOn(tests);
}
