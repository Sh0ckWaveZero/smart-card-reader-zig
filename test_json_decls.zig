const std = @import("std");

pub fn main() !void {
    const json = std.json;
    switch (@typeInfo(json)) {
        .@"struct" => |s| {
            inline for (s.decls) |decl| {
                std.debug.print("{s}\n", .{decl.name});
            }
        },
        else => {
            std.debug.print("Not a struct\n", .{});
        },
    }
}
