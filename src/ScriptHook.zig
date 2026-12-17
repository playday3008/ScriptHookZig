//! ScriptHook Zig bindings
//!
//! Bindings for ScriptHookV (GTA V) and ScriptHookRDR2 (Red Dead Redemption 2).
//!
//! Every export is declared once, named like the ScriptHook export.
//! `get()` resolves it, or returns null if it cannot be resolved (e.g. game not recognised, ScriptHook DLL could not be loaded, or this ScriptHook build lacks the export).
//! `resolve()` resolves it too, but returns the precise error instead of null, as the helpers and `Invoker` do.
//! `load()` resolves several at once.
//! Helpers built on an export (`scriptWait.terminate()`, `getGameVersion.gtav()` / `.rdr2()`, `getGameVersionInfo.orResource()`) return errors instead of panicking.
//!
//! ## Thread Safety
//!
//! These bindings follow ScriptHook's threading model:
//! - Initialization is thread-safe (game detection, DLL handle and resolved functions are cached atomically)
//! - Natives, and the exports documented as callable only in the same thread as natives, run on a script thread, e.g. in the function passed to `scriptRegister`.
//! - The register and unregister exports run in `DllMain`, on process attach and detach.

const std = @import("std");

const Invoker = @import("invoker.zig");
const Types = @import("types.zig");
const exports = @import("export.zig");
const game_version = @import("game_version.zig");
const loader = @import("loader.zig");
const win32 = @import("win32.zig");

const Export = exports.Export;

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

test load {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = load(.{ .createTexture, .drawTexture, .scriptWait }) orelse return;
    const logo = sh.createTexture("C:\\textures\\logo.png");
    const aspect_ratio = Invoker.invoke(f32, 0xF1307EF624A80D87, .{false}) catch return; // GET_ASPECT_RATIO on GTA V
    while (true) {
        sh.drawTexture(logo, 0, 0, 100, 0.1, 0.1, 0.5, 0.5, 0.9, 0.1, 0.0, aspect_ratio, 1.0, 1.0, 1.0, 1.0);
        sh.scriptWait(0);
    }
}

// Texture

/// Creates a texture.
///
/// Returns internal texture ID.
///
/// Texture deletion is performed automatically when game reloads scripts.\
/// Can be called only in the same thread as natives.
///
/// GTAV specific
pub const createTexture = Export(
    "?createTexture@@YAHPEBD@Z",
    fn (
        /// Full path to location of the texture file.
        filepath: [*:0]const u8,
    ) callconv(.c) c_int,
    null,
);

test createTexture {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const create = createTexture.get() orelse return;
    const logo = create("C:\\textures\\logo.png");
    const aspect_ratio = Invoker.invoke(f32, 0xF1307EF624A80D87, .{false}) catch return; // GET_ASPECT_RATIO on GTA V
    if (drawTexture.get()) |draw| draw(logo, 0, 0, 100, 0.1, 0.1, 0.5, 0.5, 0.9, 0.1, 0.0, aspect_ratio, 1.0, 1.0, 1.0, 1.0);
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
pub const drawTexture = Export(
    "?drawTexture@@YAXHHHHMMMMMMMMMMMM@Z",
    fn (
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
    ) callconv(.c) void,
    null,
);

test drawTexture {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = load(.{ .createTexture, .drawTexture }) orelse return;
    const logo = sh.createTexture("C:\\textures\\logo.png");
    // The screen aspect ratio corrects the texture size.
    const aspect_ratio = Invoker.invoke(f32, 0xF1307EF624A80D87, .{false}) catch return; // GET_ASPECT_RATIO on GTA V
    // Instance 0 at level 0 for 100 ms: a square 0.1 of the screen width on each side, its centre at (0.9, 0.1), not rotated, untinted.
    // A real mod draws this every frame; the time only has to cover the gap to the next call.
    sh.drawTexture(logo, 0, 0, 100, 0.1, 0.1, 0.5, 0.5, 0.9, 0.1, 0.0, aspect_ratio, 1.0, 1.0, 1.0, 1.0);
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
pub const PresentCallback = ?*const fn (
    /// The game's `IDXGISwapChain`.
    swap_chain: ?*anyopaque,
) callconv(.c) void;

test PresentCallback {
    const Overlay = struct {
        fn onPresent(swap_chain: ?*anyopaque) callconv(.c) void {
            // Draw through the swap chain here; natives cannot be called.
            _ = swap_chain;
        }
    };
    // On DLL attach (DllMain, process attach).
    if (presentCallbackRegister.get()) |register| register(Overlay.onPresent);
}

/// Register `IDXGISwapChain::Present` callback\
/// Must be called on DLL attach
///
/// GTAV specific
pub const presentCallbackRegister = Export(
    "?presentCallbackRegister@@YAXP6AXPEAX@Z@Z",
    fn (
        /// Callback function pointer of type `PresentCallback`.
        callback: PresentCallback,
    ) callconv(.c) void,
    null,
);

test presentCallbackRegister {
    const Overlay = struct {
        fn onPresent(_: ?*anyopaque) callconv(.c) void {}
    };
    // On DLL attach (DllMain, process attach).
    if (presentCallbackRegister.get()) |register| register(Overlay.onPresent);
}

/// Unregister `IDXGISwapChain::Present` callback\
/// Must be called on DLL detach
///
/// GTAV specific
pub const presentCallbackUnregister = Export(
    "?presentCallbackUnregister@@YAXP6AXPEAX@Z@Z",
    fn (
        /// Callback function pointer of type `PresentCallback`.
        callback: PresentCallback,
    ) callconv(.c) void,
    null,
);

test presentCallbackUnregister {
    const Overlay = struct {
        fn onPresent(_: ?*anyopaque) callconv(.c) void {}
    };
    // On DLL detach, with the same handler passed to presentCallbackRegister.
    if (presentCallbackUnregister.get()) |unregister| unregister(Overlay.onPresent);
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

test KeyboardHandler {
    const Keys = struct {
        /// Set by the handler, read and cleared by the script.
        var menu_toggled: std.atomic.Value(bool) = .init(false);

        fn onKey(
            key: win32.DWORD,
            _: win32.WORD,
            _: win32.BYTE,
            _: win32.BOOL,
            _: win32.BOOL,
            was_down_before: win32.BOOL,
            is_up_now: win32.BOOL,
        ) callconv(.c) void {
            // F5 (VK_F5) went down, not an auto-repeat while held.
            if (key == 0x74 and !was_down_before.toBool() and !is_up_now.toBool()) menu_toggled.store(true, .release);
        }
    };
    // On DLL attach (DllMain, process attach).
    if (keyboardHandlerRegister.get()) |register| register(Keys.onKey);
}

/// Register keyboard handler\
/// Must be called on DLL attach
pub const keyboardHandlerRegister = Export(
    "?keyboardHandlerRegister@@YAXP6AXKGEHHHH@Z@Z",
    fn (
        /// Callback function pointer of type `KeyboardHandler`.
        handler: KeyboardHandler,
    ) callconv(.c) void,
    null,
);

test keyboardHandlerRegister {
    const Keys = struct {
        fn onKey(_: win32.DWORD, _: win32.WORD, _: win32.BYTE, _: win32.BOOL, _: win32.BOOL, _: win32.BOOL, _: win32.BOOL) callconv(.c) void {}
    };
    // On DLL attach (DllMain, process attach).
    if (keyboardHandlerRegister.get()) |register| register(Keys.onKey);
}

/// Unregister keyboard handler\
/// Must be called on DLL detach
pub const keyboardHandlerUnregister = Export(
    "?keyboardHandlerUnregister@@YAXP6AXKGEHHHH@Z@Z",
    fn (
        /// Callback function pointer of type `KeyboardHandler`.
        handler: KeyboardHandler,
    ) callconv(.c) void,
    null,
);

test keyboardHandlerUnregister {
    const Keys = struct {
        fn onKey(_: win32.DWORD, _: win32.WORD, _: win32.BYTE, _: win32.BOOL, _: win32.BOOL, _: win32.BOOL, _: win32.BOOL) callconv(.c) void {}
    };
    // On DLL detach, with the same handler passed to keyboardHandlerRegister.
    if (keyboardHandlerUnregister.get()) |unregister| unregister(Keys.onKey);
}

// Scripts

/// Stops the current script execution for a specified amount of time.
///
/// `scriptWait.terminate()` calls `scriptWait(0xFFFFFFFF)`, which effectively waits indefinitely.
pub const scriptWait = Export(
    "?scriptWait@@YAXK@Z",
    fn (
        /// The time in milliseconds to wait.
        time: win32.DWORD,
    ) callconv(.c) void,
    struct {
        /// Calls `scriptWait(0xFFFFFFFF)`, which effectively waits indefinitely.
        pub fn terminate() Error!void {
            const func = try scriptWait.resolve();
            func(0xFFFFFFFF);
        }
    },
);

test scriptWait {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const wait = scriptWait.get() orelse return;
    wait(0); // hands control back to the game for a frame
    wait(5000);
    scriptWait.terminate() catch return;
}

/// Callback function type for the main script function.\
/// This function is called when the script is started by ScriptHook.
pub const ScriptMainCallback = ?*const fn () callconv(.c) void;

test ScriptMainCallback {
    const Script = struct {
        fn main() callconv(.c) void {
            const wait = scriptWait.get() orelse return;
            while (true) {
                // One frame of work: natives can be called here.
                wait(0);
            }
        }
    };
    const callback: ScriptMainCallback = Script.main;
    _ = callback;
}

/// Registers a script module with ScriptHook.\
/// Should be called on DLL attach.
pub const scriptRegister = Export(
    "?scriptRegister@@YAXPEAUHINSTANCE__@@P6AXXZ@Z",
    fn (
        /// This module's handle, as `DllMain` receives it.
        module: win32.HINSTANCE,
        /// Pointer to the main script function, which is called when the script is started.
        script_main: ScriptMainCallback,
    ) callconv(.c) void,
    null,
);

test scriptRegister {
    const Script = struct {
        fn main() callconv(.c) void {}

        /// Called from `DllMain` on process attach, with the module handle `DllMain` gets.
        fn attach(module: win32.HINSTANCE) void {
            const register = scriptRegister.get() orelse return;
            register(module, main);
        }
    };
    _ = &Script.attach;
}

/// Registers a script module with ScriptHook.\
/// Should be called after `scriptRegister()` if you want to register an additional thread.
pub const scriptRegisterAdditionalThread = Export(
    "?scriptRegisterAdditionalThread@@YAXPEAUHINSTANCE__@@P6AXXZ@Z",
    fn (
        /// This module's handle, as `DllMain` receives it.
        module: win32.HINSTANCE,
        /// Pointer to the main script function, which is called when the script is started.
        script_main: ScriptMainCallback,
    ) callconv(.c) void,
    null,
);

test scriptRegisterAdditionalThread {
    const Script = struct {
        fn main() callconv(.c) void {}
        fn background() callconv(.c) void {}

        /// Called from `DllMain` on process attach, with the module handle `DllMain` gets.
        fn attach(module: win32.HINSTANCE) void {
            const sh = load(.{ .scriptRegister, .scriptRegisterAdditionalThread }) orelse return;
            sh.scriptRegister(module, main);
            sh.scriptRegisterAdditionalThread(module, background);
        }
    };
    _ = &Script.attach;
}

/// Unregisters a script module from ScriptHook.\
/// Should be called on DLL detach.
pub const scriptUnregister = Export(
    "?scriptUnregister@@YAXPEAUHINSTANCE__@@@Z",
    fn (
        /// This module's handle, as `DllMain` receives it.
        module: win32.HINSTANCE,
    ) callconv(.c) void,
    null,
);

test scriptUnregister {
    const Script = struct {
        /// Called from `DllMain` on process detach, with the module handle `DllMain` gets.
        fn detach(module: win32.HINSTANCE) void {
            if (scriptUnregister.get()) |unregister| unregister(module);
        }
    };
    _ = &Script.detach;
}

/// Initializes the stack for a new script function call.
pub const nativeInit = Export(
    "?nativeInit@@YAX_K@Z",
    fn (
        /// The function hash to call.
        hash: u64,
    ) callconv(.c) void,
    null,
);

test nativeInit {
    // PLAYER_PED_ID() on GTA V without `Invoker`: init with the hash, push the arguments (none here), call.
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = load(.{ .nativeInit, .nativeCall }) orelse return;
    sh.nativeInit(0xD80958FC74E988A6);
    const ped: Types.Ped = @bitCast(@as(u32, @truncate(sh.nativeCall().*)));
    std.log.info("player ped {d}", .{ped});
}

/// Pushes a function argument on the script function stack.
pub const nativePush64 = Export(
    "?nativePush64@@YAX_K@Z",
    fn (
        /// The argument value.
        val: u64,
    ) callconv(.c) void,
    null,
);

test nativePush64 {
    // IS_MODEL_VALID(joaat("player_zero")) on GTA V without `Invoker`: one push per argument, in order.
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = load(.{ .nativeInit, .nativePush64, .nativeCall }) orelse return;
    sh.nativeInit(0xC0296A2EDF545E92);
    sh.nativePush64(0x0D7114C9);
    const valid = @as(u32, @truncate(sh.nativeCall().*)) != 0;
    std.log.info("player_zero valid: {}", .{valid});
}

/// Executes the script function call.
///
/// Returns a pointer to the return value of the call.
pub const nativeCall = Export(
    "?nativeCall@@YAPEA_KXZ",
    fn () callconv(.c) *u64,
    null,
);

test nativeCall {
    // GET_GAME_TIMER() on GTA V without `Invoker`: a script INT is the low 32 bits of the first slot.
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = load(.{ .nativeInit, .nativeCall }) orelse return;
    sh.nativeInit(0x9CD27B0045628463);
    const now: c_int = @bitCast(@as(u32, @truncate(sh.nativeCall().*)));
    std.log.info("game timer {d} ms", .{now});
}

/// Returns pointer to a global variable.\
/// IDs may differ between game versions.
pub const getGlobalPtr = Export(
    "?getGlobalPtr@@YAPEA_KH@Z",
    fn (
        /// The variable ID to query.
        global_id: c_int,
    ) callconv(.c) ?*u64,
    null,
);

test getGlobalPtr {
    // Global IDs differ between game versions: read a global only on a build it was checked on.
    const info = getGameVersionInfo.orResource() catch return;
    if (info.build != 3889) return;
    const getGlobal = getGlobalPtr.get() orelse return;
    const global = getGlobal(262145) orelse return;
    std.log.info("global 262145 = {d}", .{global.*});
}

// World

/// Get vehicles from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of vehicles filled in the array.
pub const worldGetAllVehicles = Export(
    "?worldGetAllVehicles@@YAHPEAHH@Z",
    fn (
        /// Array to fill with vehicle indexes.
        arr: [*]Types.Vehicle,
        /// Size of the array.
        arr_size: c_int,
    ) callconv(.c) c_int,
    null,
);

test worldGetAllVehicles {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const getAll = worldGetAllVehicles.get() orelse return;
    var vehicles: [1024]Types.Vehicle = undefined;
    const count = getAll(&vehicles, vehicles.len);
    for (vehicles[0..@intCast(count)]) |vehicle| std.log.info("vehicle {d}", .{vehicle});
}

/// Get peds from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of peds filled in the array.
pub const worldGetAllPeds = Export(
    "?worldGetAllPeds@@YAHPEAHH@Z",
    fn (
        /// Array to fill with ped indexes.
        arr: [*]Types.Ped,
        /// Size of the array.
        arr_size: c_int,
    ) callconv(.c) c_int,
    null,
);

test worldGetAllPeds {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const getAll = worldGetAllPeds.get() orelse return;
    var peds: [1024]Types.Ped = undefined;
    const count = getAll(&peds, peds.len);
    for (peds[0..@intCast(count)]) |ped| std.log.info("ped {d}", .{ped});
}

/// Get objects from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of objects filled in the array.
pub const worldGetAllObjects = Export(
    "?worldGetAllObjects@@YAHPEAHH@Z",
    fn (
        /// Array to fill with object indexes.
        arr: [*]Types.Object,
        /// Size of the array.
        arr_size: c_int,
    ) callconv(.c) c_int,
    null,
);

test worldGetAllObjects {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const getAll = worldGetAllObjects.get() orelse return;
    var objects: [1024]Types.Object = undefined;
    const count = getAll(&objects, objects.len);
    for (objects[0..@intCast(count)]) |object| std.log.info("object {d}", .{object});
}

/// Get pickups from internal pools
///
/// Can be called only in the same thread as natives
///
/// Returns the count of pickups filled in the array.
pub const worldGetAllPickups = Export(
    "?worldGetAllPickups@@YAHPEAHH@Z",
    fn (
        /// Array to fill with pickup indexes.
        arr: [*]Types.Pickup,
        /// Size of the array.
        arr_size: c_int,
    ) callconv(.c) c_int,
    null,
);

test worldGetAllPickups {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const getAll = worldGetAllPickups.get() orelse return;
    var pickups: [1024]Types.Pickup = undefined;
    const count = getAll(&pickups, pickups.len);
    for (pickups[0..@intCast(count)]) |pickup| std.log.info("pickup {d}", .{pickup});
}

// Misc

/// Returns a pointer to the base address of the script handle's object.
///
/// Object fields may differ between game versions.
pub const getScriptHandleBaseAddress = Export(
    "?getScriptHandleBaseAddress@@YAPEAEH@Z",
    fn (
        /// The script handle to query.
        handle: c_int,
    ) callconv(.c) [*c]win32.BYTE,
    null,
);

test getScriptHandleBaseAddress {
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = load(.{ .worldGetAllPeds, .getScriptHandleBaseAddress }) orelse return;
    var peds: [1024]Types.Ped = undefined;
    const count = sh.worldGetAllPeds(&peds, peds.len);
    for (peds[0..@intCast(count)]) |ped| std.log.info("ped {d} at {*}", .{ ped, sh.getScriptHandleBaseAddress(ped) });
}

/// Gets the game version enumeration value as specified by ScriptHookV/ScriptHookRDR2.
/// Deprecated on GTA V: ScriptHookV keeps it only for compatibility with existing code.
///
/// Returns an integer value that corresponds to the game version.
/// Cast to the appropriate game version enumeration type for GTAV or RDR2,
/// or use `getGameVersion.gtav()` / `getGameVersion.rdr2()`, which also check the game.
pub const getGameVersion = Export(
    "?getGameVersion@@YA?AW4eGameVersion@@XZ",
    fn () callconv(.c) c_int,
    struct {
        /// Gets the game version enumeration value as specified by ScriptHookV.
        /// Deprecated, like getGameVersion on GTA V.
        ///
        /// Returns an error if the game is not GTA V.
        pub fn gtav() (Error || GameVersionError)!GameVersionGTAV {
            if (try loader.currentGame() != .GTAV) {
                return GameVersionError.NotGTAV;
            }

            const func = try getGameVersion.resolve();
            return @enumFromInt(func());
        }

        /// Gets the game version enumeration value as specified by ScriptHookRDR2.
        ///
        /// Returns an error if the game is not RDR2.
        pub fn rdr2() (Error || GameVersionError)!GameVersionRDR2 {
            if (try loader.currentGame() != .RDR2) {
                return GameVersionError.NotRDR2;
            }

            const func = try getGameVersion.resolve();
            return @enumFromInt(func());
        }
    },
);

test getGameVersion {
    // A ScriptHook newer than this library reports versions without a name here, and `@tagName` on those is illegal.
    if (getGameVersion.gtav()) |version| {
        std.log.info("GTA V {?s}", .{std.enums.tagName(GameVersionGTAV, version)});
    } else |_| if (getGameVersion.rdr2()) |version| {
        std.log.info("RDR2 {?s}", .{std.enums.tagName(GameVersionRDR2, version)});
    } else |_| {}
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

test GameVersionInfo {
    var buf: [32]u8 = undefined;
    const v: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 3889, .revision = 0 };
    try std.testing.expectEqualStrings("1.0.3889.0", try std.fmt.bufPrint(&buf, "{f}", .{v}));
}

/// Gets the game executable's file version, parsed by ScriptHookV from the executable's FileVersion.
///
/// Exists since ScriptHookV 1.0.3337.0; ScriptHookRDR2 does not export it.
/// `getGameVersionInfo.orResource()` falls back to the executable's version resource.
///
/// GTAV specific
pub const getGameVersionInfo = Export(
    "?getGameVersionInfo@@YA?AUGameVersionInfo@@XZ",
    fn () callconv(.c) GameVersionInfo,
    struct {
        /// Gets the game executable's file version.
        ///
        /// On GTA V this uses ScriptHookV's `getGameVersionInfo` export, which exists since
        /// ScriptHookV 1.0.3337.0 and parses the game executable's FileVersion.
        /// Older ScriptHookV builds and RDR2 fall back to reading the executable's version resource.
        /// ScriptHookRDR2 does not export `getGameVersionInfo`.
        ///
        /// Returns `Error.GameVersionInfoUnavailable` if neither source gave a version.
        pub fn orResource() Error!GameVersionInfo {
            const from_export: ?GameVersionInfo = switch (try loader.currentGame()) {
                .GTAV => if (getGameVersionInfo.resolve()) |func| func() else |err| switch (err) {
                    Error.FunctionResolutionFailed => null,
                    else => |e| return e,
                },
                .RDR2 => null,
            };

            return game_version.chooseVersion(from_export, game_version.readModuleVersion(null)) orelse
                Error.GameVersionInfoUnavailable;
        }
    },
);

test getGameVersionInfo {
    if (getGameVersionInfo.get()) |versionInfo| std.log.info("game {f}", .{versionInfo()});
    // Also on older ScriptHookV builds and on RDR2:
    const info = getGameVersionInfo.orResource() catch return;
    std.log.info("game {f}", .{info});
}

test "helpers propagate the game detection error" {
    try std.testing.expectError(Error.UnsupportedGame, scriptWait.terminate());
    try std.testing.expectError(Error.UnsupportedGame, getGameVersion.gtav());
    try std.testing.expectError(Error.UnsupportedGame, getGameVersion.rdr2());
    try std.testing.expectError(Error.UnsupportedGame, getGameVersionInfo.orResource());
}

test "helpers have their signatures" {
    try std.testing.expectEqual(fn () Error!void, @TypeOf(scriptWait.terminate));
    try std.testing.expectEqual(fn () (Error || GameVersionError)!GameVersionGTAV, @TypeOf(getGameVersion.gtav));
    try std.testing.expectEqual(fn () (Error || GameVersionError)!GameVersionRDR2, @TypeOf(getGameVersion.rdr2));
    try std.testing.expectEqual(fn () Error!GameVersionInfo, @TypeOf(getGameVersionInfo.orResource));
}

/// Returns whether natives can be called from the current thread.
///
/// Exported since ScriptHookV 1.0.3337.0; on older builds `get()` returns null.
/// ScriptHookV's `nativeCall` does no thread check itself.
///
/// GTAV specific, ScriptHookRDR2 does not export it.
pub const nativeCanExecuteInThisContext = Export(
    "?nativeCanExecuteInThisContext@@YA_NXZ",
    fn () callconv(.c) bool,
    null,
);

test nativeCanExecuteInThisContext {
    if (nativeCanExecuteInThisContext.get()) |canExecute| {
        std.log.info("natives can be called here: {}", .{canExecute()});
    }
}

/// Returns whether scripts were launched by a reload.
///
/// True after a dev-mode (ScriptHookV.dev) Ctrl+R reload.
/// Exported since ScriptHookV 1.0.3407.0; on older builds `get()` returns null.
///
/// GTAV specific, ScriptHookRDR2 does not export it.
pub const scriptsAreLaunchedUsingReloading = Export(
    "?scriptsAreLaunchedUsingReloading@@YA_NXZ",
    fn () callconv(.c) bool,
    null,
);

test scriptsAreLaunchedUsingReloading {
    if (scriptsAreLaunchedUsingReloading.get()) |reloading| {
        if (!reloading()) std.log.info("first load, not a dev-mode reload", .{});
    }
}

/// MSVC x64 name of a `__cdecl` free function, as the export table spells it.
/// Covers only the types the exports use, without back-references: no export repeats a multi-character parameter type.
fn mangle(
    /// Name of the function.
    comptime name: []const u8,
    /// Function type of the export.
    comptime F: type,
) []const u8 {
    const encoded = comptime mangleType(F);
    // The SDK's `getGameVersion` returns `enum eGameVersion`, which the binding declares as `c_int` (`H`).
    if (comptime std.mem.eql(u8, name, "getGameVersion") and @typeInfo(F).@"fn".return_type == c_int) {
        return "?" ++ name ++ "@@YA?AW4eGameVersion@@" ++ encoded[1..];
    }
    return "?" ++ name ++ "@@YA" ++ encoded;
}

/// MSVC type code of `T`.
/// A function type is encoded as its return type, parameter types and terminator.
fn mangleType(comptime T: type) []const u8 {
    return switch (T) {
        void => "X",
        bool => "_N",
        c_int, win32.BOOL => "H",
        f32 => "M",
        u64 => "_K",
        win32.DWORD => "K",
        win32.WORD => "G",
        win32.BYTE => "E",
        anyopaque => "X",
        [*:0]const u8 => "PEBD",
        win32.HINSTANCE => "PEAUHINSTANCE__@@",
        GameVersionInfo => "UGameVersionInfo@@",
        else => switch (@typeInfo(T)) {
            .optional => |o| mangleType(o.child),
            .pointer => |p| (if (@typeInfo(p.child) == .@"fn") "P6A" else if (p.is_const) "PEB" else "PEA") ++ mangleType(p.child),
            .@"fn" => |f| blk: {
                const ret = f.return_type.?;
                // A struct returned by value is marked `?A`.
                var out: []const u8 = (if (@typeInfo(ret) == .@"struct") "?A" else "") ++ mangleType(ret);
                if (f.params.len == 0) break :blk out ++ "XZ";
                for (f.params) |param| out = out ++ mangleType(param.type.?);
                break :blk out ++ "@Z";
            },
            else => @compileError("mangle: no MSVC type code for " ++ @typeName(T)),
        },
    };
}

/// Every export with the mangled name of the wrapper it replaced.
const export_table = [_]struct { name: []const u8, mangled: []const u8 }{
    // zig fmt: off
    .{ .name = "createTexture",                    .mangled = "?createTexture@@YAHPEBD@Z" },
    .{ .name = "drawTexture",                      .mangled = "?drawTexture@@YAXHHHHMMMMMMMMMMMM@Z" },
    .{ .name = "presentCallbackRegister",          .mangled = "?presentCallbackRegister@@YAXP6AXPEAX@Z@Z" },
    .{ .name = "presentCallbackUnregister",        .mangled = "?presentCallbackUnregister@@YAXP6AXPEAX@Z@Z" },
    .{ .name = "keyboardHandlerRegister",          .mangled = "?keyboardHandlerRegister@@YAXP6AXKGEHHHH@Z@Z" },
    .{ .name = "keyboardHandlerUnregister",        .mangled = "?keyboardHandlerUnregister@@YAXP6AXKGEHHHH@Z@Z" },
    .{ .name = "scriptWait",                       .mangled = "?scriptWait@@YAXK@Z" },
    .{ .name = "scriptRegister",                   .mangled = "?scriptRegister@@YAXPEAUHINSTANCE__@@P6AXXZ@Z" },
    .{ .name = "scriptRegisterAdditionalThread",   .mangled = "?scriptRegisterAdditionalThread@@YAXPEAUHINSTANCE__@@P6AXXZ@Z" },
    .{ .name = "scriptUnregister",                 .mangled = "?scriptUnregister@@YAXPEAUHINSTANCE__@@@Z" },
    .{ .name = "nativeInit",                       .mangled = "?nativeInit@@YAX_K@Z" },
    .{ .name = "nativePush64",                     .mangled = "?nativePush64@@YAX_K@Z" },
    .{ .name = "nativeCall",                       .mangled = "?nativeCall@@YAPEA_KXZ" },
    .{ .name = "getGlobalPtr",                     .mangled = "?getGlobalPtr@@YAPEA_KH@Z" },
    .{ .name = "worldGetAllVehicles",              .mangled = "?worldGetAllVehicles@@YAHPEAHH@Z" },
    .{ .name = "worldGetAllPeds",                  .mangled = "?worldGetAllPeds@@YAHPEAHH@Z" },
    .{ .name = "worldGetAllObjects",               .mangled = "?worldGetAllObjects@@YAHPEAHH@Z" },
    .{ .name = "worldGetAllPickups",               .mangled = "?worldGetAllPickups@@YAHPEAHH@Z" },
    .{ .name = "getScriptHandleBaseAddress",       .mangled = "?getScriptHandleBaseAddress@@YAPEAEH@Z" },
    .{ .name = "getGameVersion",                   .mangled = "?getGameVersion@@YA?AW4eGameVersion@@XZ" },
    .{ .name = "getGameVersionInfo",               .mangled = "?getGameVersionInfo@@YA?AUGameVersionInfo@@XZ" },
    .{ .name = "nativeCanExecuteInThisContext",    .mangled = "?nativeCanExecuteInThisContext@@YA_NXZ" },
    .{ .name = "scriptsAreLaunchedUsingReloading", .mangled = "?scriptsAreLaunchedUsingReloading@@YA_NXZ" },
    // zig fmt: on
};

test "every export is declared once with its mangled name" {
    comptime var declared = 0;
    inline for (@typeInfo(@This()).@"struct".decls) |decl| {
        const T = @TypeOf(@field(@This(), decl.name));
        if (@typeInfo(T) == .@"struct" and @hasField(T, "symbol")) declared += 1;
    }
    try std.testing.expectEqual(23, export_table.len);
    try std.testing.expectEqual(export_table.len, declared);

    inline for (export_table, 0..) |row, i| {
        try std.testing.expectEqualStrings(row.mangled, @field(@This(), row.name).symbol);
        try std.testing.expectEqualStrings(row.mangled, mangle(row.name, @typeInfo(@field(@This(), row.name).Fn).pointer.child));
        try std.testing.expect(@field(@This(), row.name).get() == null);
        try std.testing.expectError(Error.UnsupportedGame, @field(@This(), row.name).resolve());
        for (export_table[0..i]) |prev| {
            try std.testing.expect(!std.mem.eql(u8, prev.name, row.name));
            try std.testing.expect(!std.mem.eql(u8, prev.mangled, row.mangled));
        }
    }
}

test "ScriptHook" {
    std.testing.refAllDecls(@This());
    _ = exports;
    _ = game_version;
    _ = loader;
    _ = win32;
}
