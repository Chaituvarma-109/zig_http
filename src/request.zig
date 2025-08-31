const std = @import("std");

const Method = enum {
    GET,
    POST,
};

pub const Request = struct {
    method: Method,
    path: []const u8,
    http_version: []const u8,
    headers: std.StringHashMap([]const u8),
    body: ?[]const u8 = null,

    pub fn new(buf: []const u8, alloc: std.mem.Allocator) !Request {
        var splitter = std.mem.splitSequence(u8, buf, "\r\n");
        const rqst = splitter.next().?;
        var trim_path = std.mem.splitSequence(u8, rqst, " ");

        const m_str = trim_path.next().?;
        const method = std.meta.stringToEnum(Method, m_str) orelse Method.GET;
        const path = trim_path.next() orelse "/";
        const http_version = trim_path.next() orelse "HTTP/1.1";

        // parse headers
        var headers = std.StringHashMap([]const u8).init(alloc);
        while (splitter.next()) |line| {
            if (line.len == 0) break;

            const colon_idx = std.mem.indexOf(u8, line, ":") orelse continue;
            const key = std.mem.trim(u8, line[0..colon_idx], " ");
            const value = std.mem.trim(u8, line[colon_idx + 1 ..], " ");

            try headers.put(key, value);
        }

        const body = splitter.next();

        return .{ .method = method, .path = path, .http_version = http_version, .headers = headers, .body = body };
    }

    pub fn deinit(self: *Request) void {
        self.headers.deinit();
    }
};
