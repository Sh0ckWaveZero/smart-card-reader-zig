const std = @import("std");

pub fn tis620ToUtf8(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var utf8_len: usize = 0;
    for (input) |c| {
        if (c < 0x80) {
            utf8_len += 1;
        } else if (c >= 0xA1 and c <= 0xFB) {
            utf8_len += 3; // Thai characters in UTF-8 are 3 bytes (e.g. 0xE0 0xB8 0x81)
        } else {
            // Other characters (unlikely in Thai names but possible)
            utf8_len += 1;
        }
    }

    var output = try allocator.alloc(u8, utf8_len);
    var i: usize = 0;
    for (input) |c| {
        if (c < 0x80) {
            output[i] = c;
            i += 1;
        } else if (c >= 0xA1 and c <= 0xFB) {
            // TIS-620 0xA1 is Unicode 0x0E01
            // 0x0E01 in UTF-8 is 0xE0 0xB8 0x81
            const unicode: u21 = 0x0E00 + (@as(u21, c) - 0xA0);

            // Manual UTF-8 encoding for U+0E01 to U+0E5B
            output[i] = 0xE0 | (@as(u8, @intCast(unicode >> 12)));
            output[i + 1] = 0x80 | (@as(u8, @intCast((unicode >> 6) & 0x3F)));
            output[i + 2] = 0x80 | (@as(u8, @intCast(unicode & 0x3F)));
            i += 3;
        } else {
            // Keep as is (or replace with ?)
            output[i] = c;
            i += 1;
        }
    }

    // Trim null terminators if present in input logic (sometimes smart cards pad with spaces or nulls)
    // Actually, we usually trim spaces from the result later or let the caller do it.
    // But since the loop just converts, we return the allocated buffer.
    return output;
}

pub fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \x00");
}
