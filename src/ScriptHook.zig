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

const Types = @import("types.zig");
const exports = @import("export.zig");
const game_version = @import("game_version.zig");
const loader = @import("loader.zig");
const win32 = @import("win32.zig");

const resolve = loader.resolve;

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

/// Resolves several exports at once.
///
/// Returns a struct whose fields are the resolved function pointers, named like the exports, or null if any of them cannot be resolved.
pub fn load(
    /// Tuple of enum literals naming the exports, e.g. `.{ .scriptWait, .drawTexture }`. A misspelled name is a compile error.
    comptime names: anytype,
) ?exports.Loaded(@This(), names) {
    return exports.load(@This(), names);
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
    key: win32.DWORD,
    /// [MSDN: Repeat Count](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#repeat-count)
    repeats: win32.WORD,
    /// [MSDN: Scan Codes](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#scan-codes)
    scanCode: win32.BYTE,
    /// [MSDN: Extended-Key Flag](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#extended-key-flag)
    isExtended: win32.BOOL,
    /// [MSDN: Context Code](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#context-code)
    isWithAlt: win32.BOOL,
    /// [MSDN: Previous Key-State Flag](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#previous-key-state-flag)
    wasDownBefore: win32.BOOL,
    /// [MSDN: Transition-State Flag](https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input#transition-state-flag)
    isUpNow: win32.BOOL,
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
    time: win32.DWORD,
) Error!void {
    const func = try resolve(
        *const fn (win32.DWORD) callconv(.c) void,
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
    module: win32.HMODULE,
    /// Pointer to the main script function, which is called when the script is started.
    script_main: ScriptMainCallback,
) Error!void {
    const func = try resolve(
        *const fn (win32.HMODULE, ScriptMainCallback) callconv(.c) void,
        "?scriptRegister@@YAXPEAUHINSTANCE__@@P6AXXZ@Z",
    );

    func(module, script_main);
}

/// Registers a script module with ScriptHook.\
/// Should be called after `scriptRegister()` if you want to register an additional thread.
pub fn scriptRegisterAdditionalThread(
    /// This module handle.
    module: win32.HMODULE,
    /// Pointer to the main script function, which is called when the script is started.
    script_main: ScriptMainCallback,
) Error!void {
    const func = try resolve(
        *const fn (win32.HMODULE, ScriptMainCallback) callconv(.c) void,
        "?scriptRegisterAdditionalThread@@YAXPEAUHINSTANCE__@@P6AXXZ@Z",
    );

    func(module, script_main);
}

/// Unregisters a script module from ScriptHook.\
/// Should be called on DLL detach.
pub fn scriptUnregister(
    module: win32.HMODULE,
) Error!void {
    const func = try resolve(
        *const fn (win32.HMODULE) callconv(.c) void,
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
    time: win32.DWORD,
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
) Error![*c]win32.BYTE {
    const func = try resolve(
        *const fn (c_int) callconv(.c) [*c]win32.BYTE,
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
    if (try loader.currentGame() != .GTAV) {
        return GameVersionError.NotGTAV;
    }

    return @enumFromInt(try getGameVersion());
}

/// Gets the game version enumeration value as specified by ScriptHookRDR2.
///
/// Returns an error if the game is not RDR2.
pub fn getGameVersionRDR2() (Error || GameVersionError)!GameVersionRDR2 {
    if (try loader.currentGame() != .RDR2) {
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
    const from_export: ?GameVersionInfo = switch (try loader.currentGame()) {
        .GTAV => if (resolve(
            *const fn () callconv(.c) GameVersionInfo,
            "?getGameVersionInfo@@YA?AUGameVersionInfo@@XZ",
        )) |func| func() else |err| switch (err) {
            Error.FunctionResolutionFailed => null,
            else => |e| return e,
        },
        .RDR2 => null,
    };

    return game_version.chooseVersion(from_export, game_version.readModuleVersion(null)) orelse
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

test "ScriptHook" {
    std.testing.refAllDecls(@This());
    _ = exports;
    _ = game_version;
    _ = loader;
    _ = win32;
}

test "GameVersionInfo format" {
    var buf: [32]u8 = undefined;
    const v: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 3889, .revision = 0 };
    try std.testing.expectEqualStrings("1.0.3889.0", try std.fmt.bufPrint(&buf, "{f}", .{v}));
}
