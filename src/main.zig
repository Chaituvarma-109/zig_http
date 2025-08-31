const std = @import("std");
const net = std.net;
const Pool = std.Thread.Pool;

const request = @import("request.zig").Request;
const resp = @import("response.zig").Response;

pub fn main() !void {
    const page_alloc = std.heap.page_allocator;

    var args = std.process.argsWithAllocator(page_alloc) catch |err| {
        std.log.err("Error in args", .{err});
    };
    defer args.deinit();
    _ = args.skip();

    var dirname: []u8 = undefined;
    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--directory")) {
            dirname = @constCast(args.next().?);
        }
    }

    // try with epoll
    var pool: Pool = undefined;
    try pool.init(.{ .allocator = page_alloc, .n_jobs = try std.Thread.getCpuCount() });
    defer pool.deinit();

    // bind port and make connection
    const address = try net.Address.resolveIp("127.0.0.1", 4221);
    var server = try address.listen(.{ .reuse_address = true });
    defer server.deinit();

    while (server.accept()) |conn| {
        try pool.spawn(handleConnection, .{ conn, page_alloc, dirname });
    } else |err| switch (err) {
        error.ConnectionAborted => |e| return e,
        error.SocketNotListening => |e| return e,
        else => |e| std.log.err("error in connecting to client {}\n", .{e}),
    }
}

fn handleConnection(conn: net.Server.Connection, page_alloc: std.mem.Allocator, dirname: []const u8) void {
    defer conn.stream.close();

    while (true) {
        var buff: [1024]u8 = undefined;

        var stream_reader = conn.stream.reader(&.{}).file_reader;
        var stream_writer = conn.stream.writer(&.{}).file_writer;

        const bytes = stream_reader.read(&buff) catch |err| {
            std.log.err("error in reading stream: {}\n", .{err});
            return;
        };

        var req = request.new(buff[0..bytes], page_alloc) catch |err| {
            std.log.err("error in creating request: {}\n", .{err});
            return;
        };
        defer req.deinit();

        if (bytes == 0) return;

        const should_close = blk: {
            if (req.headers.get("Connection")) |conn_header| {
                if (std.ascii.eqlIgnoreCase(conn_header, "close")) break :blk true;
            }
            break :blk false;
        };

        if (std.mem.eql(u8, req.path, "/")) {
            resp.send_200_resp(&stream_writer.interface, should_close);
        } else if (std.mem.startsWith(u8, req.path, "/user-agent")) {
            if (req.headers.get("User-Agent")) |val| {
                resp.send_200_header_resp(&stream_writer.interface, page_alloc, req.http_version, "text/plain", val.len, val, null, should_close);
            }
        } else if (std.mem.startsWith(u8, req.path, "/echo")) {
            const param = req.path[6..];

            if (req.headers.get("Accept-Encoding")) |encode_algo| {
                if (std.mem.containsAtLeast(u8, encode_algo, 1, "gzip")) {
                    var algo: []const u8 = encode_algo;
                    if (std.mem.indexOf(u8, encode_algo, "gzip")) |idx| {
                        algo = encode_algo[idx .. idx + 4];
                    }
                    var arr = std.ArrayList([]u8).initCapacity(page_alloc, 1024) catch |err| {
                        std.log.err("err: {}\n", .{err});
                        return;
                    };
                    defer arr.deinit(page_alloc);

                    // var fix_buff = std.io.fixedBufferStream(param);
                    // const com = std.compress.flate.Compress.init(fix_buff.writer(), fix_buff.buffer, .{ .container = .gzip });
                    // const a = try com.writer.write(&fix_buff.buffer);
                    // std.debug.print("compress: {s}\n", .{a});
                    // std.compress.gzip.compress(fix_buff.reader(), arr.writer(), .{}) catch |err| {
                    //     std.log.err("error in compressing: {}\n", .{err});
                    //     return;
                    // };

                    resp.send_200_header_resp(&stream_writer.interface, page_alloc, req.http_version, "text/plain", arr.items.len, arr.items, "gzip", should_close);
                } else {
                    resp.send_200_header_resp(&stream_writer.interface, page_alloc, req.http_version, "text/plain", param.len, param, null, should_close);
                }
            } else {
                resp.send_200_header_resp(&stream_writer.interface, page_alloc, req.http_version, "text/plain", param.len, param, null, should_close);
            }
        } else if (std.mem.startsWith(u8, req.path, "/files")) {
            const filename: []const u8 = req.path[7..];
            const filepath = std.fmt.allocPrint(page_alloc, "{s}{s}", .{ dirname, filename }) catch |err| {
                std.log.err("error in creating filepath: {}\n", .{err});
                return;
            };
            defer page_alloc.free(filepath);

            switch (req.method) {
                .GET => {
                    var file_buff: [1024]u8 = undefined;

                    const file = std.fs.openFileAbsolute(filepath, .{}) catch |err| {
                        std.log.err("err in opening file: {}\n", .{err});
                        resp.send_404_resp(&stream_writer.interface, should_close);
                        return;
                    };
                    defer file.close();

                    var file_reader = file.reader(&.{});
                    const f = &file_reader.interface;

                    const r_bytes = f.readSliceShort(&file_buff) catch |err| {
                        std.log.err("error in reading file: {}\n", .{err});
                        return;
                    };

                    resp.send_200_header_resp(&stream_writer.interface, page_alloc, req.http_version, "application/octet-stream", r_bytes, file_buff[0..r_bytes], null, should_close);
                },
                .POST => {
                    var writer_buff: [1024]u8 = undefined;
                    const file = std.fs.cwd().createFile(filepath, .{}) catch |err| {
                        std.log.err("error in creating file: {}\n", .{err});
                        return;
                    };
                    defer file.close();

                    var file_writer = file.writer(&writer_buff);
                    const wr = &file_writer.interface;

                    if (req.body) |content| {
                        _ = wr.write(content) catch |err| {
                            std.log.err("error in writing to file: {}\n", .{err});
                            return;
                        };
                    }

                    wr.flush() catch |err| {
                        std.log.err("error in writing to file: {}\n", .{err});
                        return;
                    };

                    resp.send_201_resp(&stream_writer.interface, should_close);
                },
            }
        } else {
            resp.send_404_resp(&stream_writer.interface, should_close);
        }

        if (should_close) break;
    }
}
