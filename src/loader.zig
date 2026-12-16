//! Game detection and lazy, cached resolution of ScriptHook DLL exports.

const std = @import("std");

const ScriptHook = @import("ScriptHook.zig");
const module_path = @import("module_path.zig");
const win32 = @import("win32.zig");

const Error = ScriptHook.Error;

pub const Game = enum {
    GTAV,
    RDR2,
};

fn libraryName(game: Game) [*:0]const u16 {
    return switch (game) {
        .GTAV => std.unicode.utf8ToUtf16LeStringLiteral("ScriptHookV.dll"),
        .RDR2 => std.unicode.utf8ToUtf16LeStringLiteral("ScriptHookRDR2.dll"),
    };
}

/// Cached result of `currentGame()`. `std.atomic.Value` cannot hold `?Game`,
/// so `.unknown` stands in for "not detected yet".
var detected_game: std.atomic.Value(enum(u8) { unknown, GTAV, RDR2 }) = .init(.unknown);

/// Detects the running game from the host executable name.
/// A successful detection is cached; failures are retried on the next call.
pub fn currentGame() Error!Game {
    switch (detected_game.load(.acquire)) {
        .unknown => {},
        .GTAV => return .GTAV,
        .RDR2 => return .RDR2,
    }

    const allocator = std.heap.page_allocator;

    const module_filename = try module_path.getModulePathZ(allocator, null);
    defer allocator.free(module_filename);

    const module_name = std.fs.path.stem(module_filename);

    if (std.mem.eql(u8, module_name, "GTA5") or
        std.mem.eql(u8, module_name, "GTA5_Enhanced"))
    {
        detected_game.store(.GTAV, .release);
        return .GTAV;
    } else if (std.mem.eql(u8, module_name, "RDR2")) {
        detected_game.store(.RDR2, .release);
        return .RDR2;
    } else {
        return Error.UnsupportedGame;
    }
}

var script_hook_module: std.atomic.Value(?win32.HMODULE) = .init(null);

/// Returns the ScriptHook DLL handle, loading the DLL only if it is not already mapped.
/// `scriptRegister()` is called from `DllMain`, where `LoadLibraryW` must be avoided,
/// so the already-loaded module is looked up first.
pub fn scriptHookModule() Error!win32.HMODULE {
    if (script_hook_module.load(.acquire)) |module| return module;

    const name = libraryName(try currentGame());
    const module = win32.GetModuleHandleW(name) orelse
        win32.LoadLibraryW(name) orelse
        return Error.DllLoadFailed;

    script_hook_module.store(module, .release);
    return module;
}

/// Returns the cache slot for the exported symbol `name`.
fn symbolCache(comptime name: [:0]const u8) *std.atomic.Value(?*anyopaque) {
    const S = struct {
        // Referencing `name` makes each instantiation a distinct type. Without it,
        // every symbol would share one `slot`.
        const symbol = name;
        var slot: std.atomic.Value(?*anyopaque) = .init(null);
    };
    return &S.slot;
}

pub fn resolve(comptime T: type, comptime name: [:0]const u8) Error!T {
    const cache = symbolCache(name);
    if (cache.load(.acquire)) |func| return @ptrCast(func);

    const func = win32.GetProcAddress(try scriptHookModule(), name) orelse
        return Error.FunctionResolutionFailed;

    cache.store(@ptrCast(func), .release);
    return @ptrCast(func);
}

test "loader" {
    std.testing.refAllDecls(@This());
    _ = module_path;
    _ = win32;
}

test "symbolCache gives each symbol its own slot" {
    var x: u8 = 0;
    symbolCache("?a@@YAXXZ").store(&x, .release);
    try std.testing.expectEqual(@as(?*anyopaque, &x), symbolCache("?a@@YAXXZ").load(.acquire));
    try std.testing.expectEqual(@as(?*anyopaque, null), symbolCache("?b@@YAXXZ").load(.acquire));
}
