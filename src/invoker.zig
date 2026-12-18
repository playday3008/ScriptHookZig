//! ScriptHook Invoker
//!
//! High-level wrapper for invoking native game functions.

const std = @import("std");

const ScriptHook = @import("ScriptHook.zig");
const Types = @import("types.zig");

/// Errors that can occur during native function invocation.
pub const Error = ScriptHook.Error;

/// Invokes a native function with the given hash and arguments.
///
/// Returns the result of the native function, or an error if the
/// ScriptHook DLL could not be loaded or a function could not be resolved.
///
/// Arguments are pushed with `push`, so untyped integer literals become `c_int` (or `u32` if they do not fit) and untyped float literals become `f32`.
pub inline fn invoke(
    /// Return type
    comptime R: type,
    /// Native function hash
    hash: u64,
    /// Arguments to pass to the native function
    args: anytype,
) Error!R {
    const nativeInit = try ScriptHook.nativeInit.resolve();
    nativeInit(hash);

    const ArgsType = @TypeOf(args);
    const args_type_info = @typeInfo(ArgsType);
    if (args_type_info != .@"struct") {
        @compileError("expected tuple or struct argument, found " ++ @typeName(ArgsType));
    }

    const fields_info = args_type_info.@"struct".fields;
    inline for (fields_info) |field_info| {
        const field_name = field_info.name;
        const field = @field(args, field_name);
        try push(@TypeOf(field), field);
    }

    const nativeCall = try ScriptHook.nativeCall.resolve();
    return decodeReturn(R, nativeCall());
}

test invoke {
    // Natives can be called only on a script thread, e.g. in the function passed to `scriptRegister`.
    const ped = invoke(Types.Ped, 0xD80958FC74E988A6, .{}) catch return; // PLAYER_PED_ID on GTA V
    const exists = invoke(bool, 0x7239B21A38F536BA, .{ped}) catch return; // DOES_ENTITY_EXIST on GTA V
    std.log.info("player ped {d} exists: {}", .{ ped, exists });
}

test "invoke accepts untyped literals" {
    // Analysis only: @TypeOf instantiates the call without running it.
    _ = @TypeOf(invoke(void, 0, .{ 1, 2.5, 0xDEADBEEF, true }));
}

/// Pushes a value of type `T` onto the native argument stack.
///
/// An untyped integer literal is pushed as `c_int`, or `u32` if it does not fit, else it is a compile error; an untyped float literal is pushed as `f32`.
pub inline fn push(
    /// Type of the argument to push
    comptime T: type,
    /// Value to push
    val: T,
) Error!void {
    const nativePush64 = try ScriptHook.nativePush64.resolve();
    nativePush64(encodeArg(T, val));
}

test push {
    // DOES_ENTITY_EXIST(ped) on GTA V by hand: init, push each argument, call, as `invoke` does.
    // On a script thread, e.g. in the function passed to `scriptRegister`.
    const sh = ScriptHook.load(.{ .nativeInit, .nativeCall }) orelse return;
    const ped = invoke(Types.Ped, 0xD80958FC74E988A6, .{}) catch return; // PLAYER_PED_ID
    sh.nativeInit(0x7239B21A38F536BA);
    push(Types.Ped, ped) catch return;
    const exists = @as(u32, @truncate(sh.nativeCall().*)) != 0;
    std.log.info("player ped exists: {}", .{exists});
}

test "invoke and push propagate the game detection error" {
    try std.testing.expectError(Error.UnsupportedGame, invoke(void, 0, .{1}));
    try std.testing.expectError(Error.UnsupportedGame, push(c_int, 1));
}

/// Encodes a native argument into a 64-bit slot.
///
/// Untyped literals have no runtime size, so they are given a concrete type
/// first: `comptime_int` becomes `c_int` (script INT) if it fits, else `u32`
/// (hashes such as 0xDEADBEEF), and `comptime_float` becomes `f32` (script FLOAT).
/// Any other value is written into the low bytes of a zeroed slot.
fn encodeArg(
    comptime T: type,
    /// Argument to encode, at most 8 bytes.
    val: T,
) u64 {
    switch (T) {
        comptime_int => {
            if (val >= std.math.minInt(c_int) and val <= std.math.maxInt(c_int)) {
                return encodeArg(c_int, val);
            }
            if (val >= 0 and val <= std.math.maxInt(u32)) {
                return encodeArg(u32, val);
            }
            @compileError(std.fmt.comptimePrint(
                "integer literal {d} fits neither c_int nor u32; give it an explicit type",
                .{val},
            ));
        },
        comptime_float => return encodeArg(f32, val),
        else => {
            if (@sizeOf(T) > @sizeOf(u64)) {
                @compileError("type " ++ @typeName(T) ++ " is too large to be passed as a native argument");
            }
            var val64: u64 = 0;
            @as(*T, @ptrCast(@alignCast(&val64))).* = val;
            return val64;
        },
    }
}

test "encodeArg literals" {
    try std.testing.expectEqual(@as(u64, 1), encodeArg(comptime_int, 1));
    try std.testing.expectEqual(@as(u64, 0x00000000FFFFFFFF), encodeArg(comptime_int, -1));
    try std.testing.expectEqual(encodeArg(c_int, -1), encodeArg(comptime_int, -1));
    try std.testing.expectEqual(@as(u64, 0xDEADBEEF), encodeArg(comptime_int, 0xDEADBEEF));
    try std.testing.expectEqual(@as(u64, @as(u32, @bitCast(@as(f32, 2.5)))), encodeArg(comptime_float, 2.5));
    try std.testing.expectEqual(@as(u64, 1), encodeArg(bool, true));
    try std.testing.expectEqual(@as(u64, 0), encodeArg(bool, false));
}

/// Reads a native return value from the return buffer.
///
/// A script BOOL is a 32-bit int in a 64-bit slot, and the upper half is not
/// guaranteed to be zero, so `bool` is decoded from the low 32 bits as `c_int`.
/// Other types are read in place, which lets multi-slot results such as
/// `Vector3` span consecutive slots.
fn decodeReturn(
    /// Return type of the native.
    comptime R: type,
    /// First slot of the return buffer, as returned by `nativeCall`.
    slot: *const u64,
) R {
    if (R == bool) {
        const int: c_int = @bitCast(@as(u32, @truncate(slot.*)));
        return int != 0;
    }
    return @as(*const R, @ptrCast(@alignCast(slot))).*;
}

test "decodeReturn bool ignores bits above the int" {
    try std.testing.expect(!decodeReturn(bool, &@as(u64, 0xFFFFFFFF00000000)));
    try std.testing.expect(decodeReturn(bool, &@as(u64, 2)));
    try std.testing.expect(decodeReturn(bool, &@as(u64, 1)));
    try std.testing.expect(!decodeReturn(bool, &@as(u64, 0)));
    try std.testing.expectEqual(@as(c_int, -1), decodeReturn(c_int, &@as(u64, 0x00000000FFFFFFFF)));
}

test "invoker" {
    std.testing.refAllDecls(@This());
}
