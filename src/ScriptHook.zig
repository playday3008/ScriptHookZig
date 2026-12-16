//! ScriptHook Zig bindings
//!
//! Bindings for ScriptHookV (GTA V) and ScriptHookRDR2 (Red Dead Redemption 2).
//!
//! All public functions that interact with the ScriptHook DLL return errors instead of panicking,
//! allowing callers to handle failures gracefully.
//!
//! ## Thread Safety
//!
//! These bindings follow ScriptHook's threading model:
//! - Initialization is thread-safe (game detection, DLL handle and resolved functions are cached atomically)
//! - After initialization, functions should be called from the script thread only
//!   (this matches ScriptHook's requirement that natives be called from the script thread)

const std = @import("std");
const windows = std.os.windows;

const Types = @import("types.zig");

/// Errors that can occur during ScriptHook operations.
pub const Error = error{
    /// Failed to retrieve the module file name from the system.
    GetModuleFileNameFailed,
    /// Failed to convert a short path to a long path.
    GetLongPathNameFailed,
    /// The game executable is not recognized (must be GTA5, GTA5_Enhanced, or RDR2).
    UnsupportedGame,
    /// Failed to load the ScriptHook DLL (ScriptHookV.dll or ScriptHookRDR2.dll).
    DllLoadFailed,
    /// Failed to resolve a function from the ScriptHook DLL.
    FunctionResolutionFailed,
    /// Memory allocation failed.
    OutOfMemory,
    /// Neither the `getGameVersionInfo` export nor the game executable's version resource gave a version.
    GameVersionInfoUnavailable,
};

const Game = enum {
    GTAV,
    RDR2,
};

fn libraryName(game: Game) [*:0]const u16 {
    return switch (game) {
        .GTAV => std.unicode.utf8ToUtf16LeStringLiteral("ScriptHookV.dll"),
        .RDR2 => std.unicode.utf8ToUtf16LeStringLiteral("ScriptHookRDR2.dll"),
    };
}

extern "kernel32" fn GetModuleHandleW(
    lpModuleName: ?[*:0]const u16,
) callconv(.winapi) ?windows.HMODULE;

extern "kernel32" fn LoadLibraryW(
    lpLibFileName: [*:0]const u16,
) callconv(.winapi) ?windows.HMODULE;

extern "kernel32" fn GetProcAddress(
    hModule: windows.HMODULE,
    lpProcName: [*:0]const u8,
) callconv(.winapi) ?windows.FARPROC;

/// Cached result of `currentGame()`. `std.atomic.Value` cannot hold `?Game`,
/// so `.unknown` stands in for "not detected yet".
var detected_game: std.atomic.Value(enum(u8) { unknown, GTAV, RDR2 }) = .init(.unknown);

/// Detects the running game from the host executable name.
/// A successful detection is cached; failures are retried on the next call.
fn currentGame() Error!Game {
    switch (detected_game.load(.acquire)) {
        .unknown => {},
        .GTAV => return .GTAV,
        .RDR2 => return .RDR2,
    }

    const allocator = std.heap.page_allocator;

    const module_filename = try getModulePathZ(allocator, null);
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

var script_hook_module: std.atomic.Value(?windows.HMODULE) = .init(null);

/// Returns the ScriptHook DLL handle, loading the DLL only if it is not already mapped.
/// `scriptRegister()` is called from `DllMain`, where `LoadLibraryW` must be avoided,
/// so the already-loaded module is looked up first.
fn scriptHookModule() Error!windows.HMODULE {
    if (script_hook_module.load(.acquire)) |module| return module;

    const name = libraryName(try currentGame());
    const module = GetModuleHandleW(name) orelse
        LoadLibraryW(name) orelse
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

fn resolve(comptime T: type, comptime name: [:0]const u8) Error!T {
    const cache = symbolCache(name);
    if (cache.load(.acquire)) |func| return @ptrCast(func);

    const func = GetProcAddress(try scriptHookModule(), name) orelse
        return Error.FunctionResolutionFailed;

    cache.store(@ptrCast(func), .release);
    return @ptrCast(func);
}

// Texture

/// Creates a texture.
///
/// Returns internal texture ID, or an error if the function could not be resolved.
///
/// Texture deletion is performed automatically when game reloads scripts.\
/// Can be called only in the same thread as natives.
///
/// GTAV specific
pub fn createTexture(
    /// Full path to location of the texture file.
    filepath: [*:0]const u8,
) Error!c_int {
    const func = try resolve(
        *const fn ([*:0]const u8) callconv(.c) c_int,
        "?createTexture@@YAHPEBD@Z",
    );

    return func(filepath);
}

/// Draws a texture on screen.\
/// Can be called only in the same thread as natives.
///
/// Texture instance draw parameters are updated each time script performs corresponding call to `drawTexture()`
///
/// You should always check your textures layout for 16:9, 16:10 and 4:3 screen aspects,\
/// for ex. in 1280x720, 1440x900 and 1024x768 screen resolutions, use windowed mode for this
///
/// GTAV specific
pub fn drawTexture(
    /// Texture ID returned by `createTexture()`.
    id: c_int,
    /// The instance index. Each texture can have up to 64 different instances on screen at a time.
    index: c_int,
    /// Texture instance with low levels draw first.
    level: c_int,
    /// How long in milliseconds the texture instance should stay on screen.
    time: c_int,
    /// Width in screen space [0,1].
    size_x: f32,
    /// Height in screen space [0,1].
    size_y: f32,
    /// Center position in texture space [0,1].
    center_x: f32,
    /// Center position in texture space [0,1].
    center_y: f32,
    /// Position in screen space [0,1].
    pos_x: f32,
    /// Position in screen space [0,1].
    pos_y: f32,
    /// Normalized rotation [0,1].
    rotation: f32,
    /// Screen aspect ratio, used for size correction.
    scale_factor: f32,
    /// Red tint.
    r: f32,
    /// Green tint.
    g: f32,
    /// Blue tint.
    b: f32,
    /// Alpha value.
    a: f32,
) Error!void {
    const func = try resolve(
        *const fn (c_int, c_int, c_int, c_int, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32) callconv(.c) void,
        "?drawTexture@@YAXHHHHMMMMMMMMMMMM@Z",
    );

    func(
        id,
        index,
        level,
        time,
        size_x,
        size_y,
        center_x,
        center_y,
        pos_x,
        pos_y,
        rotation,
        scale_factor,
        r,
        g,
        b,
        a,
    );
}

/// `IDXGISwapChain::Present` callback
///
/// Called right before the actual Present method call, render test calls don't trigger callbacks
///
/// When the game uses DX10 it actually uses DX11 with DX10 feature level
///
/// Remember that you can't call natives inside:\
/// `void OnPresent(IDXGISwapChain *swapChain);`
///
/// GTAV specific
pub const PresentCallback = ?*const fn (swap_chain: ?*anyopaque) callconv(.c) void;

/// Register `IDXGISwapChain::Present` callback\
/// Must be called on DLL attach
///
/// GTAV specific
pub fn presentCallbackRegister(
    /// Callback function pointer of type `PresentCallback`.
    callback: PresentCallback,
) Error!void {
    const func = try resolve(
        *const fn (PresentCallback) callconv(.c) void,
        "?presentCallbackRegister@@YAXP6AXPEAX@Z@Z",
    );

    func(callback);
}

/// Unregister `IDXGISwapChain::Present` callback\
/// Must be called on DLL detach
///
/// GTAV specific
pub fn presentCallbackUnregister(
    /// Callback function pointer of type `PresentCallback`.
    callback: PresentCallback,
) Error!void {
    const func = try resolve(
        *const fn (PresentCallback) callconv(.c) void,
        "?presentCallbackUnregister@@YAXP6AXPEAX@Z@Z",
    );

    func(callback);
}

// Keyboard

/// Keyboard handler callback function type.
pub const KeyboardHandler = ?*const fn (
    /// [MSDN: Virtual-Key Codes](https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes)
    key: windows.DWORD,
    /// [MSDN: Repeat Count](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#repeat-count)
    repeats: windows.WORD,
    /// [MSDN: Scan Codes](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#scan-codes)
    scanCode: windows.BYTE,
    /// [MSDN: Extended-Key Flag](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#extended-key-flag)
    isExtended: windows.BOOL,
    /// [MSDN: Context Code](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#context-code)
    isWithAlt: windows.BOOL,
    /// [MSDN: Previous Key-State Flag](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#previous-key-state-flag)
    wasDownBefore: windows.BOOL,
    /// [MSDN: Transition-State Flag](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#transition-state-flag)
    isUpNow: windows.BOOL,
) callconv(.c) void;

/// Register keyboard handler\
/// Must be called on DLL attach
pub fn keyboardHandlerRegister(
    /// Callback function pointer of type `KeyboardHandler`.
    handler: KeyboardHandler,
) Error!void {
    const func = try resolve(
        *const fn (KeyboardHandler) callconv(.c) void,
        "?keyboardHandlerRegister@@YAXP6AXKGEHHHH@Z@Z",
    );

    func(handler);
}

/// Unregister keyboard handler\
/// Must be called on DLL detach
pub fn keyboardHandlerUnregister(
    /// Callback function pointer of type `KeyboardHandler`.
    handler: KeyboardHandler,
) Error!void {
    const func = try resolve(
        *const fn (KeyboardHandler) callconv(.c) void,
        "?keyboardHandlerUnregister@@YAXP6AXKGEHHHH@Z@Z",
    );

    func(handler);
}

// Scripts

/// Stops the current script execution for a specified amount of time.
pub fn scriptWait(
    /// The time in milliseconds to wait.
    time: windows.DWORD,
) Error!void {
    const func = try resolve(
        *const fn (windows.DWORD) callconv(.c) void,
        "?scriptWait@@YAXK@Z",
    );

    func(time);
}

/// Callback function type for the main script function.\
/// This function is called when the script is started by ScriptHook.
pub const ScriptMainCallback = ?*const fn () callconv(.c) void;

/// Registers a script module with ScriptHook.\
/// Should be called on DLL attach.
pub fn scriptRegister(
    /// This module handle.
    module: windows.HMODULE,
    /// Pointer to the main script function, which is called when the script is started.
    script_main: ScriptMainCallback,
) Error!void {
    const func = try resolve(
        *const fn (windows.HMODULE, ScriptMainCallback) callconv(.c) void,
        "?scriptRegister@@YAXPEAUHINSTANCE__@@P6AXXZ@Z",
    );

    func(module, script_main);
}

/// Registers a script module with ScriptHook.\
/// Should be called after `scriptRegister()` if you want to register an additional thread.
pub fn scriptRegisterAdditionalThread(
    /// This module handle.
    module: windows.HMODULE,
    /// Pointer to the main script function, which is called when the script is started.
    script_main: ScriptMainCallback,
) Error!void {
    const func = try resolve(
        *const fn (windows.HMODULE, ScriptMainCallback) callconv(.c) void,
        "?scriptRegisterAdditionalThread@@YAXPEAUHINSTANCE__@@P6AXXZ@Z",
    );

    func(module, script_main);
}

/// Unregisters a script module from ScriptHook.\
/// Should be called on DLL detach.
pub fn scriptUnregister(
    module: windows.HMODULE,
) Error!void {
    const func = try resolve(
        *const fn (windows.HMODULE) callconv(.c) void,
        "?scriptUnregister@@YAXPEAUHINSTANCE__@@@Z",
    );

    func(module);
}

/// Initializes the stack for a new script function call.
pub fn nativeInit(
    /// The function hash to call.
    hash: u64,
) Error!void {
    const func = try resolve(
        *const fn (u64) callconv(.c) void,
        "?nativeInit@@YAX_K@Z",
    );

    func(hash);
}

/// Pushes a function argument on the script function stack.
pub fn nativePush64(
    /// The argument value.
    val: u64,
) Error!void {
    const func = try resolve(
        *const fn (u64) callconv(.c) void,
        "?nativePush64@@YAX_K@Z",
    );

    func(val);
}

/// Executes the script function call.
///
/// Returns a pointer to the return value of the call.
pub fn nativeCall() Error!*u64 {
    const func = try resolve(
        *const fn () callconv(.c) *u64,
        "?nativeCall@@YAPEA_KXZ",
    );

    return func();
}

/// Alias for `scriptWait` function.
pub fn wait(
    /// The time in milliseconds to wait.
    time: windows.DWORD,
) Error!void {
    try scriptWait(time);
}

/// Alias for `scriptWait(0xFFFFFFFF)` function, which effectively waits indefinitely.
pub fn terminate() Error!void {
    try wait(0xFFFFFFFF);
}

/// Returns pointer to a global variable.\
/// IDs may differ between game versions.
pub fn getGlobalPtr(
    /// The variable ID to query.
    global_id: c_int,
) Error!?*u64 {
    const func = try resolve(
        *const fn (c_int) callconv(.c) ?*u64,
        "?getGlobalPtr@@YAPEA_KH@Z",
    );

    return func(global_id);
}

// World

/// Get vehicles from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of vehicles filled in the array.
pub fn worldGetAllVehicles(
    /// Array to fill with vehicle indexes.
    arr: [*]Types.Vehicle,
    /// Size of the array.
    arr_size: c_int,
) Error!c_int {
    const func = try resolve(
        *const fn ([*]Types.Vehicle, c_int) callconv(.c) c_int,
        "?worldGetAllVehicles@@YAHPEAHH@Z",
    );

    return func(arr, arr_size);
}

/// Get peds from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of peds filled in the array.
pub fn worldGetAllPeds(
    /// Array to fill with ped indexes.
    arr: [*]Types.Ped,
    /// Size of the array.
    arr_size: c_int,
) Error!c_int {
    const func = try resolve(
        *const fn ([*]Types.Ped, c_int) callconv(.c) c_int,
        "?worldGetAllPeds@@YAHPEAHH@Z",
    );

    return func(arr, arr_size);
}

/// Get objects from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of objects filled in the array.
pub fn worldGetAllObjects(
    /// Array to fill with object indexes.
    arr: [*]Types.Object,
    /// Size of the array.
    arr_size: c_int,
) Error!c_int {
    const func = try resolve(
        *const fn ([*]Types.Object, c_int) callconv(.c) c_int,
        "?worldGetAllObjects@@YAHPEAHH@Z",
    );

    return func(arr, arr_size);
}

/// Get pickups from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of pickups filled in the array.
pub fn worldGetAllPickups(
    /// Array to fill with pickup indexes.
    arr: [*]Types.Pickup,
    /// Size of the array.
    arr_size: c_int,
) Error!c_int {
    const func = try resolve(
        *const fn ([*]Types.Pickup, c_int) callconv(.c) c_int,
        "?worldGetAllPickups@@YAHPEAHH@Z",
    );

    return func(arr, arr_size);
}

// Misc

/// Returns a pointer to the base address of the script handle's object.
///
/// Object fields may differ between game versions.
pub fn getScriptHandleBaseAddress(
    /// The script handle to query.
    handle: c_int,
) Error![*c]windows.BYTE {
    const func = try resolve(
        *const fn (c_int) callconv(.c) [*c]windows.BYTE,
        "?getScriptHandleBaseAddress@@YAPEAEH@Z",
    );

    return func(handle);
}

/// Gets the game version enumeration value as specified by ScriptHookV/ScriptHookRDR2.
///
/// Returns an integer value that corresponds to the game version.
/// Cast to the appropriate game version enumeration type for GTAV or RDR2.
pub fn getGameVersion() Error!c_int {
    const func = try resolve(
        *const fn () callconv(.c) c_int,
        "?getGameVersion@@YA?AW4eGameVersion@@XZ",
    );

    return func();
}

pub const GameVersionGTAV = @import("gta5/version.zig").GameVersion;
pub const GameVersionRDR2 = @import("rdr2/version.zig").GameVersion;

/// Error returned when game version check fails.
pub const GameVersionError = error{
    /// The current game is not GTA V.
    NotGTAV,
    /// The current game is not RDR2.
    NotRDR2,
};

/// Gets the game version enumeration value as specified by ScriptHookV.
///
/// Returns an error if the game is not GTA V.
pub fn getGameVersionGTAV() (Error || GameVersionError)!GameVersionGTAV {
    if (try currentGame() != .GTAV) {
        return GameVersionError.NotGTAV;
    }

    return @enumFromInt(try getGameVersion());
}

/// Gets the game version enumeration value as specified by ScriptHookRDR2.
///
/// Returns an error if the game is not RDR2.
pub fn getGameVersionRDR2() (Error || GameVersionError)!GameVersionRDR2 {
    if (try currentGame() != .RDR2) {
        return GameVersionError.NotRDR2;
    }

    return @enumFromInt(try getGameVersion());
}

/// Game executable version, laid out like ScriptHookV's `GameVersionInfo`.
pub const GameVersionInfo = extern struct {
    major: u16,
    minor: u16,
    build: u16,
    revision: u16,

    /// Prints `major.minor.build.revision`. Use with the `{f}` format specifier.
    pub fn format(self: GameVersionInfo, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{d}.{d}.{d}.{d}", .{ self.major, self.minor, self.build, self.revision });
    }
};

/// Gets the game executable's file version.
///
/// On GTA V this uses ScriptHookV's `getGameVersionInfo` export, which exists since
/// ScriptHookV 1.0.3337.0 and parses the game executable's FileVersion.
/// Older ScriptHookV builds and RDR2 fall back to reading the executable's version resource.
/// ScriptHookRDR2 does not export `getGameVersionInfo`.
///
/// Returns `Error.GameVersionInfoUnavailable` if neither source gave a version.
pub fn getGameVersionInfo() Error!GameVersionInfo {
    const from_export: ?GameVersionInfo = switch (try currentGame()) {
        .GTAV => if (resolve(
            *const fn () callconv(.c) GameVersionInfo,
            "?getGameVersionInfo@@YA?AUGameVersionInfo@@XZ",
        )) |func| func() else |err| switch (err) {
            Error.FunctionResolutionFailed => null,
            else => |e| return e,
        },
        .RDR2 => null,
    };

    return chooseVersion(from_export, readModuleVersion(null)) orelse
        Error.GameVersionInfoUnavailable;
}

/// Returns whether natives can be called from the current thread.
///
/// Exported since ScriptHookV 1.0.3337.0; older builds return `Error.FunctionResolutionFailed`.
/// ScriptHookV's `nativeCall` does no thread check itself.
///
/// GTAV specific, ScriptHookRDR2 does not export it.
pub fn nativeCanExecuteInThisContext() Error!bool {
    const func = try resolve(
        *const fn () callconv(.c) bool,
        "?nativeCanExecuteInThisContext@@YA_NXZ",
    );

    return func();
}

/// Returns whether scripts were launched by a reload.
///
/// True after a dev-mode (ScriptHookV.dev) Ctrl+R reload.
/// Exported since ScriptHookV 1.0.3407.0; older builds return `Error.FunctionResolutionFailed`.
///
/// GTAV specific, ScriptHookRDR2 does not export it.
pub fn scriptsAreLaunchedUsingReloading() Error!bool {
    const func = try resolve(
        *const fn () callconv(.c) bool,
        "?scriptsAreLaunchedUsingReloading@@YA_NXZ",
    );

    return func();
}

fn isZeroVersion(v: GameVersionInfo) bool {
    return v.major == 0 and v.minor == 0 and v.build == 0 and v.revision == 0;
}

/// Returns the first of the two versions that is present and not all zeros, or null if neither is.
fn chooseVersion(
    /// Version from the `getGameVersionInfo` export. ScriptHookV returns zeros when its FileVersion parse failed.
    from_export: ?GameVersionInfo,
    /// Version from the executable's version resource, used if `from_export` is missing or all zeros.
    from_resource: ?GameVersionInfo,
) ?GameVersionInfo {
    if (from_export) |v| if (!isZeroVersion(v)) return v;
    if (from_resource) |v| if (!isZeroVersion(v)) return v;
    return null;
}

test "ScriptHook" {
    std.testing.refAllDecls(@This());
}

test "symbolCache gives each symbol its own slot" {
    var x: u8 = 0;
    symbolCache("?a@@YAXXZ").store(&x, .release);
    try std.testing.expectEqual(@as(?*anyopaque, &x), symbolCache("?a@@YAXXZ").load(.acquire));
    try std.testing.expectEqual(@as(?*anyopaque, null), symbolCache("?b@@YAXXZ").load(.acquire));
}

test "GameVersionInfo format" {
    var buf: [32]u8 = undefined;
    const v: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 3889, .revision = 0 };
    try std.testing.expectEqualStrings("1.0.3889.0", try std.fmt.bufPrint(&buf, "{f}", .{v}));
}

test "chooseVersion prefers a non-zero export, then the resource" {
    const a: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 3889, .revision = 0 };
    const b: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 1158, .revision = 13 };
    const zero: GameVersionInfo = .{ .major = 0, .minor = 0, .build = 0, .revision = 0 };
    try std.testing.expectEqual(@as(?GameVersionInfo, a), chooseVersion(a, b));
    try std.testing.expectEqual(@as(?GameVersionInfo, b), chooseVersion(null, b));
    try std.testing.expectEqual(@as(?GameVersionInfo, b), chooseVersion(zero, b));
    try std.testing.expectEqual(@as(?GameVersionInfo, null), chooseVersion(zero, null));
    try std.testing.expectEqual(@as(?GameVersionInfo, null), chooseVersion(null, zero));
}

test "parseVersionResource reads VS_FIXEDFILEINFO" {
    var bytes = [_]u8{0} ** 92;
    std.mem.writeInt(u32, bytes[40..44], 0xFEEF04BD, .little);
    std.mem.writeInt(u32, bytes[48..52], 0x00010000, .little); // 1.0
    std.mem.writeInt(u32, bytes[52..56], 0x0F310000, .little); // 3889.0
    try std.testing.expectEqual(@as(?GameVersionInfo, .{ .major = 1, .minor = 0, .build = 3889, .revision = 0 }), parseVersionResource(&bytes));
    bytes[40] = 0;
    try std.testing.expectEqual(@as(?GameVersionInfo, null), parseVersionResource(&bytes));
    try std.testing.expectEqual(@as(?GameVersionInfo, null), parseVersionResource(bytes[0..50]));
}

test "readModuleVersion on a module without a version resource" {
    // Zig test executables carry no VERSIONINFO resource. If this assumption is wrong,
    // assert a non-null result instead and note it in the commit body.
    try std.testing.expectEqual(@as(?GameVersionInfo, null), readModuleVersion(null));
}

/// Errors that can occur during path resolution.
const PathError = error{
    /// Path exceeds maximum supported length.
    PathTooLong,
};

/// Largest buffer, in UTF-16 code units, that `fillPathBuffer` tries:
/// MAX_PATH * 2^7 = 33,280, above the 32,767-character Windows path limit.
const MAX_PATH_BUFFER_LEN = windows.MAX_PATH << 7;

/// Calls `fill` with a buffer of MAX_PATH code units, doubling it up to
/// `MAX_PATH_BUFFER_LEN` until the result fits, and returns the result.
fn fillPathBuffer(
    allocator: std.mem.Allocator,
    context: anytype,
    /// Follows the Win32 path API convention: returns 0 on failure, the length without the terminator on success, and a value not less than the buffer length if the buffer was too small.
    comptime fill: fn (@TypeOf(context), []u16) windows.DWORD,
) (std.mem.Allocator.Error || std.posix.UnexpectedError || PathError)![:0]u16 {
    var buffer: []u16 = try allocator.alloc(u16, windows.MAX_PATH);
    errdefer allocator.free(buffer);

    while (true) {
        const size = fill(context, buffer);
        if (size == 0) {
            return windows.unexpectedError(windows.GetLastError());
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

    fn fill(self: *FakePath, buffer: []u16) windows.DWORD {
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
    try std.testing.expectEqual(@as(usize, windows.MAX_PATH), fake.largest_buffer);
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

extern "kernel32" fn GetModuleFileNameW(
    hModule: ?windows.HMODULE,
    lpFilename: [*]u16,
    nSize: windows.DWORD,
) callconv(.winapi) windows.DWORD;

fn getModuleFileNameW(
    allocator: std.mem.Allocator,
    module: ?windows.HMODULE,
) (std.mem.Allocator.Error || std.posix.UnexpectedError || PathError)![:0]u16 {
    return fillPathBuffer(allocator, module, struct {
        fn fill(m: ?windows.HMODULE, buffer: []u16) windows.DWORD {
            return GetModuleFileNameW(m, buffer.ptr, @intCast(buffer.len));
        }
    }.fill);
}

extern "kernel32" fn GetLongPathNameW(
    lpszShortPath: ?windows.LPCWSTR,
    lpszLongPath: ?windows.LPWSTR,
    cchBuffer: windows.DWORD,
) callconv(.winapi) windows.DWORD;

fn getLongPathNameW(
    allocator: std.mem.Allocator,
    path: [*:0]const u16,
) (std.mem.Allocator.Error || std.posix.UnexpectedError || PathError)![:0]u16 {
    return fillPathBuffer(allocator, path, struct {
        fn fill(p: [*:0]const u16, buffer: []u16) windows.DWORD {
            return GetLongPathNameW(p, @ptrCast(buffer.ptr), @intCast(buffer.len));
        }
    }.fill);
}

fn getModulePathW(
    allocator: std.mem.Allocator,
    module: ?windows.HMODULE,
) Error![:0]const u16 {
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

fn getModulePathZ(
    allocator: std.mem.Allocator,
    module: ?windows.HMODULE,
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

const HRSRC = *opaque {};
const HGLOBAL = *opaque {};

/// A resource name or type: an `LPCWSTR` that may hold a `MAKEINTRESOURCE` integer ID.
/// `[*:0]const u16` would demand 2-byte alignment, which odd IDs such as 1 do not have.
const ResourceId = *const anyopaque;

fn makeIntResource(comptime id: u16) ResourceId {
    return @ptrFromInt(id);
}

const RT_VERSION = makeIntResource(16);

extern "kernel32" fn FindResourceW(
    hModule: ?windows.HMODULE,
    lpName: ResourceId,
    lpType: ResourceId,
) callconv(.winapi) ?HRSRC;

extern "kernel32" fn LoadResource(
    hModule: ?windows.HMODULE,
    hResInfo: HRSRC,
) callconv(.winapi) ?HGLOBAL;

extern "kernel32" fn LockResource(
    hResData: HGLOBAL,
) callconv(.winapi) ?*anyopaque;

extern "kernel32" fn SizeofResource(
    hModule: ?windows.HMODULE,
    hResInfo: HRSRC,
) callconv(.winapi) windows.DWORD;

/// Reads the file version from a module's `VS_VERSION_INFO` resource (ID 1).
fn readModuleVersion(
    /// Module to read; `null` is the process executable.
    module: ?windows.HMODULE,
) ?GameVersionInfo {
    const info = FindResourceW(module, makeIntResource(1), RT_VERSION) orelse return null;
    const size = SizeofResource(module, info);
    const data = LockResource(LoadResource(module, info) orelse return null) orelse return null;
    const bytes: [*]const u8 = @ptrCast(data);
    return parseVersionResource(bytes[0..size]);
}

/// Extracts the FileVersion from a raw `VS_VERSION_INFO` resource.
fn parseVersionResource(
    /// Raw `VS_VERSION_INFO` resource data.
    bytes: []const u8,
) ?GameVersionInfo {
    // 6-byte header plus "VS_VERSION_INFO\0" as UTF-16 is 38 bytes,
    // and VS_FIXEDFILEINFO follows aligned to 4.
    const fixed_offset = 40;
    const fixed_size = 52; // sizeof(VS_FIXEDFILEINFO)
    if (bytes.len < fixed_offset + fixed_size) return null;
    const fixed = bytes[fixed_offset..][0..fixed_size];

    if (std.mem.readInt(u32, fixed[0..4], .little) != 0xFEEF04BD) return null;
    const ms = std.mem.readInt(u32, fixed[8..12], .little);
    const ls = std.mem.readInt(u32, fixed[12..16], .little);

    return .{
        .major = @truncate(ms >> 16),
        .minor = @truncate(ms),
        .build = @truncate(ls >> 16),
        .revision = @truncate(ls),
    };
}
