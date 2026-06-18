const std = @import("std");

const FILE_PATH = "todo.txt";

const default = "\x1b[0m";
const red = "\x1b[31m";
const green = "\x1b[32m";
const yellow = "\x1b[33m";

const Task = struct {
    done: bool,
    text: []u8,
};

fn printHelp() void {
    std.debug.print(
        \\Commands:
        \\ add {s}<tresc>{s}    - add task
        \\ list           - show tasks
        \\ done {s}<numer>{s}   - mark task as done
        \\ delete {s}<numer>{s} - delete task
        \\ clear          - delete all done tasks
        \\ exit           - quit
        \\
    , .{ yellow, default, yellow, default, yellow, default });
}

fn saveTasks(tasks: std.ArrayList(Task)) !void {
    const file = try std.fs.cwd().createFile(FILE_PATH, .{});
    defer file.close();

    var writer_buf: [1024]u8 = undefined;
    var file_writer = file.writer(&writer_buf);
    const writer = &file_writer.interface;

    for (tasks.items) |task| {
        try writer.print("{d} {s}\n", .{ @intFromBool(task.done), task.text });
    }

    try writer.flush();
}

fn loadTasks(allocator: std.mem.Allocator) !std.ArrayList(Task) {
    var tasks: std.ArrayList(Task) = .empty;

    const content = std.fs.cwd().readFileAlloc(allocator, FILE_PATH, std.math.maxInt(usize)) catch |err| {
        if (err == error.FileNotFound) return tasks;
        return err;
    };
    defer allocator.free(content);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |line| {
        if (line.len < 2) continue;

        const done = line[0] == '1';
        const text = try allocator.dupe(u8, line[2..]);
        try tasks.append(allocator, .{ .done = done, .text = text });
    }

    return tasks;
}

fn exit() void {
    std.debug.print("Quitting...", .{});
    std.Thread.sleep(500 * std.time.ns_per_ms);
    std.process.exit(0);
}

fn addTask(allocator: std.mem.Allocator, text: []const u8, tasks: *std.ArrayList(Task)) !void {
    const text_copy = try allocator.dupe(u8, text);
    try tasks.append(allocator, .{ .done = false, .text = text_copy });

    try saveTasks(tasks.*);
    std.debug.print("New task added: {s}{s}{s}\n", .{ green, text_copy, default });
}

fn markDone(tasks: *std.ArrayList(Task), number: usize) !void {
    if (number < 1 or number > tasks.items.len) {
        std.debug.print("{s}No task with number {d}{s}\n", .{ red, number, default });
        return;
    }

    tasks.items[number - 1].done = true;
    try saveTasks(tasks.*);
    std.debug.print("{s}Task number {d} marked as done{s}\n", .{ green, number, default });
}

fn delete(allocator: std.mem.Allocator, tasks: *std.ArrayList(Task), number: usize) !void {
    if (number < 1 or number > tasks.items.len) {
        std.debug.print("{s}No task with number {d}{s}\n", .{ red, number, default });
        return;
    }

    const task = tasks.orderedRemove(number - 1);
    try saveTasks(tasks.*);
    std.debug.print("{s}Deleted task: {s}{s}\n", .{ green, default, task.text });
    allocator.free(task.text);
}

fn clearDone(allocator: std.mem.Allocator, tasks: *std.ArrayList(Task)) !void {
    var i: usize = 0;
    var removed: usize = 0;

    while (i < tasks.items.len) {
        if (tasks.items[i].done) {
            const task = tasks.orderedRemove(i);
            allocator.free(task.text);
            removed = removed + 1;
        }
        i = i + 1;
    }

    try saveTasks(tasks.*);
    std.debug.print("Deleted {d} tasks\n", .{removed});
}

fn listTasks(tasks: *std.ArrayList(Task)) !void {
    if (tasks.items.len == 0) {
        std.debug.print("No tasks\n", .{});
        return;
    }

    std.debug.print("\n=== Tasks list ===\n", .{});
    for (tasks.items, 1..) |task, i| {
        if (task.done) {
            std.debug.print("{d}. {s}[v]{s} {s}\n", .{ i, green, default, task.text });
        } else {
            std.debug.print("{d}. {s}[x]{s} {s}\n", .{ i, yellow, default, task.text });
        }
    }
}

fn handleCommand(allocator: std.mem.Allocator, input: []const u8, tasks: *std.ArrayList(Task)) !void {
    var parts = std.mem.splitScalar(u8, input, ' ');
    const cmd = parts.next() orelse return;
    const rest = if (cmd.len < input.len) input[cmd.len + 1 ..] else "";

    if (std.mem.eql(u8, cmd, "add")) {
        try addTask(allocator, rest, tasks);
    } else if (std.mem.eql(u8, cmd, "exit")) {
        exit();
    } else if (std.mem.eql(u8, cmd, "list")) {
        try listTasks(tasks);
    } else if (std.mem.eql(u8, cmd, "done")) {
        const num = std.fmt.parseInt(usize, rest, 10) catch {
            std.debug.print("{s}Invalid number{s}\n", .{ red, default });
            return;
        };
        try markDone(tasks, num);
    } else if (std.mem.eql(u8, cmd, "delete")) {
        const num = std.fmt.parseInt(usize, rest, 10) catch {
            std.debug.print("{s}Invalid number{s}\n", .{ red, default });
            return;
        };
        try delete(allocator, tasks, num);
    } else if (std.mem.eql(u8, cmd, "clear")) {
        try clearDone(allocator, tasks);
    } else {
        std.debug.print("{s}Invalid command{s}: {s}\n", .{ red, default, cmd });
    }
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var stdin_buf: [1024]u8 = undefined;
    var stdin_reader = std.fs.File.stdin().reader(&stdin_buf);
    const reader = &stdin_reader.interface;

    var tasks = try loadTasks(allocator);
    defer tasks.deinit(allocator);

    std.debug.print("=== Tasks list ===\n", .{});
    printHelp();

    while (true) {
        std.debug.print("\n> ", .{});

        const line = reader.takeDelimiterExclusive('\n') catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        reader.toss(1);

        const input = std.mem.trim(u8, line, &std.ascii.whitespace);

        if (input.len == 0) continue;

        try handleCommand(allocator, input, &tasks);
    }
}
