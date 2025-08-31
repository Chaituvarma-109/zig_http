const std = @import("std");
const Connection = std.net.Server.Connection;
const writer = std.Io.Writer;

pub const Response = struct {

    pub fn send_404_resp(wr: *writer, close: bool) void {
        const response: []const u8 = if (close) "HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" else "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n";

        wr.writeAll(response) catch |err| {
            std.log.err("error in sending or writing response: {}\n", .{err});
            return;
        };

        wr.flush() catch |err| {
            std.log.err("error in writing 404 resp: {}\n", .{err});
            return;
        };
    }

    pub fn send_200_resp(wr: *writer, close: bool) void {
        const response: []const u8 = if (close) "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" else "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";

        wr.writeAll(response) catch |err| {
            std.log.err("error in sending or writing response: {}\n", .{err});
            return;
        };

        wr.flush() catch |err| {
            std.log.err("error in writing 200 resp: {}\n", .{err});
            return;
        };
    }

    pub fn send_201_resp(wr: *writer, close: bool) void {
        const response: []const u8 = if (close) "HTTP/1.1 201 Created\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" else "HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n";

        wr.writeAll(response) catch |err| {
            std.log.err("error in sending or writing response: {}\n", .{err});
            return;
        };

        wr.flush() catch |err| {
            std.log.err("error in writing 201 resp: {}\n", .{err});
            return;
        };
    }

    pub fn send_200_header_resp(wr: *writer, page_alloc: std.mem.Allocator, http_version: []const u8, content_type: []const u8, content_len: usize, content: []const u8, encoding: ?[]const u8, close: bool) void {
        var response_builder = std.ArrayList(u8).initCapacity(page_alloc, 1024) catch |err| {
            std.log.err("err: {}\n", .{err});
            return;
        };
        defer response_builder.deinit(page_alloc);

        // Status line
        response_builder.appendSlice(page_alloc, http_version) catch return;
        response_builder.appendSlice(page_alloc, " 200 OK\r\n") catch return;

        // Content-Type header
        response_builder.appendSlice(page_alloc, "Content-Type: ") catch return;
        response_builder.appendSlice(page_alloc, content_type) catch return;
        response_builder.appendSlice(page_alloc, "\r\n") catch return;

        // Content-Length header
        const length_str = std.fmt.allocPrint(page_alloc, "{d}", .{content_len}) catch return;
        defer page_alloc.free(length_str);
        response_builder.appendSlice(page_alloc, "Content-Length: ") catch return;
        response_builder.appendSlice(page_alloc, length_str) catch return;
        response_builder.appendSlice(page_alloc, "\r\n") catch return;

        // Content-Encoding header if present
        if (encoding) |enc| {
            response_builder.appendSlice(page_alloc, "Content-Encoding: ") catch return;
            response_builder.appendSlice(page_alloc, enc) catch return;
            response_builder.appendSlice(page_alloc, "\r\n") catch return;
        }

        // Connection header if closing
        if (close) {
            response_builder.appendSlice(page_alloc, "Connection: close\r\n") catch return;
        }

        // End headers
        response_builder.appendSlice(page_alloc, "\r\n") catch return;

        // Body
        response_builder.appendSlice(page_alloc, content) catch return;


        _ = wr.write(response_builder.items) catch |err| {
            std.log.err("error in writing header response: {}\n", .{err});
        };

        wr.flush() catch |err| {
            std.log.err("error in writing 200 header resp: {}\n", .{err});
            return;
        };

    }
};
