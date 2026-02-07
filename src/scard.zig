const std = @import("std");
const builtin = @import("builtin");

pub const c = @cImport({
    if (builtin.os.tag == .macos) {
        @cInclude("PCSC/winscard.h");
        @cInclude("PCSC/wintypes.h");
    } else {
        @cInclude("windows.h");
        @cInclude("winscard.h");
    }
});

fn logPcscError(msg: []const u8, ret: c.LONG) void {
    const err_code = @as(u32, @bitCast(ret));
    const desc = switch (err_code) {
        0x00000000 => "SCARD_S_SUCCESS",
        0x80100001 => "SCARD_F_INTERNAL_ERROR",
        0x80100002 => "SCARD_E_CANCELLED",
        0x80100003 => "SCARD_E_INVALID_HANDLE",
        0x80100004 => "SCARD_E_INVALID_PARAMETER",
        0x80100005 => "SCARD_E_INVALID_TARGET",
        0x80100006 => "SCARD_E_NO_MEMORY",
        0x80100008 => "SCARD_E_INSUFFICIENT_BUFFER",
        0x80100009 => "SCARD_E_UNKNOWN_READER",
        0x8010000B => "SCARD_E_TIMEOUT",
        0x8010000C => "SCARD_E_NO_SMARTCARD",
        0x8010000D => "SCARD_E_UNKNOWN_CARD",
        0x8010000E => "SCARD_E_PROTO_MISMATCH",
        0x8010000F => "SCARD_E_NOT_READY",
        0x80100010 => "SCARD_E_INVALID_VALUE",
        0x80100011 => "SCARD_E_SYSTEM_CANCELLED",
        0x80100013 => "SCARD_E_NOT_TRANSACTED",
        0x80100014 => "SCARD_E_READER_UNAVAILABLE",
        0x80100017 => "SCARD_E_READER_UNSUPPORTED",
        0x8010001E => "SCARD_E_SERVICE_STOPPED",
        0x8010001D => "SCARD_E_NO_SERVICE",
        0x8010002E => "SCARD_E_NO_READERS_AVAILABLE",
        0x80100066 => "SCARD_W_REMOVED_CARD",
        0x80100067 => "SCARD_W_SECURITY_VIOLATION",
        0x80100068 => "SCARD_W_WRONG_CHV",
        0x80100069 => "SCARD_W_CHV_BLOCKED",
        0x8010006A => "SCARD_W_CARD_NOT_AUTHENTICATED",
        else => "Unknown error",
    };
    std.debug.print("{s}: 0x{x} - {s}\n", .{ msg, err_code, desc });
}

pub const Context = struct {
    handle: c.SCARDCONTEXT,

    pub fn establish() !Context {
        var handle: c.SCARDCONTEXT = undefined;
        // SCARD_SCOPE_SYSTEM or SCARD_SCOPE_USER.
        const ret = c.SCardEstablishContext(c.SCARD_SCOPE_SYSTEM, null, null, &handle);
        if (ret != c.SCARD_S_SUCCESS) {
            logPcscError("SCardEstablishContext failed", ret);
            return error.EstablishContextFailed;
        }
        return Context{ .handle = handle };
    }

    pub fn release(self: *Context) void {
        _ = c.SCardReleaseContext(self.handle);
    }

    pub fn listReaders(self: *Context, allocator: std.mem.Allocator) ![][]u8 {
        var dwReaders: c.DWORD = 0;
        var ret = c.SCardListReaders(self.handle, null, null, &dwReaders);
        if (ret != c.SCARD_S_SUCCESS) {
            if (ret != @as(c.LONG, @bitCast(@as(u32, 0x8010002E)))) { // SCARD_E_NO_READERS_AVAILABLE
                logPcscError("SCardListReaders failed", ret);
            }
            return &[_][]u8{};
        }

        const mszReaders = try allocator.alloc(u8, dwReaders);
        defer allocator.free(mszReaders);

        ret = c.SCardListReaders(self.handle, null, mszReaders.ptr, &dwReaders);
        if (ret != c.SCARD_S_SUCCESS) {
            logPcscError("SCardListReaders failed", ret);
            return error.ListReadersFailed;
        }

        var list: std.ArrayList([]u8) = .{};
        errdefer {
            for (list.items) |item| allocator.free(item);
            list.deinit(allocator);
        }

        var it = std.mem.splitScalar(u8, mszReaders[0..dwReaders], 0);
        while (it.next()) |name| {
            if (name.len > 0) {
                try list.append(allocator, try allocator.dupe(u8, name));
            }
        }

        return list.toOwnedSlice(allocator);
    }

    pub fn connect(self: *Context, reader: []const u8) !Card {
        const reader_c = try std.heap.c_allocator.alloc(u8, reader.len + 1);
        defer std.heap.c_allocator.free(reader_c);
        @memcpy(reader_c[0..reader.len], reader);
        reader_c[reader.len] = 0;

        var hCard: c.SCARDHANDLE = undefined;
        var dwActiveProtocol: c.DWORD = undefined;

        const ret = c.SCardConnect(self.handle, reader_c.ptr, c.SCARD_SHARE_SHARED, c.SCARD_PROTOCOL_T0 | c.SCARD_PROTOCOL_T1, &hCard, &dwActiveProtocol);
        if (ret != c.SCARD_S_SUCCESS) {
            const err_code = @as(u32, @bitCast(ret));
            // Ignore SCARD_E_NO_SMARTCARD (0x8010000C) and SCARD_W_REMOVED_CARD (0x80100066)
            if (err_code != 0x8010000c and err_code != 0x80100066) {
                logPcscError("SCardConnect failed", ret);
            }
            return error.ConnectFailed;
        }

        return Card{
            .handle = hCard,
            .protocol = dwActiveProtocol,
        };
    }
};

pub const Card = struct {
    handle: c.SCARDHANDLE,
    protocol: c.DWORD,

    pub fn disconnect(self: *Card) void {
        _ = c.SCardDisconnect(self.handle, c.SCARD_LEAVE_CARD);
    }

    pub fn transmit(self: *Card, send_buffer: []const u8, allocator: std.mem.Allocator) ![]u8 {
        var pioSendPci: *const c.SCARD_IO_REQUEST = undefined;
        if (self.protocol == c.SCARD_PROTOCOL_T0) {
            pioSendPci = c.SCARD_PCI_T0();
        } else {
            pioSendPci = c.SCARD_PCI_T1();
        }

        var recv_buffer: [2048]u8 = undefined;
        var recv_len: c.DWORD = recv_buffer.len;

        const ret = c.SCardTransmit(self.handle, pioSendPci, send_buffer.ptr, @intCast(send_buffer.len), null, &recv_buffer, &recv_len);
        if (ret != c.SCARD_S_SUCCESS) {
            std.debug.print("SCardTransmit failed: {x}\n", .{ret});
            return error.TransmitFailed;
        }

        return allocator.dupe(u8, recv_buffer[0..recv_len]);
    }
};
