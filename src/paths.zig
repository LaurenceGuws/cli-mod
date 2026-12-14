//! Optional bounded filesystem discovery for caller-owned completion policy.
const std = @import("std");
const shell = @import("shell.zig");

/// Caller-selected path discovery policy. Paths use Unix slash spelling.
pub const Options = struct {
    /// Restrict ordinary files, never directory navigation.
    file_suffix: ?[]const u8 = null,
    /// Omit ordinary files entirely, before consuming result capacity.
    directories_only: bool = false,
    /// When false, hidden entries require a dot-prefixed basename.
    include_hidden: bool = false,
    /// Resolve symlink entries; the explicitly typed parent is always opened normally.
    follow_symlinks: bool = false,
    /// Maximum directory entries examined before refusing the entire result.
    max_entries: usize = 16384,
};

/// A complete literal replacement path and its directory/file distinction.
/// Value borrows the caller's byte storage, not an iterator entry.
pub const Match = struct {
    value: []const u8,
    directory: bool,
};

/// List one explicitly selected parent directory, without recursion or file reads.
/// Preserve the typed path prefix (including absolute paths and redundant slashes).
/// Results are bytewise sorted. Missing parents yield an empty result; other
/// I/O and capacity failures return no published slice. Caller owns both buffers.
/// Only UTF-8 names representable by the completion wire are returned.
pub fn collect(
    io: std.Io,
    cwd: std.Io.Dir,
    prefix: []const u8,
    matches: []Match,
    storage: []u8,
    options: Options,
) ![]const Match {
    if (prefix.len >= std.Io.Dir.max_path_bytes or !shell.validField(prefix)) return error.InvalidPathPrefix;
    const split = if (std.mem.lastIndexOfScalar(u8, prefix, '/')) |index| index + 1 else 0;
    const parent = if (split == 0) "." else prefix[0..split];
    const name_prefix = prefix[split..];
    const directory = cwd.openDir(io, parent, .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir => return matches[0..0],
        else => return err,
    };
    defer directory.close(io);
    var iterator = directory.iterateAssumeFirstIteration();
    var visited: usize = 0;
    var count: usize = 0;
    var used: usize = 0;
    while (try iterator.next(io)) |entry| {
        if (visited == options.max_entries) return error.PathEntryLimit;
        visited += 1;
        if (!std.mem.startsWith(u8, entry.name, name_prefix)) continue;
        if (!options.include_hidden and !std.mem.startsWith(u8, name_prefix, ".") and
            std.mem.startsWith(u8, entry.name, ".")) continue;
        if (!shell.validField(entry.name)) continue;
        var kind = entry.kind;
        if (kind == .unknown or (kind == .sym_link and options.follow_symlinks)) {
            const stat = directory.statFile(io, entry.name, .{ .follow_symlinks = options.follow_symlinks }) catch |err| switch (err) {
                error.FileNotFound, error.NotDir, error.SymLinkLoop => continue,
                else => return err,
            };
            kind = stat.kind;
        }
        if (kind != .directory and kind != .file) continue;
        if (kind == .file) {
            if (options.directories_only) continue;
            if (options.file_suffix) |suffix| {
                if (!std.mem.endsWith(u8, entry.name, suffix)) continue;
            }
        }
        const is_directory = kind == .directory;
        const length = split + entry.name.len + @as(usize, @intFromBool(is_directory));
        if (length >= std.Io.Dir.max_path_bytes) continue;
        if (count == matches.len) return error.PathMatchLimit;
        if (length > storage.len - used) return error.PathStorageExhausted;
        const value = storage[used .. used + length];
        @memcpy(value[0..split], prefix[0..split]);
        @memcpy(value[split .. split + entry.name.len], entry.name);
        if (is_directory) value[length - 1] = '/';
        matches[count] = .{ .value = value, .directory = is_directory };
        count += 1;
        used += length;
    }
    std.mem.sort(Match, matches[0..count], {}, lessThan);
    return matches[0..count];
}

fn lessThan(_: void, a: Match, b: Match) bool {
    return std.mem.order(u8, a.value, b.value) == .lt;
}
