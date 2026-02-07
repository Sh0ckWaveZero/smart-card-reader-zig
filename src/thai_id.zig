const std = @import("std");
const scard = @import("scard.zig");
const utils = @import("utils.zig");

pub const ThaiIDData = struct {
    citizenID: []const u8,
    fullNameTH: []const u8,
    fullNameEN: []const u8,
    dateOfBirth: []const u8,
    gender: []const u8,
    cardIssuer: []const u8,
    issueDate: []const u8,
    expireDate: []const u8,
    address: []const u8,
    photo: []const u8, // Base64 encoded or raw bytes? Let's keep raw bytes for now, maybe base64 in JSON.

    pub fn deinit(self: *ThaiIDData, allocator: std.mem.Allocator) void {
        allocator.free(self.citizenID);
        allocator.free(self.fullNameTH);
        allocator.free(self.fullNameEN);
        allocator.free(self.dateOfBirth);
        allocator.free(self.gender);
        allocator.free(self.cardIssuer);
        allocator.free(self.issueDate);
        allocator.free(self.expireDate);
        allocator.free(self.address);
        allocator.free(self.photo);
    }
};

const Apdu = struct {
    cmd: []const u8,
};

const CMD_SELECT = [_]u8{ 0x00, 0xa4, 0x04, 0x00, 0x08, 0xa0, 0x00, 0x00, 0x00, 0x54, 0x48, 0x00, 0x01 };
// const CMD_GET_RESPONSE = [_]u8{ 0x00, 0xc0, 0x00, 0x00 };

fn readField(card: *scard.Card, allocator: std.mem.Allocator, cmd: []const u8) ![]u8 {
    const resp = try card.transmit(cmd, allocator);
    // resp is allocated by transmit, we transfer cleanup responsibility if we return a dupe ?
    // but here we process it.
    // Wait, transmit returns dupe. So we own resp.
    defer allocator.free(resp);

    // Check status word (last 2 bytes)
    if (resp.len < 2) return error.InvalidResponse;
    const sw1 = resp[resp.len - 2];
    const sw2 = resp[resp.len - 1];

    if (sw1 == 0x90 and sw2 == 0x00) {
        // Success
        return allocator.dupe(u8, resp[0 .. resp.len - 2]);
    } else if (sw1 == 0x61) {
        // T=0 GET RESPONSE: sw2 is the length of data available
        // std.debug.print("Handling T=0 response (61 {x:0>2})\n", .{sw2});
        const get_resp_cmd = [_]u8{ 0x00, 0xc0, 0x00, 0x00, sw2 };
        return readField(card, allocator, &get_resp_cmd);
    } else {
        std.debug.print("APDU failed: {x:0>2} {x:0>2}\n", .{ sw1, sw2 });
        return error.ApduFailed;
    }
}

pub fn readAll(card: *scard.Card, allocator: std.mem.Allocator) !ThaiIDData {
    // 1. Select Applet
    std.debug.print("Selecting Thai ID applet...\n", .{});
    const select_resp = try readField(card, allocator, &CMD_SELECT);
    defer allocator.free(select_resp);
    // Check success... (usually 90 00 or 61 xx). Assuming success for now or check.

    // 2. Read Fields
    std.debug.print("Reading basic fields...\n", .{});
    const cid_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x00, 0x04, 0x02, 0x00, 0x0d });
    defer allocator.free(cid_raw);
    const citizenID = try utils.tis620ToUtf8(allocator, cid_raw);
    std.debug.print("  CID: {s}\n", .{citizenID});

    const full_th_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x00, 0x11, 0x02, 0x00, 0x64 });
    defer allocator.free(full_th_raw);
    const fullNameTH = try utils.tis620ToUtf8(allocator, full_th_raw);

    const full_en_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x00, 0x75, 0x02, 0x00, 0x64 });
    defer allocator.free(full_en_raw);
    const fullNameEN = try utils.tis620ToUtf8(allocator, full_en_raw);

    const dob_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x00, 0xd9, 0x02, 0x00, 0x08 });
    defer allocator.free(dob_raw);
    const dateOfBirth = try utils.tis620ToUtf8(allocator, dob_raw);

    const gender_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x00, 0xe1, 0x02, 0x00, 0x01 });
    defer allocator.free(gender_raw);
    const gender = try utils.tis620ToUtf8(allocator, gender_raw);

    const issuer_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x00, 0xf6, 0x02, 0x00, 0x64 });
    defer allocator.free(issuer_raw);
    const cardIssuer = try utils.tis620ToUtf8(allocator, issuer_raw);

    const issue_date_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x01, 0x67, 0x02, 0x00, 0x08 });
    defer allocator.free(issue_date_raw);
    const issueDate = try utils.tis620ToUtf8(allocator, issue_date_raw);

    const expire_date_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x01, 0x6f, 0x02, 0x00, 0x08 });
    defer allocator.free(expire_date_raw);
    const expireDate = try utils.tis620ToUtf8(allocator, expire_date_raw);

    const address_raw = try readField(card, allocator, &[_]u8{ 0x80, 0xb0, 0x15, 0x79, 0x02, 0x00, 0x64 });
    defer allocator.free(address_raw);
    const address = try utils.tis620ToUtf8(allocator, address_raw);

    // 3. Read Photo (Multiple chunks)
    std.debug.print("Reading photo (20 chunks)...\n", .{});
    var photo_parts = std.ArrayList(u8){};
    defer photo_parts.deinit(allocator);

    const photo_chunks_meta = [_]struct { p1: u8, p2: u8, len: u8 }{
        .{ .p1 = 0x01, .p2 = 0x7b, .len = 0xff }, .{ .p1 = 0x02, .p2 = 0x7a, .len = 0xff }, .{ .p1 = 0x03, .p2 = 0x79, .len = 0xff },
        .{ .p1 = 0x04, .p2 = 0x78, .len = 0xff }, .{ .p1 = 0x05, .p2 = 0x77, .len = 0xff }, .{ .p1 = 0x06, .p2 = 0x76, .len = 0xff },
        .{ .p1 = 0x07, .p2 = 0x75, .len = 0xff }, .{ .p1 = 0x08, .p2 = 0x74, .len = 0xff }, .{ .p1 = 0x09, .p2 = 0x73, .len = 0xff },
        .{ .p1 = 0x0a, .p2 = 0x72, .len = 0xff }, .{ .p1 = 0x0b, .p2 = 0x71, .len = 0xff }, .{ .p1 = 0x0c, .p2 = 0x70, .len = 0xff },
        .{ .p1 = 0x0d, .p2 = 0x6f, .len = 0xff }, .{ .p1 = 0x0e, .p2 = 0x6e, .len = 0xff }, .{ .p1 = 0x0f, .p2 = 0x6d, .len = 0xff },
        .{ .p1 = 0x10, .p2 = 0x6c, .len = 0xff }, .{ .p1 = 0x11, .p2 = 0x6b, .len = 0xff }, .{ .p1 = 0x12, .p2 = 0x6a, .len = 0xff },
        .{ .p1 = 0x13, .p2 = 0x69, .len = 0xff }, .{ .p1 = 0x14, .p2 = 0x68, .len = 0xff },
    };

    for (photo_chunks_meta, 0..) |meta, i| {
        // cmd: 80 b0 p1 p2 02 00 len
        const cmd = [_]u8{ 0x80, 0xb0, meta.p1, meta.p2, 0x02, 0x00, meta.len };
        const part = try readField(card, allocator, &cmd);
        defer allocator.free(part);
        try photo_parts.appendSlice(allocator, part);
        if (i % 5 == 0) std.debug.print("  Photo data chunk {}/20 downloaded\n", .{i + 1});
    }

    const photo = try photo_parts.toOwnedSlice(allocator);
    std.debug.print("Card data read successfully.\n", .{});

    return ThaiIDData{
        .citizenID = citizenID,
        .fullNameTH = fullNameTH,
        .fullNameEN = fullNameEN,
        .dateOfBirth = dateOfBirth,
        .gender = gender,
        .cardIssuer = cardIssuer,
        .issueDate = issueDate,
        .expireDate = expireDate,
        .address = address,
        .photo = photo,
    };
}
