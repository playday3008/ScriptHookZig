//! ShzSelfCheck: a ScriptHook script that exercises ScriptHookZig in the running game and appends what it finds to `ShzCheck.log` next to the ASI.
//!
//! Build with `zig build self-check`, copy `zig-out/bin/ShzSelfCheck.asi` into the game directory next to ScriptHookV.dll (or ScriptHookRDR2.dll), load into a session, then read `ShzCheck.log`.
//! The script logs through `std.log`, and every line reads like the output of `std.log.defaultLog`: `level(scope): message`.
//! `info(check)` is a passed check, `error` a failure, `info` a value to compare yourself, and `warning` an optional export this ScriptHook lacks.

const std = @import("std");
const windows = std.os.windows;

const ScriptHookZig = @import("ScriptHookZig");
const Hook = ScriptHookZig.Hook;
const Invoker = ScriptHookZig.Invoker;
const Joaat = ScriptHookZig.Joaat;
const Types = ScriptHookZig.Types;

/// Sends every `std.log` call to `ShzCheck.log`.
pub const std_options: std.Options = .{ .logFn = log_file.logFn };

/// Name of the log file, created next to the ASI.
pub const log_name = "ShzCheck.log";

/// First line of every load, so a reload adds a new run below the previous one.
pub const loaded_message = "=== ShzSelfCheck loaded ===";

/// Whether process attach registered `scriptMain`, so detach unregisters only what was registered.
var registered = false;

/// Entry point the Windows loader calls; Zig's DLL startup code forwards to it.
///
/// ScriptHook loads every `.asi` in the game directory and expects it to register its script on process attach and unregister it on detach.
/// A dev-mode reload (Ctrl+R with ScriptHookV.dev) unloads and reloads the ASI, so both run again on every reload.
pub fn DllMain(instance: windows.HINSTANCE, reason: windows.DWORD, reserved: ?windows.LPVOID) windows.BOOL {
    _ = reserved;

    // `fdwReason` values passed to `DllMain`; std does not declare them.
    const DLL_PROCESS_DETACH = 0;
    const DLL_PROCESS_ATTACH = 1;

    switch (reason) {
        DLL_PROCESS_ATTACH => {
            log_file.open(instance);
            std.log.info(loaded_message, .{});

            const scriptRegister = Hook.scriptRegister.resolve() catch |err| {
                std.log.err("scriptRegister: {t}", .{err});
                return .TRUE;
            };
            // Detach needs it; without it the script would stay registered after the ASI unloads.
            _ = Hook.scriptUnregister.resolve() catch |err| {
                std.log.err("scriptUnregister: {t}", .{err});
                return .TRUE;
            };
            // Log first: once registered, scriptMain may start writing to the log.
            std.log.info("DllMain: process attach, registering scriptMain", .{});
            scriptRegister(instance, scriptMain);
            registered = true;
        },
        DLL_PROCESS_DETACH => {
            if (registered) {
                // Attach resolved it before registering, so it is cached and not null.
                Hook.scriptUnregister.get().?(instance);
                std.log.info("DllMain: process detach, scriptMain unregistered", .{});
            } else {
                std.log.info("DllMain: process detach", .{});
            }
            log_file.close();
        },
        else => {},
    }
    return .TRUE;
}

/// `ShzCheck.log` next to the ASI, written with one `WriteFile` per line and nothing buffered, so a crash still leaves everything logged before it.
///
/// Plain kernel32 calls and small buffers, not `std.Io`: `DllMain` runs on the game's loader thread with little stack left.
/// In a Debug build the path handling of `std.Io` puts hundreds of KB on the stack, enough to make the ASI fail to load.
///
/// No lock: `DllMain` writes its attach lines before `scriptRegister` lets `scriptMain` run, and its detach line after `scriptUnregister`, so the two never write at the same time.
/// A lock could also hang the game on exit: Windows kills the script thread, possibly while it holds the lock, before calling `DllMain` with process detach.
const log_file = struct {
    extern "kernel32" fn GetModuleFileNameW(
        hModule: ?windows.HMODULE,
        lpFilename: windows.LPWSTR,
        nSize: windows.DWORD,
    ) callconv(.winapi) windows.DWORD;

    extern "kernel32" fn CreateFileW(
        lpFileName: windows.LPCWSTR,
        dwDesiredAccess: windows.ACCESS_MASK,
        dwShareMode: windows.FILE.SHARE,
        lpSecurityAttributes: ?*windows.SECURITY_ATTRIBUTES,
        dwCreationDisposition: windows.DWORD,
        dwFlagsAndAttributes: windows.FILE.ATTRIBUTE,
        hTemplateFile: ?windows.HANDLE,
    ) callconv(.winapi) windows.HANDLE;

    extern "kernel32" fn WriteFile(
        hFile: windows.HANDLE,
        lpBuffer: windows.LPCVOID,
        nNumberOfBytesToWrite: windows.DWORD,
        lpNumberOfBytesWritten: *windows.DWORD,
        lpOverlapped: ?*anyopaque,
    ) callconv(.winapi) windows.BOOL;

    extern "kernel32" fn CloseHandle(
        hObject: windows.HANDLE,
    ) callconv(.winapi) windows.BOOL;

    const file_name = std.unicode.utf8ToUtf16LeStringLiteral(log_name);

    /// `CreateFileW` disposition: open the file, or create it if it does not exist.
    const OPEN_ALWAYS = 4;

    /// Static, not on the stack, for the reason above.
    var path_w: [windows.PATH_MAX_WIDE]windows.WCHAR = undefined;
    var file: ?windows.HANDLE = null;

    /// Opens the log next to the ASI, not in the working directory, which is the game's and may differ from where the ASI lives.
    /// Logging stays off if this fails.
    fn open(
        /// This ASI's handle, as `DllMain` receives it.
        instance: windows.HINSTANCE,
    ) void {
        // Windows passes `DllMain` the module handle as an HINSTANCE, which is the same handle as an HMODULE.
        // Zig's std declares the two as distinct opaque types, hence the cast.
        const module: windows.HMODULE = @ptrCast(instance);
        // Not a `[N:0]` array: the buffer has no terminator until the call writes one.
        const len = GetModuleFileNameW(module, @ptrCast(&path_w), path_w.len);
        if (len == 0 or len >= path_w.len) return;

        // Replace the ASI's file name with the log's, keeping the separator.
        const dir_len = 1 + (std.mem.lastIndexOfAny(windows.WCHAR, path_w[0..len], &.{ '\\', '/' }) orelse return);
        const path_len = dir_len + file_name.len;
        if (path_len >= path_w.len) return;
        @memcpy(path_w[dir_len..path_len], file_name);
        path_w[path_len] = 0;

        // With `FILE_APPEND_DATA` alone, every write goes to the current end of the file.
        const handle = CreateFileW(
            path_w[0..path_len :0],
            .{ .SPECIFIC = .{ .FILE = .{ .APPEND_DATA = true } } },
            .{ .READ = true },
            null,
            OPEN_ALWAYS,
            .{ .NORMAL = true },
            null,
        );
        if (handle == windows.INVALID_HANDLE_VALUE) return;
        file = handle;
    }

    /// `std.Options.logFn`: writes `level(scope): message` like `std.log.defaultLog`, without its colors.
    /// The `(scope)` part is left out for the default scope.
    /// A line longer than the buffer is cut short and still ends with a newline.
    fn logFn(
        comptime level: std.log.Level,
        comptime scope: @EnumLiteral(),
        comptime format: []const u8,
        args: anytype,
    ) void {
        const handle = file orelse return;
        const prefix = comptime level.asText() ++ (if (scope == .default) "" else "(" ++ @tagName(scope) ++ ")") ++ ": ";
        var buffer: [512]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, prefix ++ format ++ "\n", args) catch blk: {
            // `bufPrint` fills the whole buffer before it reports that the rest does not fit.
            buffer[buffer.len - 1] = '\n';
            break :blk &buffer;
        };
        var written: windows.DWORD = undefined;
        _ = WriteFile(handle, text.ptr, @intCast(text.len), &written, null);
    }

    fn close() void {
        if (file) |handle| _ = CloseHandle(handle);
        file = null;
    }
};

/// The script.
/// ScriptHook runs it on the game's script thread, the only thread allowed to call natives; `scriptWait` hands control back to the game for one or more frames.
fn scriptMain() callconv(.c) void {
    check(true, "scriptMain", "reached after attach and scriptRegister", .{});

    // Resolved once up front and passed to the checks that wait, so a missing export fails here, before any check.
    const scriptWait = Hook.scriptWait.resolve() catch |err| {
        std.log.err("scriptWait: {t}", .{err});
        return;
    };

    const natives = detectGame();
    exportChecks();
    if (natives) |hashes| {
        nativeChecks(scriptWait, hashes) catch |err| std.log.err("Invoker.invoke: {t}", .{err});
    }

    std.log.info("scriptMain: checks done, idling", .{});
    Hook.scriptWait.terminate() catch |err| std.log.err("scriptWait.terminate: {t}", .{err});
}

/// Logs a check with an expected result in the `check` scope: `info(check)` if it passed, `error(check)` if it failed.
fn check(
    /// Whether the check passed.
    ok: bool,
    /// What was checked; the message starts with it.
    comptime name: []const u8,
    /// Format of the details after the name.
    comptime fmt: []const u8,
    /// Arguments for `fmt`.
    args: anytype,
) void {
    const log = std.log.scoped(.check);
    if (ok) {
        log.info(name ++ ": " ++ fmt, args);
    } else {
        log.err(name ++ ": " ++ fmt, args);
    }
}

/// Hashes of the natives the checks call through `Invoker.invoke`.
/// The natives exist in both games under the same names, but each game has its own hashes.
const Natives = struct {
    PLAYER_PED_ID: u64,
    DOES_ENTITY_EXIST: u64,
    IS_MODEL_VALID: u64,
    GET_GAME_TIMER: u64,

    const gtav: Natives = .{
        .PLAYER_PED_ID = 0xD80958FC74E988A6,
        .DOES_ENTITY_EXIST = 0x7239B21A38F536BA,
        .IS_MODEL_VALID = 0xC0296A2EDF545E92,
        .GET_GAME_TIMER = 0x9CD27B0045628463,
    };

    const rdr2: Natives = .{
        .PLAYER_PED_ID = 0x096275889B8E0EE0,
        .DOES_ENTITY_EXIST = 0xD42BD6EB2E0F1677,
        .IS_MODEL_VALID = 0x392C8D8E07B70EFC,
        .GET_GAME_TIMER = 0x4F67E8ECA7D3F667,
    };
};

/// Detects the game and logs its version.
/// Returns the game's native hashes, or null if the game could not be detected.
fn detectGame() ?Natives {
    // The version enums are non-exhaustive: a ScriptHook newer than this library reports versions it has no name for, and `@tagName` on such a value is illegal behaviour.
    if (Hook.getGameVersion.gtav()) |version| {
        logVersion("GTA V", std.enums.tagName(Hook.GameVersionGTAV, version), @intFromEnum(version));
        return .gtav;
    } else |err| switch (err) {
        error.NotGTAV => {},
        else => {
            std.log.err("getGameVersion: {t}", .{err});
            return null;
        },
    }

    if (Hook.getGameVersion.rdr2()) |version| {
        logVersion("RDR2", std.enums.tagName(Hook.GameVersionRDR2, version), @intFromEnum(version));
        return .rdr2;
    } else |err| switch (err) {
        error.NotRDR2 => {},
        else => {
            std.log.err("getGameVersion: {t}", .{err});
            return null;
        },
    }

    std.log.err("getGameVersion: not GTA V or RDR2, who are you?", .{});
    return null;
}

fn logVersion(
    /// Game name for the log line.
    game: []const u8,
    /// Version name, or null if this library has no name for the version.
    name: ?[]const u8,
    /// Version number as ScriptHook reported it.
    number: c_int,
) void {
    if (name) |n| {
        std.log.info("getGameVersion: {s} {s} ({d})", .{ game, n, number });
    } else {
        std.log.info("getGameVersion: {s} {d}", .{ game, number });
    }
}

/// Checks the exports that not every ScriptHook build has, and the version fallback.
/// A missing export is a warning, or info for drawTexture, never an error.
fn exportChecks() void {
    // Compare with the "File version" in the properties of the game executable.
    if (Hook.getGameVersionInfo.get()) |getGameVersionInfo| {
        std.log.info("getGameVersionInfo: {f}", .{getGameVersionInfo()});
    } else {
        std.log.warn("getGameVersionInfo: not exported by this ScriptHook", .{});
    }
    if (Hook.getGameVersionInfo.orResource()) |info| {
        std.log.info("getGameVersionInfo.orResource: {f}", .{info});
    } else |err| {
        std.log.err("getGameVersionInfo.orResource: {t}", .{err});
    }

    if (Hook.nativeCanExecuteInThisContext.get()) |canExecute| {
        const ok = canExecute();
        check(ok, "nativeCanExecuteInThisContext", "{}", .{ok});
    } else {
        std.log.warn("nativeCanExecuteInThisContext: not exported by this ScriptHook", .{});
    }

    // False on the first load, true after a Ctrl+R reload with ScriptHookV.dev.
    if (Hook.scriptsAreLaunchedUsingReloading.get()) |reloading| {
        std.log.info("scriptsAreLaunchedUsingReloading: {}", .{reloading()});
    } else {
        std.log.warn("scriptsAreLaunchedUsingReloading: not exported by this ScriptHook", .{});
    }

    // Only reported: whether the texture exports exist depends on the ScriptHook.
    std.log.info("drawTexture: {s}", .{if (Hook.drawTexture.get() != null) "present" else "absent"});
}

/// Calls natives through `Invoker.invoke`: the return type, the native's hash and a tuple of arguments.
/// A script BOOL is read as a Zig `bool`.
fn nativeChecks(
    /// Resolved `scriptWait`, so the game timer advances between the two reads.
    scriptWait: Hook.scriptWait.Fn,
    /// Native hashes of the running game.
    natives: Natives,
) Invoker.Error!void {
    const ped = try Invoker.invoke(Types.Ped, natives.PLAYER_PED_ID, .{});
    const exists = try Invoker.invoke(bool, natives.DOES_ENTITY_EXIST, .{ped});
    check(ped != 0 and exists, "PLAYER_PED_ID + DOES_ENTITY_EXIST", "ped {d}, exists {}", .{ ped, exists });

    // Michael in GTA V, Arthur in RDR2.
    // `comptime` makes the hash a constant in the binary; without it the hash is computed at runtime on every call.
    const player_zero = comptime Joaat.atStringHash(u32, "player_zero");
    const player_zero_valid = try Invoker.invoke(bool, natives.IS_MODEL_VALID, .{player_zero});
    check(player_zero_valid, "IS_MODEL_VALID player_zero", "hash 0x{X:0>8}, valid {}", .{ player_zero, player_zero_valid });

    // 0xDEADBEEF does not fit c_int, so the untyped literal is pushed as u32.
    const bogus_valid = try Invoker.invoke(bool, natives.IS_MODEL_VALID, .{0xDEADBEEF});
    check(!bogus_valid, "IS_MODEL_VALID 0xDEADBEEF", "valid {}", .{bogus_valid});

    const before = try Invoker.invoke(c_int, natives.GET_GAME_TIMER, .{});
    scriptWait(100);
    const after = try Invoker.invoke(c_int, natives.GET_GAME_TIMER, .{});
    check(after > before, "GET_GAME_TIMER around scriptWait(100)", "{d} -> {d}", .{ before, after });
}
