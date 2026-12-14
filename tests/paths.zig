//! Independent path discovery tests; no command grammar or shell evaluation.
const std = @import("std");
const paths = @import("cli").paths;

test "paths preserve prefixes, filter file kinds and sort exact bytes" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, "src", .default_dir);
    for ([_][]const u8{ "z.zig", "a space.zig", "日本語.zig", "other.txt", ".hidden.zig", "bad\n.zig", "-dash.zig" }) |name| {
        const file = try tmp.dir.createFile(io, name, .{});
        file.close(io);
    }
    try tmp.dir.symLink(io, "z.zig", "link.zig", .{});
    try tmp.dir.symLink(io, "missing", "dangling.zig", .{});
    var child = try tmp.dir.openDir(io, "src", .{});
    defer child.close(io);
    const nested = try child.createFile(io, "file.zig", .{});
    nested.close(io);
    var matches: [16]paths.Match = undefined;
    var bytes: [1024]u8 = undefined;
    const result = try paths.collect(io, tmp.dir, "", &matches, &bytes, .{ .file_suffix = ".zig" });
    const expected = [_][]const u8{ "-dash.zig", "a space.zig", "src/", "z.zig", "日本語.zig" };
    try std.testing.expectEqual(expected.len, result.len);
    for (result, expected) |match, name| try std.testing.expectEqualStrings(name, match.value);
    try std.testing.expect(result[2].directory);
    const dirs = try paths.collect(io, tmp.dir, "", matches[0..1], &bytes, .{ .directories_only = true });
    try std.testing.expectEqual(@as(usize, 1), dirs.len);
    try std.testing.expectEqualStrings("src/", dirs[0].value);
    const hidden = try paths.collect(io, tmp.dir, ".", &matches, &bytes, .{ .file_suffix = ".zig" });
    try std.testing.expectEqual(@as(usize, 1), hidden.len);
    try std.testing.expectEqualStrings(".hidden.zig", hidden[0].value);
    const next = try paths.collect(io, tmp.dir, "./src//f", &matches, &bytes, .{});
    try std.testing.expectEqual(@as(usize, 1), next.len);
    try std.testing.expectEqualStrings("./src//file.zig", next[0].value);
    var absolute_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const absolute_len = try tmp.dir.realPath(io, &absolute_buf);
    var prefix_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const prefix = try std.fmt.bufPrint(&prefix_buf, "{s}/src/f", .{absolute_buf[0..absolute_len]});
    const absolute = try paths.collect(io, tmp.dir, prefix, &matches, &bytes, .{});
    try std.testing.expectEqual(@as(usize, 1), absolute.len);
    var expected_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const absolute_expected = try std.fmt.bufPrint(&expected_buf, "{s}/src/file.zig", .{absolute_buf[0..absolute_len]});
    try std.testing.expectEqualStrings(absolute_expected, absolute[0].value);

    const link = try paths.collect(io, tmp.dir, "li", &matches, &bytes, .{ .follow_symlinks = true });
    try std.testing.expectEqual(@as(usize, 1), link.len);
    try std.testing.expectEqualStrings("link.zig", link[0].value);
    try std.testing.expectEqual(@as(usize, 0), (try paths.collect(io, tmp.dir, "dang", &matches, &bytes, .{ .follow_symlinks = true })).len);
    try std.testing.expectEqual(@as(usize, 0), (try paths.collect(io, tmp.dir, "missing/x", &matches, &bytes, .{})).len);
}

test "paths refuse capacity and unsafe input without returning partial slices" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const u8{ "one", "two" }) |name| {
        const file = try tmp.dir.createFile(io, name, .{});
        file.close(io);
    }
    var matches: [2]paths.Match = undefined;
    var bytes: [32]u8 = undefined;
    try std.testing.expectError(error.PathMatchLimit, paths.collect(io, tmp.dir, "", matches[0..1], &bytes, .{}));
    try std.testing.expectError(error.PathEntryLimit, paths.collect(io, tmp.dir, "", &matches, &bytes, .{ .max_entries = 1 }));
    try std.testing.expectError(error.PathStorageExhausted, paths.collect(io, tmp.dir, "", &matches, bytes[0..1], .{}));
    try std.testing.expectError(error.InvalidPathPrefix, paths.collect(io, tmp.dir, "bad\x00name", &matches, &bytes, .{}));
}
