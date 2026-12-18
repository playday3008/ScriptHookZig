# ScriptHookZig

Zig wrapper for ScriptHookV/ScriptHookRDR2.

## Examples

- [GTAV Beast Hunt Helper](https://github.com/playday3008/GTAV-Beast-Hunt-Helper)

### Self-check ASI

[`examples/self_check.zig`](examples/self_check.zig) is a small ScriptHook script that tests the bindings in the running game: script registration, game version detection, the newer ScriptHookV exports, and a few natives called through `Invoker.invoke`. It is also a minimal starting point for a script of your own.

```sh
zig build self-check
```

This builds `zig-out/bin/ShzSelfCheck.asi` (the default `zig build` does not). Copy it into the game directory next to ScriptHookV.dll or ScriptHookRDR2.dll and load into a session. The script appends to `ShzCheck.log`, next to the ASI. An excerpt:

```text
info: === ShzSelfCheck loaded ===
info: DllMain: process attach, registering scriptMain
info(check): scriptMain: reached after attach and scriptRegister
info: getGameVersion: GTA V VER_1_0_3889_0 (102)
...
info: getGameVersionInfo.orResource: 1.0.3889.0
info(check): nativeCanExecuteInThisContext: true
...
info: drawTexture: present
...
info(check): GET_GAME_TIMER around scriptWait(100): 51234 -> 51340
info: scriptMain: checks done, idling
...
```

Each load starts with a `===` header, so a dev-mode reload (Ctrl+R) adds a new run below the previous one. If the script cannot be registered, no checks run: the header is followed by one `error` line naming the export and the error, e.g. `error: scriptRegister: DllLoadFailed` when ScriptHookV.dll is missing. The script logs through `std.log`, so every line reads like the output of `std.log.defaultLog`, `level(scope): message`, and each message starts with what it is about: `error` is a failure, `info(check)` is a check that passed, `info` reports a value to compare yourself (e.g. the version against the game executable's "File version"), and `warning` means the ScriptHook build lacks an optional export. Both games run the same checks; the detected game only selects which native hashes the script calls.

`DllMain` runs on the game's loader thread with little stack left (GTA5.exe and RDR2.exe both reserve 1 MB in total), so large stack buffers there, such as the path handling of `std.Io` in a Debug build, make the ASI fail to load. The example writes its log with plain kernel32 calls for that reason, and `zig build self-check-load-test` (with `-fwine` off Windows) checks that it loads on a 256 KB stack in an executable named like each supported game's.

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

This adds the module to your `build.zig.zon`:

```sh
zig fetch --save git+https://github.com/playday3008/ScriptHookZig#v0.2.0
```

### Setup in your Zig project

By editing your `build.zig` file, you can include the `ScriptHookZig` module as a dependency. Here is an example of how to do this:

```zig
/// build.zig
// ...
// Add the ScriptHookZig dependency
const script_hook_zig = b.dependency(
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
                .module = script_hook_zig.module("ScriptHookZig"),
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

## API documentation

The [API documentation](https://playday3008.github.io/ScriptHookZig/) is generated from the doc comments; `zig build docs` builds it locally into `zig-out/docs`.

- [`Hook`](https://playday3008.github.io/ScriptHookZig/#ScriptHookZig.Hook): the ScriptHookV / ScriptHookRDR2 exports, each resolved with `get()` or `resolve()`, and the helpers built on them.
- [`Invoker`](https://playday3008.github.io/ScriptHookZig/#ScriptHookZig.Invoker): calls game natives by hash.
- [`Joaat`](https://playday3008.github.io/ScriptHookZig/#ScriptHookZig.Joaat): the Jenkins one-at-a-time hashes the games use for names, at runtime or at compile time.
- [`Types`](https://playday3008.github.io/ScriptHookZig/#ScriptHookZig.Types): the handle and vector types natives take and return.

To resolve several exports at once, see [`Hook.load`](https://playday3008.github.io/ScriptHookZig/#ScriptHookZig.Hook.load). For the game executable's version, use `Hook.getGameVersionInfo.orResource()`, documented with [`Hook.getGameVersionInfo`](https://playday3008.github.io/ScriptHookZig/#ScriptHookZig.Hook.getGameVersionInfo).

## Acknowledgements

- Alexander Blade's [ScriptHookV](http://www.dev-c.com/gtav/scripthookv/)
- Alexander Blade's [ScriptHookRDR2](http://www.dev-c.com/gtav/scripthookrdr2/)

## Contributing

If you want to contribute to this project, feel free to open an issue or a pull request. Contributions are welcome!
