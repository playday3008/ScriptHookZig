# ScriptHookZig

Zig wrapper for ScriptHookV/ScriptHookRDR2.

## Examples

- [GTAV Beast Hunt Helper](https://github.com/playday3008/GTAV-Beast-Hunt-Helper)

## Requirements

- Zig 0.16.0

## Upgrading from 0.1.x

- Zig 0.16.0 is required.
- Joaat calls inside function bodies need `comptime` to hash at compile time. Without it they now compile to a runtime call, with no error.
- `Hook.Error` (and `Invoker.Error`, the same set) has a new member, `GameVersionInfoUnavailable`, so exhaustive switches over it need a new prong.
- Exports are no longer wrapper functions returning `Hook.Error!T`. Each one is a declaration with `get()`, which returns the function pointer or null if it cannot be resolved (e.g. game not recognised, ScriptHook DLL could not be loaded, or this ScriptHook build lacks the export), and `resolve()`, which returns the function pointer or the precise `Hook.Error`. The closest match to the old call is `try Hook.scriptWait(0)` becoming `(try Hook.scriptWait.resolve())(0)`. Better, resolve once before the loop with `const scriptWait = try Hook.scriptWait.resolve();` or `const scriptWait = Hook.scriptWait.get() orelse return;`, then call `scriptWait(0)` in the loop, or resolve several at once with `Hook.load(.{ .scriptWait, .drawTexture })`.
- `Hook.scriptRegister`, `Hook.scriptRegisterAdditionalThread` and `Hook.scriptUnregister` take an `HINSTANCE`, the handle `DllMain` receives, instead of an `HMODULE`.
- `Hook.wait` is gone; use `Hook.scriptWait`.
- `Hook.terminate()` is now `Hook.scriptWait.terminate()`.
- `Hook.getGameVersionGTAV()` / `Hook.getGameVersionRDR2()` are now `Hook.getGameVersion.gtav()` / `Hook.getGameVersion.rdr2()`; `Hook.getGameVersion` itself is an export like the others (`Hook.getGameVersion.get()`).
- The game executable's version, with the fallback to its version resource, is `Hook.getGameVersionInfo.orResource()`; `Hook.getGameVersionInfo.get()` is the bare ScriptHookV export.

## Usage

### Fetch the module

This will add module entry to your `build.zig.zon` file:

```sh
zig fetch --save git+<THIS_REPO_URL>
```

### Setup in your Zig project

By editing your `build.zig` file, you can include the `ScriptHookZig` module as a dependency.\
Here is an example of how to do this:

```zig
/// build.zig
// ...
// Add the ScriptHookZig dependency
const script_hook_v = b.dependency(
    "ScriptHookZig", // As defined in your build.zig.zon
    .{
        .target = target,
        .optimize = optimize,
    },
);

const lib = b.addLibrary(.{ // Your library configuration
    // ...
    .root_module = b.createModule(.{
        // ...
        .imports = &.{
            // ...
            // Add the import to your library
            .{
                .name = "ScriptHookZig",
                .module = script_hook_v.module("ScriptHookZig"),
            },
        },
    }),
});
// ...
```

### Usage in your Zig code

Importing:

```zig
const ScriptHookZig = @import("ScriptHookZig");
const Hook = ScriptHookZig.Hook;
```

Using:

<details><summary>Types</summary>
<p>

```zig
_ = ScriptHookZig.Types.Void;
_ = ScriptHookZig.Types.Any;
_ = ScriptHookZig.Types.uint;
_ = ScriptHookZig.Types.Hash;
_ = ScriptHookZig.Types.Blip;
_ = ScriptHookZig.Types.Cam;
_ = ScriptHookZig.Types.Camera;
_ = ScriptHookZig.Types.CarGenerator;
_ = ScriptHookZig.Types.ColourIndex;
_ = ScriptHookZig.Types.CoverPoint;
_ = ScriptHookZig.Types.Entity;
_ = ScriptHookZig.Types.FireId;
_ = ScriptHookZig.Types.Group;
_ = ScriptHookZig.Types.Interior;
_ = ScriptHookZig.Types.ItemSet;
_ = ScriptHookZig.Types.Object;
_ = ScriptHookZig.Types.Ped;
_ = ScriptHookZig.Types.Pickup;
_ = ScriptHookZig.Types.Player;
_ = ScriptHookZig.Types.ScrHandle;
_ = ScriptHookZig.Types.Sphere;
_ = ScriptHookZig.Types.TaskSequence;
_ = ScriptHookZig.Types.Texture;
_ = ScriptHookZig.Types.TextureDict;
_ = ScriptHookZig.Types.Train;
_ = ScriptHookZig.Types.Vehicle;
_ = ScriptHookZig.Types.Weapon;
_ = ScriptHookZig.Types.Vector2;
_ = ScriptHookZig.Types.Vector3;
_ = ScriptHookZig.Types.Vector4;
```

</p>
</details>

<details><summary>Invoker</summary>
<p>

```zig
_ = ScriptHookZig.Invoker.push;
_ = ScriptHookZig.Invoker.invoke;
```

Natives returning or taking a script `BOOL` use Zig `bool` with `Invoker.invoke`.

Untyped integer literal arguments become `c_int`, or `u32` if they don't fit, else a compile error asks for an explicit type; float literals become `f32`.

</p>
</details>

<details><summary>Joaat</summary>
<p>

```zig
_ = comptime ScriptHookZig.Joaat.atFinalizeHash;
_ = comptime ScriptHookZig.Joaat.atLiteralStringHashWithSalt;
_ = comptime ScriptHookZig.Joaat.atStringHashWithSalt;
_ = comptime ScriptHookZig.Joaat.atLiteralStringHash;
_ = comptime ScriptHookZig.Joaat.atStringHash;
```

The functions work at runtime; inside a function, write `comptime Joaat.atStringHash(u32, "...")` to hash at compile time (container-level declarations are already comptime).

</p>
</details>

<details><summary>Functions</summary>
<p>

```zig
_ = Hook.load;
_ = Hook.createTexture;                    // GTA V only
_ = Hook.drawTexture;                      // GTA V only
_ = Hook.PresentCallback;                  // GTA V only
_ = Hook.presentCallbackRegister;          // GTA V only
_ = Hook.presentCallbackUnregister;        // GTA V only
_ = Hook.KeyboardHandler;
_ = Hook.keyboardHandlerRegister;
_ = Hook.keyboardHandlerUnregister;
_ = Hook.scriptWait;
_ = Hook.scriptWait.terminate;
_ = Hook.ScriptMainCallback;
_ = Hook.scriptRegister;
_ = Hook.scriptRegisterAdditionalThread;
_ = Hook.scriptUnregister;
_ = Hook.nativeInit;
_ = Hook.nativePush64;
_ = Hook.nativeCall;
_ = Hook.getGlobalPtr;
_ = Hook.worldGetAllVehicles;
_ = Hook.worldGetAllPeds;
_ = Hook.worldGetAllObjects;
_ = Hook.worldGetAllPickups;
_ = Hook.getScriptHandleBaseAddress;
_ = Hook.getGameVersion;
_ = Hook.getGameVersion.gtav;
_ = Hook.getGameVersion.rdr2;
_ = Hook.GameVersionGTAV;
_ = Hook.GameVersionRDR2;
_ = Hook.GameVersionInfo;
_ = Hook.getGameVersionInfo;               // GTA V only
_ = Hook.getGameVersionInfo.orResource;
_ = Hook.nativeCanExecuteInThisContext;    // GTA V only
_ = Hook.scriptsAreLaunchedUsingReloading; // GTA V only
```

Every export is one declaration named like the ScriptHook export. `Hook.<name>.get()` resolves it and returns the function pointer, of type `Hook.<name>.Fn`, or null if it cannot be resolved (e.g. game not recognised, ScriptHook DLL could not be loaded, or this ScriptHook build lacks the export). `Hook.<name>.resolve()` returns the same pointer, or the precise `Hook.Error` instead of null: `error.FunctionResolutionFailed` if this ScriptHook build lacks the export, else `UnsupportedGame`, `DllLoadFailed` and so on. The helpers and `Invoker` are built on it. Once a lookup succeeds, later calls are one atomic load. A missing export, an unrecognised game and a ScriptHook DLL that cannot be loaded are remembered too, so later calls fail at once without repeating `GetProcAddress` or game detection; only out-of-memory and module path errors are retried. `Hook.<name>.symbol` is the mangled export name.

One export, with `if` or `orelse`:

```zig
var logo: c_int = -1;

fn loadLogo() void {
    const createTexture = Hook.createTexture.get() orelse return;
    logo = createTexture("C:\\textures\\logo.png");
}

fn drawLogo() void {
    if (Hook.drawTexture.get()) |drawTexture| {
        drawTexture(logo, 0, 0, 100, 0.1, 0.1, 0.5, 0.5, 0.9, 0.1, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0);
    }
}
```

Several exports at once: `Hook.load` returns a struct of plain function pointers named like the exports, or null if any of them cannot be resolved. A misspelled name is a compile error.

```zig
fn scriptMain() callconv(.c) void {
    const sh = Hook.load(.{ .scriptWait, .drawTexture }) orelse return;
    while (true) {
        sh.drawTexture(logo, 0, 0, 100, 0.1, 0.1, 0.5, 0.5, 0.9, 0.1, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0);
        sh.scriptWait(0);
    }
}
```

Helpers live on the export they build on and return errors instead of null: `error.FunctionResolutionFailed` if the export is missing, except `orResource()`, which falls back to the executable's version resource and fails with `error.GameVersionInfoUnavailable` only if that also gives no version. Other `Hook.Error` members (`UnsupportedGame`, `DllLoadFailed`, ...) pass through unchanged.

```zig
try Hook.scriptWait.terminate(); // scriptWait(0xFFFFFFFF), waits indefinitely

// on GTA V (error.NotGTAV on RDR2):
const gtav: Hook.GameVersionGTAV = try Hook.getGameVersion.gtav();
// on RDR2 (error.NotRDR2 on GTA V):
const rdr2: Hook.GameVersionRDR2 = try Hook.getGameVersion.rdr2();

const info: Hook.GameVersionInfo = try Hook.getGameVersionInfo.orResource(); // the export, else the executable's version resource
std.log.info("game version {f}", .{info});
```

</p>
</details>

## Acknowledgements

- Alexander Blade's [ScriptHookV](http://www.dev-c.com/gtav/scripthookv/)
- Alexander Blade's [ScriptHookRDR2](http://www.dev-c.com/gtav/scripthookrdr2/)

## Contributing

If you want to contribute to this project, feel free to open an issue or a pull request. Contributions are welcome!
