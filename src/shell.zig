//! Versioned completion transport and optional shell registration writers.
const std = @import("std");
const Candidate = @import("completion.zig").Candidate;
const Writer = std.Io.Writer;

/// Consumer-owned offline endpoint: completed argv tokens followed by one prefix.
pub const endpoint = "__cli_complete_v1";

/// Maximum records and encoded bytes in a v1 completion response.
pub const max_records = 256;
/// Includes delimiters and UTF-8 description bytes.
pub const max_bytes = 64 * 1024;

/// A bounded response of UTF-8 value<TAB>description<LF> records.
/// The writer is borrowed and never flushed; a failed write may be partial.
pub const Records = struct {
    writer: *Writer,
    count: usize = 0,
    bytes: usize = 0,

    /// Syntax, framing and budget failures happen before writing a record.
    pub const Error = error{ InvalidRecord, ResponseLimit } || Writer.Error;

    /// Write a complete replacement token, not shell code.
    pub fn write(self: *Records, value: []const u8, description: []const u8) Error!void {
        return self.writeAttached("", value, description);
    }

    /// Write an already validated dynamic value with its exact option attachment.
    /// Neither part is escaped; the receiving shell owns safe insertion.
    pub fn writeAttached(
        self: *Records,
        attachment: []const u8,
        value: []const u8,
        description: []const u8,
    ) Error!void {
        if (attachment.len == 0 and value.len == 0) return error.InvalidRecord;
        if (!validField(attachment) or !validField(value) or !validField(description)) {
            return error.InvalidRecord;
        }
        if (self.count >= max_records or self.bytes > max_bytes - 2) return error.ResponseLimit;
        var remaining = max_bytes - self.bytes - 2;
        for ([_][]const u8{ attachment, value, description }) |field| {
            if (field.len > remaining) return error.ResponseLimit;
            remaining -= field.len;
        }
        try self.writer.writeAll(attachment);
        try self.writer.writeAll(value);
        try self.writer.writeByte('\t');
        try self.writer.writeAll(description);
        try self.writer.writeByte('\n');
        self.bytes = max_bytes - remaining;
        self.count += 1;
    }

    /// Write a declared static candidate without allocating a replacement string.
    pub fn writeStatic(self: *Records, candidate: Candidate) Error!void {
        return switch (candidate.spelling) {
            .word => |word| self.write(word, candidate.description),
            .long => |word| self.writeAttached("--", word, candidate.description),
            .short => |short| self.writeAttached("-", &.{short}, candidate.description),
            .attached => |part| self.writeAttached(part.prefix, part.value, candidate.description),
        };
    }
};

/// Transport fields are valid UTF-8 without ASCII controls, DEL, C1 controls,
/// or Unicode line separators. Empty descriptions and value parts are allowed.
pub fn validField(bytes: []const u8) bool {
    const view = std.unicode.Utf8View.init(bytes) catch return false;
    var iterator = view.iterator();
    while (iterator.nextCodepoint()) |cp| {
        if (cp < 32 or (cp >= 127 and cp <= 159) or cp == 0x2028 or cp == 0x2029) return false;
    }
    return true;
}

/// Generate a sourceable Bash v1 registration for one literal executable name.
/// No profile is edited. Invalid names leave the borrowed writer untouched.
pub fn writeBash(program: []const u8, writer: *Writer) (error{InvalidProgram} || Writer.Error)!void {
    if (!validProgram(program)) return error.InvalidProgram;
    try writer.writeAll(@embedFile("bash.sh"));
    try writer.print("complete -o noquote -o nosort -F _cli_mod_complete_v1 -- {s}\n", .{program});
}

/// Generate a sourceable Fish v1 registration for one literal executable name.
/// No profile is edited. Invalid names leave the borrowed writer untouched.
pub fn writeFish(program: []const u8, writer: *Writer) (error{InvalidProgram} || Writer.Error)!void {
    if (!validProgram(program)) return error.InvalidProgram;
    try writer.writeAll(@embedFile("fish.fish"));
    try writer.print("complete -c {s} -f -k -a '(_cli_mod_fish_complete_v1 {s})'\n", .{ program, program });
}

/// Generate a sourceable Zsh v1 registration for an initialized compinit.
/// No profile is edited. Invalid names leave the borrowed writer untouched.
pub fn writeZsh(program: []const u8, writer: *Writer) (error{InvalidProgram} || Writer.Error)!void {
    if (!validProgram(program)) return error.InvalidProgram;
    try writer.writeAll(@embedFile("zsh.zsh"));
    try writer.print("compdef '_cli_mod_zsh_complete_v1 {s}' {s}\n", .{ program, program });
}

/// Generate a sourceable Nushell v1 completer for explicit closure composition.
/// Does not install an extern signature or change the global completer.
/// The Unix adapter requires Bash for bounded child response capture.
pub fn writeNu(program: []const u8, writer: *Writer) (error{InvalidProgram} || Writer.Error)!void {
    if (!validProgram(program)) return error.InvalidProgram;
    try writer.writeAll(@embedFile("nu.nu"));
    try writer.print("def \"cli-mod complete {s}\" [place: record] {{ _cli_mod_nu_complete_v1 \"{s}\" $place }}\n", .{ program, program });
}

/// Generate a native PowerShell completer for explicit sourcing.
/// Uses the PowerShell runtime's process and completion APIs, not another shell.
pub fn writePwsh(program: []const u8, writer: *Writer) (error{InvalidProgram} || Writer.Error)!void {
    if (!validProgram(program)) return error.InvalidProgram;
    try writer.writeAll(@embedFile("pwsh.ps1"));
    try writer.print("Register-ArgumentCompleter -Native -CommandName '{s}' -ScriptBlock {{ param($wordToComplete, $commandAst, $cursorPosition); Invoke-CliModCompletionV1 '{s}' $wordToComplete $commandAst $cursorPosition }}\n", .{ program, program });
}

fn validProgram(program: []const u8) bool {
    if (program.len == 0 or !std.ascii.isAlphanumeric(program[0])) return false;
    for (program) |byte| {
        if (!std.ascii.isAlphanumeric(byte) and byte != '-' and byte != '_' and byte != '.') return false;
    }
    return true;
}
