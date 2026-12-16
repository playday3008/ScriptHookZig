//! Full long-form path of a loaded module, read with a growing buffer.

const std = @import("std");

const ScriptHook = @import("ScriptHook.zig");
const win32 = @import("win32.zig");

const Error = ScriptHook.Error;

/// Errors that can occur during path resolution.
const PathError = error{
    /// Path exceeds maximum supported length.
    PathTooLong,
};

/// Largest buffer, in UTF-16 code units, that `fillPathBuffer` tries:
/// MAX_PATH * 2^7 = 33,280, above the 32,767-character Windows path limit.
const MAX_PATH_BUFFER_LEN = win32.MAX_PATH << 7;

/// Calls `fill` with a buffer of MAX_PATH code units, doubling it up to
/// `MAX_PATH_BUFFER_LEN` until the result fits, and returns the result.
fn fillPathBuffer(
    allocator: std.mem.Allocator,
    context: anytype,
    /// Follows the Win32 path API convention: returns 0 on failure, the length without the terminator on success, and a value not less than the buffer length if the buffer was too small.
    comptime fill: fn (@TypeOf(context), []win32.WCHAR) win32.DWORD,
) (std.mem.Allocator.Error || std.posix.UnexpectedError || PathError)![:0]win32.WCHAR {
    var buffer: []win32.WCHAR = try allocator.alloc(win32.WCHAR, win32.MAX_PATH);
    errdefer allocator.free(buffer);

    while (true) {
        const size = fill(context, buffer);
        if (size == 0) {
            return win32.unexpectedError(win32.GetLastError());
        }
        if (size < buffer.len) {
            buffer = try allocator.realloc(buffer, size + 1); // +1 for sentinel
            return buffer[0..size :0];
        }
        if (buffer.len >= MAX_PATH_BUFFER_LEN) {
            return PathError.PathTooLong;
        }
        buffer = try allocator.realloc(buffer, buffer.len * 2);
    }
}

/// Test double for a Win32 path function that yields a path of `len` code units.
const FakePath = struct {
    len: usize,
    largest_buffer: usize = 0,

    fn fill(self: *FakePath, buffer: []win32.WCHAR) win32.DWORD {
        self.largest_buffer = @max(self.largest_buffer, buffer.len);
        if (self.len >= buffer.len) return @intCast(buffer.len);
        @memset(buffer[0..self.len], 'a');
        buffer[self.len] = 0;
        return @intCast(self.len);
    }
};

test "fillPathBuffer returns a path that fits the first buffer" {
    var fake: FakePath = .{ .len = 10 };
    const path = try fillPathBuffer(std.testing.allocator, &fake, FakePath.fill);
    defer std.testing.allocator.free(path);

    try std.testing.expectEqual(@as(usize, 10), path.len);
    try std.testing.expectEqual(@as(usize, win32.MAX_PATH), fake.largest_buffer);
}

test "fillPathBuffer tries the largest buffer" {
    // Longest path that fits only the last, MAX_PATH_BUFFER_LEN buffer.
    var fake: FakePath = .{ .len = MAX_PATH_BUFFER_LEN - 1 };
    const path = try fillPathBuffer(std.testing.allocator, &fake, FakePath.fill);
    defer std.testing.allocator.free(path);

    try std.testing.expectEqual(MAX_PATH_BUFFER_LEN - 1, path.len);
    try std.testing.expectEqual(@as(usize, MAX_PATH_BUFFER_LEN), fake.largest_buffer);
}

test "fillPathBuffer reports PathTooLong and frees the buffer once" {
    var fake: FakePath = .{ .len = MAX_PATH_BUFFER_LEN };
    try std.testing.expectError(
        PathError.PathTooLong,
        fillPathBuffer(std.testing.allocator, &fake, FakePath.fill),
    );
    try std.testing.expectEqual(@as(usize, MAX_PATH_BUFFER_LEN), fake.largest_buffer);
}

fn getModuleFileNameW(
    allocator: std.mem.Allocator,
    module: ?win32.HMODULE,
) (std.mem.Allocator.Error || std.posix.UnexpectedError || PathError)![:0]win32.WCHAR {
    return fillPathBuffer(allocator, module, struct {
        fn fill(m: ?win32.HMODULE, buffer: []win32.WCHAR) win32.DWORD {
            return win32.GetModuleFileNameW(m, @ptrCast(buffer.ptr), @intCast(buffer.len));
        }
    }.fill);
}

fn getLongPathNameW(
    allocator: std.mem.Allocator,
    path: win32.LPCWSTR,
) (std.mem.Allocator.Error || std.posix.UnexpectedError || PathError)![:0]win32.WCHAR {
    return fillPathBuffer(allocator, path, struct {
        fn fill(p: win32.LPCWSTR, buffer: []win32.WCHAR) win32.DWORD {
            return win32.GetLongPathNameW(p, @ptrCast(buffer.ptr), @intCast(buffer.len));
        }
    }.fill);
}

fn getModulePathW(
    allocator: std.mem.Allocator,
    module: ?win32.HMODULE,
) Error![:0]const win32.WCHAR {
    const full_path_wtf16 = getModuleFileNameW(
        allocator,
        module,
    ) catch |e| switch (e) {
        error.OutOfMemory => return Error.OutOfMemory,
        else => return Error.GetModuleFileNameFailed,
    };
    defer allocator.free(full_path_wtf16);

    const resolved_path_wtf16 = getLongPathNameW(
        allocator,
        full_path_wtf16,
    ) catch |e| switch (e) {
        error.OutOfMemory => return Error.OutOfMemory,
        else => return Error.GetLongPathNameFailed,
    };

    return resolved_path_wtf16;
}

pub fn getModulePathZ(
    allocator: std.mem.Allocator,
    module: ?win32.HMODULE,
) Error![:0]const u8 {
    const full_path_wtf16 = try getModulePathW(
        allocator,
        module,
    );
    defer allocator.free(full_path_wtf16);

    const full_path = try std.unicode.wtf16LeToWtf8AllocZ(
        allocator,
        full_path_wtf16,
    );

    return full_path;
}

test "module_path" {
    std.testing.refAllDecls(@This());
    _ = win32;
}
