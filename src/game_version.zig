//! Choosing the game executable version and reading it from the version resource.

const std = @import("std");

const ScriptHook = @import("ScriptHook.zig");
const win32 = @import("win32.zig");

const GameVersionInfo = ScriptHook.GameVersionInfo;

/// Returns the first of the two versions that is present and not all zeros, or null if neither is.
pub fn chooseVersion(
    /// Version from the `getGameVersionInfo` export. ScriptHookV returns zeros when its FileVersion parse failed.
    from_export: ?GameVersionInfo,
    /// Version from the executable's version resource, used if `from_export` is missing or all zeros.
    from_resource: ?GameVersionInfo,
) ?GameVersionInfo {
    if (from_export) |v| if (!isZeroVersion(v)) return v;
    if (from_resource) |v| if (!isZeroVersion(v)) return v;
    return null;
}

test "chooseVersion prefers a non-zero export, then the resource" {
    const a: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 3889, .revision = 0 };
    const b: GameVersionInfo = .{ .major = 1, .minor = 0, .build = 1158, .revision = 13 };
    const zero: GameVersionInfo = .{ .major = 0, .minor = 0, .build = 0, .revision = 0 };
    try std.testing.expectEqual(@as(?GameVersionInfo, a), chooseVersion(a, b));
    try std.testing.expectEqual(@as(?GameVersionInfo, b), chooseVersion(null, b));
    try std.testing.expectEqual(@as(?GameVersionInfo, b), chooseVersion(zero, b));
    try std.testing.expectEqual(@as(?GameVersionInfo, null), chooseVersion(zero, null));
    try std.testing.expectEqual(@as(?GameVersionInfo, null), chooseVersion(null, zero));
}

/// Reads the file version from a module's `VS_VERSION_INFO` resource (ID 1).
pub fn readModuleVersion(
    /// Module to read; `null` is the process executable.
    module: ?win32.HMODULE,
) ?GameVersionInfo {
    const info = win32.FindResourceW(module, win32.makeIntResourceW(win32.VS_VERSION_INFO), win32.RT_VERSION) orelse return null;
    const size = win32.SizeofResource(module, info);
    const data = win32.LockResource(win32.LoadResource(module, info) orelse return null) orelse return null;
    const bytes: [*]const u8 = @ptrCast(data);
    return parseVersionResource(bytes[0..size]);
}

test "readModuleVersion on a module without a version resource" {
    // Zig test executables carry no VERSIONINFO resource. If this assumption is wrong,
    // assert a non-null result instead and note it in the commit body.
    try std.testing.expectEqual(@as(?GameVersionInfo, null), readModuleVersion(null));
}

fn isZeroVersion(v: GameVersionInfo) bool {
    return v.major == 0 and v.minor == 0 and v.build == 0 and v.revision == 0;
}

/// Extracts the FileVersion from a raw `VS_VERSION_INFO` resource.
fn parseVersionResource(
    /// Raw `VS_VERSION_INFO` resource data.
    bytes: []const u8,
) ?GameVersionInfo {
    // 6-byte header plus "VS_VERSION_INFO\0" as UTF-16 is 38 bytes,
    // and VS_FIXEDFILEINFO follows aligned to 4.
    const fixed_offset = 40;
    const fixed_size = 52; // sizeof(VS_FIXEDFILEINFO)
    if (bytes.len < fixed_offset + fixed_size) return null;
    const fixed = bytes[fixed_offset..][0..fixed_size];

    if (std.mem.readInt(u32, fixed[0..4], .little) != 0xFEEF04BD) return null;
    const ms = std.mem.readInt(u32, fixed[8..12], .little);
    const ls = std.mem.readInt(u32, fixed[12..16], .little);

    return .{
        .major = @truncate(ms >> 16),
        .minor = @truncate(ms),
        .build = @truncate(ls >> 16),
        .revision = @truncate(ls),
    };
}

test "parseVersionResource reads VS_FIXEDFILEINFO" {
    var bytes = [_]u8{0} ** 92;
    std.mem.writeInt(u32, bytes[40..44], 0xFEEF04BD, .little);
    std.mem.writeInt(u32, bytes[48..52], 0x00010000, .little); // 1.0
    std.mem.writeInt(u32, bytes[52..56], 0x0F310000, .little); // 3889.0
    try std.testing.expectEqual(@as(?GameVersionInfo, .{
        .major = 1,
        .minor = 0,
        .build = 3889,
        .revision = 0,
    }), parseVersionResource(&bytes));
    bytes[40] = 0;
    try std.testing.expectEqual(@as(?GameVersionInfo, null), parseVersionResource(&bytes));
    try std.testing.expectEqual(@as(?GameVersionInfo, null), parseVersionResource(bytes[0..50]));
}

test "game_version" {
    std.testing.refAllDecls(@This());
    _ = win32;
}
