const std = @import("std");
const websocket = @import("websocket");
const scard = @import("scard.zig");
const thai_id = @import("thai_id.zig");

// Shared state
// ArrayList in 0.15 seems to require explicit allocator passing (Unmanaged style)
var clients: std.ArrayList(*websocket.Conn) = .{};
var clients_mutex = std.Thread.Mutex{};
var current_card_data: ?[]const u8 = null; // JSON string

// WebSocket Handler
const Handler = struct {
    conn: *websocket.Conn,

    pub fn init(h: *websocket.Handshake, conn: *websocket.Conn, ctx: void) !Handler {
        _ = h;
        _ = ctx;
        // Add to clients list
        clients_mutex.lock();
        defer clients_mutex.unlock();
        // Use c_allocator as we can't easily pass allocator here without changing everything
        try clients.append(std.heap.c_allocator, conn);

        // If we have card data, send it immediately
        if (current_card_data) |data| {
            conn.write(data) catch |err| {
                std.debug.print("Failed to write to new client: {}\n", .{err});
            };
        }
        return Handler{ .conn = conn };
    }

    pub fn clientMessage(self: *Handler, data: []const u8) !void {
        _ = self;
        _ = data;
    }

    pub fn close(self: *Handler) void {
        clients_mutex.lock();
        defer clients_mutex.unlock();
        // swapRemove or orderedRemove needs checking if it needs allocator.
        // Unmanaged: orderedRemove(index). No allocator needed.
        for (clients.items, 0..) |c, i| {
            if (c == self.conn) {
                _ = clients.orderedRemove(i);
                break;
            }
        }
    }
};

fn broadcast(data: []const u8) void {
    clients_mutex.lock();
    defer clients_mutex.unlock();

    std.debug.print("Broadcasting data ({} bytes) to {} clients...\n", .{ data.len, clients.items.len });
    for (clients.items) |conn| {
        conn.write(data) catch |err| {
            std.debug.print("Broadcast error: {}\n", .{err});
        };
    }
}

// Card Reader Loop
fn cardReaderLoop() !void {
    const allocator = std.heap.c_allocator;

    var card_connected = false;
    var last_reader_count: usize = 0;
    var has_logged_waiting = false;
    var ctx: ?scard.Context = null;

    std.debug.print("Main reader loop started. Searching for readers...\n", .{});

    while (true) {
        // Poll every 1 second
        std.Thread.sleep(1 * std.time.ns_per_s);

        // Ensure we have a valid context
        if (ctx == null) {
            ctx = scard.Context.establish() catch {
                // Service might be down, retry after sleep
                continue;
            };
        }

        const readers = ctx.?.listReaders(allocator) catch |err| {
            // If the context is dead, clear it and retry next loop
            std.debug.print("Listing readers failed: {}. Re-establishing context...\n", .{err});
            ctx.?.release();
            ctx = null;
            continue;
        };
        // Clean up readers at the end of the scope
        defer {
            for (readers) |r| allocator.free(r);
            allocator.free(readers);
        }

        if (readers.len != last_reader_count) {
            std.debug.print("Reader count changed: {} -> {}\n", .{ last_reader_count, readers.len });
            last_reader_count = readers.len;
            has_logged_waiting = false; // Reset waiting log
        }

        if (readers.len == 0) {
            if (!has_logged_waiting) {
                std.debug.print("No readers found. Please plug in a smart card reader.\n", .{});
                has_logged_waiting = true;
            }
            if (card_connected) {
                card_connected = false;
                current_card_data = null;
                broadcast("{\"status\":\"removed\"}");
            }
            continue;
        }

        const reader_name = readers[0];

        if (!card_connected) {
            var card = ctx.?.connect(reader_name) catch {
                if (!has_logged_waiting) {
                    std.debug.print("Reader found: {s}. Waiting for card insertion...\n", .{reader_name});
                    has_logged_waiting = true;
                }
                continue;
            };

            has_logged_waiting = false; // We found a card!
            std.debug.print("Card detected in {s}. Reading data...\n", .{reader_name});

            // Must be var to allow deinit
            var data = thai_id.readAll(&card, allocator) catch |err| {
                std.debug.print("Failed to read card: {}\n", .{err});
                card.disconnect();
                // If it failed to read, maybe it was pulled too early.
                // We'll retry in the next loop.
                continue;
            };

            // Convert to JSON
            const PhotoDto = struct {
                citizenID: []const u8,
                fullNameTH: []const u8,
                fullNameEN: []const u8,
                dateOfBirth: []const u8,
                gender: []const u8,
                cardIssuer: []const u8,
                issueDate: []const u8,
                expireDate: []const u8,
                address: []const u8,
                photo: []const u8,
            };

            const b64_len = std.base64.standard.Encoder.calcSize(data.photo.len);
            const photo_b64 = try allocator.alloc(u8, b64_len);
            defer allocator.free(photo_b64);
            _ = std.base64.standard.Encoder.encode(photo_b64, data.photo);

            const dto = PhotoDto{
                .citizenID = data.citizenID,
                .fullNameTH = data.fullNameTH,
                .fullNameEN = data.fullNameEN,
                .dateOfBirth = data.dateOfBirth,
                .gender = data.gender,
                .cardIssuer = data.cardIssuer,
                .issueDate = data.issueDate,
                .expireDate = data.expireDate,
                .address = data.address,
                .photo = photo_b64,
            };

            // Use ArrayList writer for json stringify (replace stringifyAlloc)
            var list = std.ArrayList(u8){};
            defer list.deinit(allocator);
            try list.writer(allocator).print("{f}", .{std.json.fmt(dto, .{})});
            const final_json = try list.toOwnedSlice(allocator);

            // Free old data if exists
            if (current_card_data) |old| allocator.free(old);
            current_card_data = final_json;

            broadcast(final_json);

            card_connected = true;

            card.disconnect();

            // Clean up
            data.deinit(allocator);
            std.debug.print("Card read successful.\n", .{});
        } else {
            // Check presence
            var card = ctx.?.connect(reader_name) catch {
                card_connected = false;
                std.debug.print("Card removed\n", .{});
                broadcast("{\"status\":\"removed\"}");
                current_card_data = null;
                continue;
            };
            card.disconnect();
        }
    }
}

pub fn main() !void {
    const allocator = std.heap.c_allocator;

    // Clients already inited as .{}

    // Start Card Reader Thread
    const reader_thread = try std.Thread.spawn(.{}, cardReaderLoop, .{});
    reader_thread.detach();

    // Start WebSocket Server
    std.debug.print("WebSocket server listening on port 8182\n", .{});

    const Server = websocket.Server(Handler);
    var server = try Server.init(allocator, .{
        .port = 8182,
        .max_message_size = 65536,
        .handshake = .{
            .max_headers = 10,
            .max_size = 4096,
        },
    });
    defer server.deinit();

    // Listen (blocks)
    try server.listen({});
}
