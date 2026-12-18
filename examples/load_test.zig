//! Load test for the self-check ASI: loads it the way an ASI loader in a game does, on a thread with little stack, then checks the log it wrote.
//!
//! The executable is named like a supported game's (`GTA5.exe`, `GTA5_Enhanced.exe` or `RDR2.exe`), so the library takes the path it takes in that game.
//! `zig build self-check-load-test` builds it once under each of these names and runs each with the ASI's path as its only argument.
//! No ScriptHook DLL (ScriptHookV.dll or ScriptHookRDR2.dll) is next to it, so the ASI logs that and stays loaded.

const std = @import("std");
const windows = std.os.windows;

const self_check = @import("self_check");

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;

    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) return fail("usage: {s} <path to ShzSelfCheck.asi>", .{args[0]});
    const asi_path = args[1];

    const log_path = try std.fs.path.join(arena, &.{ std.fs.path.dirname(asi_path) orelse ".", self_check.log_name });
    std.Io.Dir.cwd().deleteFile(io, log_path) catch |err| switch (err) {
        error.FileNotFound => {},
        else => return fail("cannot delete the stale {s}: {t}", .{ log_path, err }),
    };

    if (loader.run(try std.unicode.wtf8ToWtf16LeAllocZ(arena, asi_path))) |exit_code| return exit_code;

    const log = std.Io.Dir.cwd().readFileAlloc(io, log_path, arena, .limited(1 << 20)) catch |err|
        return fail("cannot read {s}: {t}", .{ log_path, err });
    var lines = std.mem.splitScalar(u8, log, '\n');
    var found: [expected_lines.len]bool = @splat(false);
    while (lines.next()) |line| {
        for (expected_lines, &found) |expected, *f| {
            if (std.mem.eql(u8, line, expected)) f.* = true;
        }
    }
    for (expected_lines, found) |expected, f| {
        if (!f) return fail("{s} lacks the line \"{s}\"; it contains:\n{s}", .{ log_path, expected, log });
    }

    std.log.info("self-check load test: loaded and freed on a {d} KB stack, log as expected", .{loader.stack_reservation / 1024});
    return 0;
}

/// Logs the failure and returns the exit code for it.
fn fail(comptime fmt: []const u8, args: anytype) u8 {
    std.log.err("self-check load test: " ++ fmt, args);
    return 1;
}

/// Loads the ASI on a thread with a small stack, as the game's ASI loader does.
const loader = struct {
    extern "kernel32" fn CreateThread(
        lpThreadAttributes: ?*windows.SECURITY_ATTRIBUTES,
        dwStackSize: windows.SIZE_T,
        lpStartAddress: *const windows.THREAD_START_ROUTINE,
        lpParameter: ?windows.LPVOID,
        dwCreationFlags: windows.DWORD,
        lpThreadId: ?*windows.DWORD,
    ) callconv(.winapi) ?windows.HANDLE;

    extern "kernel32" fn WaitForSingleObject(
        hHandle: windows.HANDLE,
        dwMilliseconds: windows.DWORD,
    ) callconv(.winapi) windows.DWORD;

    extern "kernel32" fn CloseHandle(
        hObject: windows.HANDLE,
    ) callconv(.winapi) windows.BOOL;

    extern "kernel32" fn LoadLibraryW(
        lpLibFileName: windows.LPCWSTR,
    ) callconv(.winapi) ?windows.HMODULE;

    extern "kernel32" fn FreeLibrary(
        hLibModule: windows.HMODULE,
    ) callconv(.winapi) windows.BOOL;

    /// Stack reserved for the thread that loads the ASI.
    /// The games (GTA5.exe and RDR2.exe) reserve 1 MB of stack for the thread whose loader runs the ASIs, and that thread has used part of it before the ASI loader runs.
    const stack_reservation = 256 * 1024;

    /// `CreateThread` flag: `dwStackSize` is the reservation, not the initial commit.
    const STACK_SIZE_PARAM_IS_A_RESERVATION = 0x00010000;
    const INFINITE = 0xFFFFFFFF;

    /// Last error of a failed `LoadLibraryW` in `thread`, or null if the ASI loaded.
    /// `run` reads it only after the thread has finished.
    var load_error: ?windows.Win32Error = null;

    /// Loads and frees the ASI on a thread with `stack_reservation` of stack, and waits for that thread to finish.
    /// Returns null if the ASI loaded, or the exit code after logging why it did not.
    fn run(
        /// Path of the ASI.
        path: [:0]const u16,
    ) ?u8 {
        const handle = CreateThread(null, stack_reservation, thread, @ptrCast(@constCast(path.ptr)), STACK_SIZE_PARAM_IS_A_RESERVATION, null) orelse
            return fail("CreateThread failed: Win32 error {d}", .{@intFromEnum(windows.GetLastError())});
        _ = WaitForSingleObject(handle, INFINITE);
        _ = CloseHandle(handle);

        if (load_error) |err| {
            return fail("LoadLibraryW of {f} on a {d} KB stack failed: Win32 error {d}", .{ std.unicode.fmtUtf16Le(path), stack_reservation / 1024, @intFromEnum(err) });
        }
        return null;
    }

    /// Loads the ASI, which runs its `DllMain` with process attach on this thread.
    /// Then frees it, which runs process detach.
    fn thread(
        /// Path of the ASI, as a `[*:0]const u16`.
        param: ?windows.LPVOID,
    ) callconv(.winapi) windows.DWORD {
        const path: [*:0]const u16 = @ptrCast(@alignCast(param));
        const module = LoadLibraryW(path) orelse {
            load_error = windows.GetLastError();
            return 1;
        };
        _ = FreeLibrary(module);
        return 0;
    }
};

/// Lines the ASI must have logged, in the format of its `logFn`: the first line of a load, and the failure to register without the ScriptHook DLL.
const expected_lines = [_][]const u8{
    "info: " ++ self_check.loaded_message,
    "error: scriptRegister: DllLoadFailed",
};
