const std = @import("std");

const HttpRequest = struct { method: []const u8, path: []const u8, version: []const u8 };

const PORT: u16 = 8080;

fn parseRequestLine(line: []const u8) error{InvalidRequestLine}!HttpRequest {
    var iterator = std.mem.tokenizeScalar(u8, line, ' ');

    const method = iterator.next() orelse return error.InvalidRequestLine;
    const path = iterator.next() orelse return error.InvalidRequestLine;
    const version = iterator.next() orelse return error.InvalidRequestLine;

    if (iterator.next() != null) {
        return error.InvalidRequestLine;
    }

    return HttpRequest{ .method = method, .path = path, .version = version };
}

fn handleConnection(io: std.Io, stream: std.Io.net.Stream) !void {
    defer stream.close(io);

    var read_buffer: [4096]u8 = undefined;
    var reader = stream.reader(io, &read_buffer);

    const request_line = try reader.interface.takeDelimiterExclusive('\n');

    reader.interface.toss(1);

    const line = if (request_line.len > 0 and
        request_line[request_line.len - 1] == '\r')
        request_line[0 .. request_line.len - 1]
    else
        request_line;

    const request = try parseRequestLine(line);

    std.debug.print("Method: {s}\n", .{request.method});
    std.debug.print("Path: {s}\n", .{request.path});
    std.debug.print("Version: {s}\n", .{request.version});

    var write_buffer: [1024]u8 = undefined;
    var writer = stream.writer(io, &write_buffer);

    const response = "HTTP/1.1 200 OK \r\n" ++
        "Content-Type: text/plain; charset=utf-8\r\n" ++
        "Content-Length: 15\r\n" ++
        "Connection: close\r\n" ++
        "\r\n" ++
        "Hello from Zig!";

    try writer.interface.writeAll(response);
    try writer.interface.flush();

    std.debug.print("Sent HTTP response\n", .{});
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;

    const address: std.Io.net.IpAddress = .{
        .ip4 = .loopback(PORT),
    };

    var server = try address.listen(io, .{
        .reuse_address = true,
    });

    defer server.deinit(io);

    std.debug.print("HTTP Server listening on http://127.0.0.1:{d}\n", .{PORT});

    while (true) {
        const stream = try server.accept(io);
        try handleConnection(io, stream);
    }
}
