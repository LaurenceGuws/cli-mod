//! Static completion candidate mechanics. Grammar traversal lives in the parser.
const std = @import("std");

/// A static completion candidate. Its spelling is stored without allocation.
/// The description borrows immutable grammar text; writeValue emits only the token.
pub const Candidate = struct {
    spelling: union(enum) {
        word: []const u8,
        long: []const u8,
        short: u8,
        /// A borrowed option attachment plus a declared choice value.
        attached: struct { prefix: []const u8, value: []const u8 },
    },
    description: []const u8,

    /// Render exactly one replacement token to the caller's writer, without a newline.
    pub fn writeValue(self: Candidate, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self.spelling) {
            .word => |word| try writer.writeAll(word),
            .long => |word| try writer.print("--{s}", .{word}),
            .short => |short| try writer.print("-{c}", .{short}),
            .attached => |part| try writer.print("{s}{s}", .{ part.prefix, part.value }),
        }
    }

    /// The exact number of bytes written by writeValue.
    pub fn byteLen(self: Candidate) usize {
        return switch (self.spelling) {
            .word => |word| word.len,
            .long => |word| word.len + 2,
            .short => 2,
            .attached => |part| part.prefix.len + part.value.len,
        };
    }

    /// Test a case-sensitive token prefix without materializing a replacement string.
    pub fn matches(self: Candidate, prefix: []const u8) bool {
        return switch (self.spelling) {
            .word => |word| std.mem.startsWith(u8, word, prefix),
            .long => |word| if (prefix.len <= 2)
                std.mem.startsWith(u8, "--", prefix)
            else
                std.mem.startsWith(u8, prefix, "--") and std.mem.startsWith(u8, word, prefix[2..]),
            .short => |short| std.mem.startsWith(u8, &.{ '-', short }, prefix),
            .attached => |part| if (prefix.len <= part.prefix.len)
                std.mem.startsWith(u8, part.prefix, prefix)
            else
                std.mem.startsWith(u8, prefix, part.prefix) and std.mem.startsWith(u8, part.value, prefix[part.prefix.len..]),
        };
    }
};

/// Bounded, caller-backed accumulator; overflow never publishes partial suggestions.
pub const Collector = struct {
    storage: []Candidate,
    prefix: []const u8,
    max_bytes: usize,
    used: usize = 0,
    overflow: bool = false,

    /// Append one matching candidate if capacity remains.
    pub fn add(self: *Collector, candidate: Candidate) void {
        if (candidate.byteLen() > self.max_bytes or !candidate.matches(self.prefix)) return;
        if (self.used == self.storage.len) {
            self.overflow = true;
            return;
        }
        self.storage[self.used] = candidate;
        self.used += 1;
    }
};
