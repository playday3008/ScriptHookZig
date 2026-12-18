const std = @import("std");

pub fn build(b: *std.Build) void {
    // Default to Windows x86_64, the platform this library targets; any target is still allowed.
    const target = b.standardTargetOptions(.{
        .default_target = .{
            .cpu_arch = .x86_64,
            .os_tag = .windows,
        },
    });
    const optimize = b.standardOptimizeOption(.{});

    const mod = b.addModule("ScriptHookZig", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const lib = b.addLibrary(.{
        .name = "ScriptHookZig",
        .root_module = mod,
    });

    const docs = b.addInstallDirectory(.{
        .source_dir = lib.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    const mod_tests = b.addTest(.{
        .root_module = mod,
    });

    const run_lib_tests = b.addRunArtifact(mod_tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_lib_tests.step);

    const docs_step = b.step("docs", "Generate documentation");
    docs_step.dependOn(&docs.step);

    // The self-check example: a ScriptHook script that tests the bindings in the running game.
    // ScriptHook loads `.asi` files, which are plain DLLs with another extension, so the library is installed under that name.
    // Only `zig build self-check` builds it.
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
    // These names mirror the executables `loader.currentGame()` recognises and must be kept in sync with it.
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
}
