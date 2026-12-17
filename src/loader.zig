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

/// Cached result of `currentGame()`. `std.atomic.Value` cannot hold `?Game`.
var detected_game: std.atomic.Value(enum(u8) {
    /// Not detected yet.
    unknown,
    /// Detected, but not a supported game.
    unsupported,
    GTAV,
    RDR2,
}) = .init(.unknown);

/// Detects the running game from the host executable name.
/// The result is cached, including `error.UnsupportedGame`; only errors reading the
/// executable path (out of memory, module path errors) are retried on the next call.
pub fn currentGame() Error!Game {
    switch (detected_game.load(.acquire)) {
        .unknown => {},
        .unsupported => return Error.UnsupportedGame,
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
        detected_game.store(.unsupported, .release);
        return Error.UnsupportedGame;
    }
}

test "currentGame remembers that the game is not recognised" {
    // The test executable is neither GTA5.exe nor RDR2.exe.
    try std.testing.expectError(Error.UnsupportedGame, currentGame());
    try std.testing.expectEqual(.unsupported, detected_game.load(.acquire));
    try std.testing.expectError(Error.UnsupportedGame, currentGame());
}

/// Cache slot of `scriptHookModule()`, in the same form as the export slots of `symbolCache`.
var script_hook_module: std.atomic.Value(?*anyopaque) = .init(null);

/// Returns the ScriptHook DLL handle, loading the DLL only if it is not already mapped.
/// `scriptRegister()` is called from `DllMain`, where `LoadLibraryW` must be avoided,
/// so the already-loaded module is looked up first. The handle and `error.DllLoadFailed`
/// are cached; errors of `currentGame()` are cached or retried as described there.
pub fn scriptHookModule() Error!win32.HMODULE {
    const Lookup = struct {
        fn find(_: @This()) Error!?win32.HMODULE {
            const name = libraryName(try currentGame());
            return win32.GetModuleHandleW(name) orelse win32.LoadLibraryW(name);
        }
    };
    return @ptrCast(try cachedLookup(&script_hook_module, Lookup{}, Error.DllLoadFailed));
}

/// Resolves an export of the ScriptHook DLL.
/// The address and `error.FunctionResolutionFailed` for a missing export are cached per export.
pub fn resolve(
    /// Function pointer type to return the export as.
    comptime T: type,
    /// Mangled name of the export.
    comptime name: [:0]const u8,
) Error!T {
    const Lookup = struct {
        fn find(_: @This()) Error!?win32.FARPROC {
            return win32.GetProcAddress(try scriptHookModule(), name);
        }
    };
    return @ptrCast(try cachedLookup(symbolCache(name), Lookup{}, Error.FunctionResolutionFailed));
}

fn libraryName(game: Game) [*:0]const u16 {
    return switch (game) {
        .GTAV => std.unicode.utf8ToUtf16LeStringLiteral("ScriptHookV.dll"),
        .RDR2 => std.unicode.utf8ToUtf16LeStringLiteral("ScriptHookRDR2.dll"),
    };
}

/// Stored in a cache slot to remember that the lookup found nothing. Its address lies in
/// this module's own data, so no export or module handle of another DLL can equal it.
var not_found_marker: u8 = 0;

/// Returns the pointer cached in `slot`, or calls `lookup.find()` and caches its outcome.
/// Errors of `lookup.find()` are returned without caching, so the next call retries.
/// Two threads racing on an empty slot may both look up and store; both store the same outcome.
fn cachedLookup(
    /// Cache slot; null while nothing is cached.
    slot: *std.atomic.Value(?*anyopaque),
    /// Has `find()`, returning the pointer, null if nothing was found, or an error.
    lookup: anytype,
    /// Returned for a null result of `lookup.find()`, now and on every later call.
    comptime not_found: Error,
) Error!*anyopaque {
    if (slot.load(.acquire)) |ptr| {
        if (ptr == @as(*anyopaque, &not_found_marker)) return not_found;
        return ptr;
    }
    const ptr = try lookup.find() orelse {
        slot.store(&not_found_marker, .release);
        return not_found;
    };
    slot.store(ptr, .release);
    return ptr;
}

/// Stand-in for a ScriptHook lookup: returns `result` and counts how often it was asked.
const CountingLookup = struct {
    result: Error!?*anyopaque,
    calls: usize = 0,

    fn find(self: *CountingLookup) Error!?*anyopaque {
        self.calls += 1;
        return self.result;
    }
};

test "cachedLookup returns a found pointer and looks it up only once" {
    var export_stub: u8 = 0;
    var slot: std.atomic.Value(?*anyopaque) = .init(null);
    var lookup: CountingLookup = .{ .result = &export_stub };

    try std.testing.expectEqual(@as(*anyopaque, &export_stub), try cachedLookup(&slot, &lookup, Error.FunctionResolutionFailed));
    try std.testing.expectEqual(@as(*anyopaque, &export_stub), try cachedLookup(&slot, &lookup, Error.FunctionResolutionFailed));
    try std.testing.expectEqual(1, lookup.calls);
}

test "cachedLookup remembers a missing export" {
    var slot: std.atomic.Value(?*anyopaque) = .init(null);
    var lookup: CountingLookup = .{ .result = null };

    try std.testing.expectError(Error.FunctionResolutionFailed, cachedLookup(&slot, &lookup, Error.FunctionResolutionFailed));
    try std.testing.expectError(Error.FunctionResolutionFailed, cachedLookup(&slot, &lookup, Error.FunctionResolutionFailed));
    try std.testing.expectEqual(1, lookup.calls);
}

test "cachedLookup passes a lookup error through and leaves the slot empty" {
    var slot: std.atomic.Value(?*anyopaque) = .init(null);
    var lookup: CountingLookup = .{ .result = Error.DllLoadFailed };

    try std.testing.expectError(Error.DllLoadFailed, cachedLookup(&slot, &lookup, Error.FunctionResolutionFailed));
    try std.testing.expectEqual(@as(?*anyopaque, null), slot.load(.acquire));
}

/// Returns the cache slot of an exported symbol: null until the first lookup, then the export's address or the not-found marker of `cachedLookup`.
fn symbolCache(
    /// Mangled name of the exported symbol.
    comptime name: [:0]const u8,
) *std.atomic.Value(?*anyopaque) {
    const S = struct {
        // Referencing `name` makes each instantiation a distinct type. Without it,
        // every symbol would share one `slot`.
        const symbol = name;
        var slot: std.atomic.Value(?*anyopaque) = .init(null);
    };
    return &S.slot;
}

test "symbolCache gives each symbol its own slot" {
    var x: u8 = 0;
    symbolCache("?a@@YAXXZ").store(&x, .release);
    try std.testing.expectEqual(@as(?*anyopaque, &x), symbolCache("?a@@YAXXZ").load(.acquire));
    try std.testing.expectEqual(@as(?*anyopaque, null), symbolCache("?b@@YAXXZ").load(.acquire));
}

test "loader" {
    std.testing.refAllDecls(@This());
    _ = module_path;
    _ = win32;
}
