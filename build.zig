const std = @import("std");

// Although this function looks imperative, it does not perform the build
// directly and instead it mutates the build graph (`b`) that will be then
// executed by an external runner. The functions in `std.Build` implement a DSL
// for defining build steps and express dependencies between them, allowing the
// build runner to parallelize the build automatically (and the cache system to
// know when a step doesn't need to be re-run).
pub fn build(b: *std.Build) void {
    // Standard target options allow the person running `zig build` to choose
    // what target to build for. Here we do override the defaults, as this library
    // targets Windows x86_64, but any target is still allowed. Other options for
    // restricting supported target set are available.
    const target = b.standardTargetOptions(.{
        .default_target = .{
            .cpu_arch = .x86_64,
            .os_tag = .windows,
        },
    });
    // Standard optimization options allow the person running `zig build` to select
    // between Debug, ReleaseSafe, ReleaseFast, and ReleaseSmall. Here we do not
    // set a preferred release mode, allowing the user to decide how to optimize.
    const optimize = b.standardOptimizeOption(.{});
    // It's also possible to define more custom flags to toggle optional features
    // of this build script using `b.option()`. All defined flags (including
    // target and optimize options) will be listed when running `zig build --help`
    // in this directory.

    // This creates a module, which represents a collection of source files alongside
    // some compilation options, such as optimization mode and linked system libraries.
    // Zig modules are the preferred way of making Zig code available to consumers.
    // addModule defines a module that we intend to make available for importing
    // to our consumers. We must give it a name because a Zig package can expose
    // multiple modules and consumers will need to be able to specify which
    // module they want to access.
    const mod = b.addModule("ScriptHookZig", .{
        // The root source file is the "entry point" of this module. Users of
        // this module will only be able to access public declarations contained
        // in this file, which means that if you have declarations that you
        // intend to expose to consumers that were defined in other files part
        // of this module, you will have to make sure to re-export them from
        // the root file.
        .root_source_file = b.path("src/root.zig"),
        // Later on we'll use this module as the root module of a test executable
        // which requires us to specify a target.
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    // Here we define a library. A library is a build artifact that can be
    // linked to by other build artifacts. A library is always associated with
    // a module, whose source files will be compiled and included in the library.
    //
    // Libraries can be either static or dynamic, and can be linked to by
    // executables or other libraries.
    const lib = b.addLibrary(.{
        .name = "ScriptHookZig",
        .root_module = mod,
    });

    // Create a step for building the documentation. This will generate
    // documentation from the source files in the module.
    const docs = b.addInstallDirectory(.{
        .source_dir = lib.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    // Creates an executable that will run `test` blocks from the provided module.
    // Here `mod` needs to define a target, which is why earlier we made sure to
    // set the releative field.
    const mod_tests = b.addTest(.{
        .root_module = mod,
    });

    // A run step that will run the test executable.
    const run_lib_tests = b.addRunArtifact(mod_tests);

    // A top level step for running all tests. dependOn can be called multiple
    // times and since the two run steps do not depend on one another, this will
    // make the two of them run in parallel.
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_lib_tests.step);

    // A top level step for generating documentation. This is not enabled by
    // default when running `zig build`, but can be invoked explicitly with
    // `zig build docs`.
    const docs_step = b.step("docs", "Generate documentation");
    docs_step.dependOn(&docs.step);

    // The self-check example: a ScriptHook script that tests the bindings in the running game.
    // ScriptHook loads `.asi` files, which are plain DLLs with another extension, so the
    // library is installed under that name. Only `zig build self-check` builds it.
    const self_check = b.addLibrary(.{
        .name = "ShzSelfCheck",
        .linkage = .dynamic,
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/self_check.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "ScriptHookZig", .module = mod },
            },
        }),
    });
    const install_self_check = b.addInstallArtifact(self_check, .{
        .dest_sub_path = "ShzSelfCheck.asi",
        .implib_dir = .disabled,
    });
    const self_check_step = b.step("self-check", "Build the self-check example as zig-out/bin/ShzSelfCheck.asi");
    self_check_step.dependOn(&install_self_check.step);

    // Loads the self-check ASI on a thread with a small stack, as a game's ASI loader would, and checks its log.
    // The load test is built once under each executable name the library recognises, so the ASI takes the in-game path of each game.
    // The ASI is passed by its path in the build cache, so the log lands there, not in zig-out.
    // All runs share that log, so each run waits for the previous one.
    // The load test imports the ASI's module only for the log's name and first line.
    // Its own root file supplies `std_options` and the entry point, and only the declarations it uses are compiled, so none of the ASI's code ends up in it.
    const load_test_step = b.step("self-check-load-test", "Load the self-check ASI on a small stack and check its log (needs -fwine off Windows)");
    const load_test_mod = b.createModule(.{
        .root_source_file = b.path("examples/load_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "self_check", .module = self_check.root_module },
        },
    });
    var previous_load_test: ?*std.Build.Step = null;
    for ([_][]const u8{ "GTA5", "GTA5_Enhanced", "RDR2" }) |exe_name| {
        const load_test = b.addExecutable(.{
            .name = exe_name,
            .root_module = load_test_mod,
        });
        const run_load_test = b.addRunArtifact(load_test);
        run_load_test.addArtifactArg(self_check);
        if (previous_load_test) |previous| run_load_test.step.dependOn(previous);
        previous_load_test = &run_load_test.step;
        load_test_step.dependOn(&run_load_test.step);
    }

    // Just like flags, top level steps are also listed in the `--help` menu.
    //
    // The Zig build system is entirely implemented in userland, which means
    // that it cannot hook into private compiler APIs. All compilation work
    // orchestrated by the build system will result in other Zig compiler
    // subcommands being invoked with the right flags defined. You can observe
    // these invocations when one fails (or you pass a flag to increase
    // verbosity) to validate assumptions and diagnose problems.
    //
    // Lastly, the Zig build system is relatively simple and self-contained,
    // and reading its source code will allow you to master it.
}
