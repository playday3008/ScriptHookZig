//! Zig wrapper for ScriptHookV / ScriptHookRDR2.
//!
//! Requires Zig 0.16.0.
//!
//! - `Hook` binds the ScriptHookV / ScriptHookRDR2 exports. Each export is one declaration named like the ScriptHook export: `Hook.drawTexture.get()` returns the function pointer, or null if it cannot be resolved (e.g. game not recognised, ScriptHook DLL could not be loaded, or this ScriptHook build lacks the export), `Hook.drawTexture.resolve()` returns the function pointer or the precise `Hook.Error`, and `Hook.load(.{ .scriptWait, .drawTexture })` resolves several at once into a struct of plain function pointers, or null if any of them cannot be resolved.
//! - Helpers live on the export they build on and return errors instead of null: `Hook.scriptWait.terminate()`, `Hook.getGameVersion.gtav()` / `.rdr2()` and `Hook.getGameVersionInfo.orResource()`.
//! - `Hook.getGameVersionInfo.orResource()` returns the game executable's version as `Hook.GameVersionInfo`, from ScriptHookV's export or, on older ScriptHookV builds and RDR2, from the executable's version resource.
//! - `Hook.nativeCanExecuteInThisContext` and `Hook.scriptsAreLaunchedUsingReloading` are GTA V only and need a recent ScriptHookV; otherwise their `get()` returns null.
//! - Natives that take or return a script `BOOL` use Zig `bool` with `Invoker.invoke`.
//! - `Joaat` functions run at runtime. Inside a function body, write `comptime Joaat.atStringHash(u32, "...")` to hash at compile time. A container-level `const` is already evaluated at comptime, and a `comptime` keyword there is a "redundant comptime keyword" compile error.

const std = @import("std");

pub const Types = @import("types.zig");
pub const Invoker = @import("invoker.zig");
pub const Joaat = @import("joaat.zig");
pub const Hook = @import("ScriptHook.zig");

test "root" {
    std.testing.refAllDecls(@This());
}
