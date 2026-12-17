//! Declaring ScriptHook exports once and resolving them with `resolve()`, `get()` or `load()`.

const std = @import("std");

const loader = @import("loader.zig");

/// Declares one ScriptHook export.
///
/// The result has `Fn` (`*const F`), `resolve()` (resolves the export or returns the precise error), `get()` (the same, but null if it cannot be resolved, e.g. game not recognised, ScriptHook DLL could not be loaded, or this ScriptHook build lacks the export), `symbol` (`mangled`) and every pub declaration of `Ext`.
pub fn Export(
    /// Mangled name of the export.
    comptime mangled: [:0]const u8,
    /// C signature of the export.
    comptime F: type,
    /// Optional helpers; plain exports pass `null`. Its pub declarations must be comptime-known (functions, consts; no `pub var`), since they become comptime fields of the result.
    comptime Ext: ?type,
) Merged(Base(loader.resolve, mangled, F), Ext) {
    return .{};
}

test "Export.resolve fails with the game detection error without ScriptHook" {
    const scriptWait = Export("?scriptWait@@YAXK@Z", fn (ms: u32) callconv(.c) void, null);
    try std.testing.expectError(error.UnsupportedGame, scriptWait.resolve());
}

test "Export.get is null without ScriptHook" {
    const scriptWait = Export("?scriptWait@@YAXK@Z", fn (ms: u32) callconv(.c) void, null);
    try std.testing.expectEqual(@as(?scriptWait.Fn, null), scriptWait.get());
}

/// Struct of the function pointers named by `names`.
pub fn Loaded(
    /// Struct declaring the exports.
    comptime Container: type,
    /// Tuple of enum literals naming `Export` declarations of `Container`.
    comptime names: anytype,
) type {
    var field_names: [names.len][]const u8 = undefined;
    var field_types: [names.len]type = undefined;
    var attrs: [names.len]std.builtin.Type.StructField.Attributes = undefined;
    for (names, 0..) |name, i| {
        field_names[i] = @tagName(name);
        field_types[i] = @field(Container, @tagName(name)).Fn;
        attrs[i] = .{};
    }
    return @Struct(.auto, null, &field_names, &field_types, &attrs);
}

/// Resolves every export named by `names`; null if any of them cannot be resolved.
pub fn load(
    /// Struct declaring the exports.
    comptime Container: type,
    /// Tuple of enum literals naming `Export` declarations of `Container`.
    comptime names: anytype,
) ?Loaded(Container, names) {
    var out: Loaded(Container, names) = undefined;
    inline for (names) |name| {
        @field(out, @tagName(name)) = @field(Container, @tagName(name)).get() orelse return null;
    }
    return out;
}

/// Stand-ins for ScriptHook exports: `add` and `scale` resolve, `missing` does not.
const Fake = struct {
    pub const add = declare("?add@@YAHHH@Z", fn (a: c_int, b: c_int) callconv(.c) c_int, null);
    pub const missing = declare("?missing@@YAXXZ", fn () callconv(.c) void, null);
    pub const scale = declare("?scale@@YAHH@Z", fn (x: c_int) callconv(.c) c_int, struct {
        pub fn twice(x: c_int) ?c_int {
            const f = Fake.scale.get() orelse return null;
            return f(f(x));
        }
    });

    fn declare(comptime mangled: [:0]const u8, comptime F: type, comptime Ext: ?type) Merged(Base(resolve, mangled, F), Ext) {
        return .{};
    }

    /// Stand-in for `loader.resolve`: only `add` and `scale` exist.
    fn resolve(comptime T: type, comptime name: [:0]const u8) error{FunctionResolutionFailed}!T {
        if (comptime std.mem.eql(u8, name, "?add@@YAHHH@Z")) return @ptrCast(&addImpl);
        if (comptime std.mem.eql(u8, name, "?scale@@YAHH@Z")) return @ptrCast(&scaleImpl);
        return error.FunctionResolutionFailed;
    }

    fn addImpl(a: c_int, b: c_int) callconv(.c) c_int {
        return a + b;
    }

    fn scaleImpl(x: c_int) callconv(.c) c_int {
        return x * 10;
    }
};

test "load resolves every name or returns null" {
    const sh = load(Fake, .{ .add, .scale }) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(c_int, 9), sh.add(4, 5));
    try std.testing.expectEqual(@as(c_int, 20), sh.scale(2));
    try std.testing.expectEqual(@as(?Loaded(Fake, .{ .add, .missing }), null), load(Fake, .{ .add, .missing }));
}

test "load yields the plain pointer for a merged export" {
    const L = Loaded(Fake, .{.scale});
    try std.testing.expectEqual(Fake.scale.Fn, @FieldType(L, "scale"));
    try std.testing.expectEqual(1, @typeInfo(L).@"struct".fields.len);
}

/// The part every export shares.
fn Base(
    /// Has the shape of `loader.resolve`; tests pass a stand-in because ScriptHook cannot be loaded there.
    comptime resolveFn: anytype,
    comptime mangled: [:0]const u8,
    comptime F: type,
) type {
    return struct {
        /// Pointer to the export's C signature.
        pub const Fn = *const F;

        /// The mangled export name.
        pub const symbol = mangled;

        /// Error set of `resolveFn`: `Hook.Error` for real exports.
        const Error = @typeInfo(@TypeOf(resolveFn(Fn, mangled))).error_union.error_set;

        /// Resolves the export, or returns why it cannot be resolved: `error.FunctionResolutionFailed` if this ScriptHook build lacks it, else the error of game detection or of loading the ScriptHook DLL.
        /// The address, a missing export, an unrecognised game and an unloadable ScriptHook DLL are remembered, so later calls return at once; out of memory and module path errors are retried on the next call.
        pub fn resolve() Error!Fn {
            return resolveFn(Fn, mangled);
        }

        /// Resolves the export, or null if it cannot be resolved for any reason.
        /// Same as `resolve()` with the error dropped, and cached the same way.
        pub fn get() ?Fn {
            return resolve() catch null;
        }
    };
}

test "get returns the export when present and null when missing" {
    const add = Fake.add.get() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(c_int, 5), add(2, 3));
    try std.testing.expectEqual(@as(?Fake.missing.Fn, null), Fake.missing.get());
}

test "resolve returns the export when present and the precise error when missing" {
    const add = try Fake.add.resolve();
    try std.testing.expectEqual(@as(c_int, 5), add(2, 3));
    try std.testing.expectError(error.FunctionResolutionFailed, Fake.missing.resolve());
}

test "get agrees with resolve" {
    try std.testing.expectEqual(try Fake.add.resolve(), Fake.add.get().?);
    try std.testing.expectEqual(@as(?Fake.missing.Fn, null), Fake.missing.get());
    try std.testing.expectError(error.FunctionResolutionFailed, Fake.missing.resolve());
}

test "Fn is the pointer to the C signature" {
    try std.testing.expectEqual(*const fn (a: c_int, b: c_int) callconv(.c) c_int, Fake.add.Fn);
    try std.testing.expectEqual(?Fake.add.Fn, @typeInfo(@TypeOf(Fake.add.get)).@"fn".return_type.?);
}

/// Zig has no declaration merge, so the pub declarations of `B` and `Ext` become
/// comptime fields of one struct, read like declarations: `x.Fn`, `x.get()`.
fn Merged(
    /// The part every export shares, from `Base`.
    comptime B: type,
    /// Helpers of the export as passed to `Export`; `null` adds none.
    comptime Ext: ?type,
) type {
    const E = Ext orelse struct {};
    const b = @typeInfo(B).@"struct".decls;
    const e = @typeInfo(E).@"struct".decls;
    var names: [b.len + e.len][]const u8 = undefined;
    var types: [b.len + e.len]type = undefined;
    var attrs: [b.len + e.len]std.builtin.Type.StructField.Attributes = undefined;
    for (b ++ e, 0..) |decl, i| {
        const value = @field(if (i < b.len) B else E, decl.name);
        names[i] = decl.name;
        types[i] = @TypeOf(value);
        // `@ptrCast` because a pointer to a slice or pointer (e.g. `symbol`) does not coerce to `*const anyopaque`.
        attrs[i] = .{ .@"comptime" = true, .default_value_ptr = @ptrCast(&value) };
    }
    return @Struct(.auto, null, &names, &types, &attrs);
}

test "Ext helper is callable on the export and reaches get" {
    try std.testing.expectEqual(@as(?c_int, 300), Fake.scale.twice(3));
    const scale = Fake.scale.get() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(c_int, 70), scale(7));
}

test "export" {
    std.testing.refAllDecls(@This());
    _ = loader;
}
