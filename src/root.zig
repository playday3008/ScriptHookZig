//! Root of the ScriptHookZig library
//!
//! Requires Zig 0.16.0.
//!
//! - `Hook` binds the ScriptHookV / ScriptHookRDR2 exports. Each export is one declaration named like the ScriptHook export: `Hook.drawTexture.get()` returns the function pointer, or null if it cannot be resolved (e.g. game not recognised, ScriptHook DLL could not be loaded, or this ScriptHook build lacks the export), `Hook.drawTexture.resolve()` returns the function pointer or the precise `Hook.Error`, and `Hook.load(.{ .scriptWait, .drawTexture })` resolves several at once into a struct of plain function pointers, or null if any of them cannot be resolved.
//! - Helpers live on the export they build on and return errors instead of null: `Hook.scriptWait.terminate()`, `Hook.getGameVersion.gtav()` / `.rdr2()` and `Hook.getGameVersionInfo.orResource()`.
//! - `Hook.getGameVersionInfo.orResource()` returns the game executable's version as `Hook.GameVersionInfo`, from ScriptHookV's export or, on older ScriptHookV builds and RDR2, from the executable's version resource.
//! - `Hook.nativeCanExecuteInThisContext` and `Hook.scriptsAreLaunchedUsingReloading` are GTA V only and need a recent ScriptHookV; otherwise their `get()` returns null.
//! - Natives that take or return a script `BOOL` use Zig `bool` with `Invoker.invoke`.
//! - `Joaat` functions run at runtime. Inside a function body, write `comptime Joaat.atStringHash(u32, "...")` to hash at compile time. A container-level `const` is already evaluated at comptime, and a `comptime` keyword there is a "redundant comptime keyword" compile error.
//!
//! ## Usage
//!
//! ### Fetch the module
//!
//! This will add module entry to your `build.zig.zon` file:
//!
//! ```sh
//! zig fetch --save git+<THIS_REPO_URL>
//! ```
//!
//! ### Setup in your Zig project
//!
//! By editing your `build.zig` file, you can include the `ScriptHookZig` module as a dependency.\
//! Here is an example of how to do this:
//!
//! ```zig
//! /// build.zig
//! // ...
//! const lib = b.addLibrary(.{ ... }); // Your library configuration
//!
//! // Add the ScriptHookZig dependency
//! const script_hook_v = b.dependency(
//!     "ScriptHookZig", // As defined in your build.zig.zon
//!     .{
//!         .target = target,
//!         .optimize = optimize,
//!     },
//! );
//!
//! // Add the import to your library
//! lib.root_module.addImport(
//!     "ScriptHookZig", // The name you want to use in your Zig code
//!     script_hook_v.module("ScriptHookZig"), // As defined inside the module
//! );
//! // ...
//! ```
//!
//! ## Acknowledgements
//!
//! - Alexander Blade's [ScriptHookV](http://www.dev-c.com/gtav/scripthookv/)
//! - Alexander Blade's [ScriptHookRDR2](http://www.dev-c.com/gtav/scripthookrdr2/)

const std = @import("std");

pub const Types = @import("types.zig");
pub const Invoker = @import("invoker.zig");
pub const Joaat = @import("joaat.zig");
pub const Hook = @import("ScriptHook.zig");

test "root" {
    std.testing.refAllDecls(@This());
}
