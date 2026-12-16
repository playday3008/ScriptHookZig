//! Joaat (Jenkins' one-at-a-time) hash functions.
//! They run at runtime and fold at compile time when called with `comptime`.
//!
//! Reference: http://burtleburtle.net/bob/hash/doobs.html

const std = @import("std");

fn validate(comptime T: type) void {
    if (@bitSizeOf(T) != 32 and @bitSizeOf(T) != 64) {
        @compileError("Unsupported hash size, must be 32 or 64 bits");
    }
}

/// Returns finalized hash value.
pub fn atFinalizeHash(
    /// Type of the hash.
    comptime T: type,
    /// Partial hash to finalize.
    hash: T,
) T {
    comptime validate(T);

    var result: T = hash;
    result +%= (result << 3);
    result ^= (result >> 11);
    result +%= (result << 15);

    return result;
}

test atFinalizeHash {
    try std.testing.expectEqual(@as(u32, 0x00048009), comptime atFinalizeHash(u32, 1));
    try std.testing.expectEqual(@as(u32, 0x00048009), atFinalizeHash(u32, 1));
}

/// Returns a hash of a literal string.
pub fn atLiteralStringHashWithSalt(
    /// Type of the hash.
    comptime T: type,
    /// Salt to use in the hash.
    salt: T,
    /// String to hash.
    /// No preprocessing is done.
    str: []const u8,
) T {
    comptime validate(T);

    var hash: T = salt;

    // Only takes effect when evaluated at comptime; sized for long comptime-known strings.
    @setEvalBranchQuota(1_000_000);
    for (str) |c| {
        if (c == 0) break;
        hash +%= c;
        hash +%= (hash << 10);
        hash ^= (hash >> 6);
    }

    return atFinalizeHash(T, hash);
}

test atLiteralStringHashWithSalt {
    const salt: u32 = 0xDEADBEEF;
    const input = "\"abc\"def\"";
    const expected: u32 = 0xB4A1EFAC;
    try std.testing.expectEqual(expected, comptime atLiteralStringHashWithSalt(u32, salt, input));
    try std.testing.expectEqual(expected, atLiteralStringHashWithSalt(u32, salt, input));
}

/// Returns a hash of a string.
pub fn atStringHashWithSalt(
    /// Type of the hash.
    comptime T: type,
    /// Salt to use in the hash.
    salt: T,
    /// String to hash.
    /// Preprocessing is done:
    /// - All characters are converted to lowercase.
    /// - Backslashes are replaced with forward slashes.
    /// - If the string starts with a double quote:
    ///   - The first double quote is skipped.
    ///   - Hashing is done until the next double quote or end of the string.
    str: []const u8,
) T {
    comptime validate(T);

    var hash: T = salt;

    const quoted: bool = (str.len > 0 and str[0] == '"');

    // Only takes effect when evaluated at comptime; sized for long comptime-known strings.
    @setEvalBranchQuota(1_000_000);
    for (str[(if (quoted) 1 else 0)..]) |c| {
        if (c == 0 or (quoted and c == '"')) break;

        const lower = std.ascii.toLower(c);
        const cc: u8 = if (lower == '\\') '/' else lower;

        hash +%= cc;
        hash +%= (hash << 10);
        hash ^= (hash >> 6);
    }

    return atFinalizeHash(T, hash);
}

test atStringHashWithSalt {
    const salt: u32 = 0xDEADBEEF;
    const quoted = atStringHashWithSalt(u32, salt, "\"abc\"def\"");
    try std.testing.expectEqual(comptime atStringHashWithSalt(u32, salt, "abc"), quoted);
    try std.testing.expectEqual(@as(u32, 0x6BC9DC0C), quoted);
}

/// Returns a hash of a literal string.
pub fn atLiteralStringHash(
    /// Type of the hash.
    comptime T: type,
    /// String to hash.
    /// No preprocessing is done.
    str: []const u8,
) T {
    comptime validate(T);

    return atLiteralStringHashWithSalt(T, 0, str);
}

test atLiteralStringHash {
    try std.testing.expectEqual(@as(u32, 0x4A93AFF3), comptime atLiteralStringHash(u32, "DAWG"));
    try std.testing.expectEqual(@as(u32, 0x4A93AFF3), atLiteralStringHash(u32, "DAWG"));
}

/// Returns a hash of a string.
pub fn atStringHash(
    /// Type of the hash.
    comptime T: type,
    /// String to hash.
    /// Preprocessing is done:
    /// - All characters are converted to lowercase.
    /// - Backslashes are replaced with forward slashes.
    /// - If the string starts with a double quote:
    ///   - The first double quote is skipped.
    ///   - Hashing is done until the next double quote or end of the string.
    str: []const u8,
) T {
    comptime validate(T);

    return atStringHashWithSalt(T, 0, str);
}

test atStringHash {
    try std.testing.expectEqual(@as(u32, 0xDC085FA0), comptime atStringHash(u32, "DAWG"));
    try std.testing.expectEqual(@as(u32, 0xDC085FA0), atStringHash(u32, "dawg"));
}

const test_vectors = struct {
    const Row = struct { input: []const u8, h32: u32, h64: u64 };

    // Salted rows: h32 uses salt32, h64 uses salt64.
    const salt32: u32 = 0xDEADBEEF;
    const salt64: u64 = 0xDEADC0DEDEADBEEF;

    const literal_rows = [_]Row{
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "" },
        .{ .h32 = 0x4A93AFF3, .h64 = 0x34273915D091DDF3, .input = "DAWG" },
        .{ .h32 = 0xDC085FA0, .h64 = 0xC414713540F6DDA0, .input = "dawg" },
        .{ .h32 = 0xC90434DB, .h64 = 0x33EEAD2ABC11E2DB, .input = "DaWg" },
        .{ .h32 = 0x29B8DFB0, .h64 = 0x0038346DD7D2DFB0, .input = "123" },
        .{ .h32 = 0x50CF2F5D, .h64 = 0xDD6842E843E4E75D, .input = "1aW2" },
        .{ .h32 = 0x55D40D0D, .h64 = 0xC35D8A2FDC7E2B0D, .input = "d12G" },
        .{ .h32 = 0x048FEB7D, .h64 = 0xDD685E3B089A037D, .input = "1a2g" },
        .{ .h32 = 0xB2AC2748, .h64 = 0xC35D900D53568148, .input = "d1W2" },
        .{ .h32 = 0x6E4BD97E, .h64 = 0x77B5FE4327BC7959, .input = "D_A_W_G" },
        .{ .h32 = 0x0C3E6064, .h64 = 0x0872500FE8074179, .input = "_D_A_W_G_" },
        .{ .h32 = 0x6B2DB840, .h64 = 0x33A82986ECDF8593, .input = "d/a/w/g" },
        .{ .h32 = 0x2F112FBB, .h64 = 0xC7E8361C3A1E8BF0, .input = "/d/a/w/g/" },
        .{ .h32 = 0x0F90E1E0, .h64 = 0x07365FAC8C1000F3, .input = "D\\a\\W\\g" },
        .{ .h32 = 0xAB9EA6C0, .h64 = 0x1B9CCAA5A9364BE9, .input = "\\D\\a\\W\\g\\" },
        .{ .h32 = 0x6D495A89, .h64 = 0x000000026D495A89, .input = "\"" },
        .{ .h32 = 0xFDDAD55A, .h64 = 0x00000996FDDAD55A, .input = "\"\"" },
        .{ .h32 = 0xB91E4E22, .h64 = 0x00000906B91E4E22, .input = " \"" },
        .{ .h32 = 0x99588C57, .h64 = 0x0000099699588C57, .input = "\" " },
        .{ .h32 = 0x12EA62CC, .h64 = 0x0027047A39BE62CC, .input = "\" \"" },
        .{ .h32 = 0x1942C51A, .h64 = 0x00001B5B1942C51A, .input = "a\"" },
        .{ .h32 = 0x7EC8D71C, .h64 = 0x0000099D7EC8D71C, .input = "\"a" },
        .{ .h32 = 0xB7D775C8, .h64 = 0x006CE4C582BB75C8, .input = "a\"\"" },
        .{ .h32 = 0x361DDB67, .h64 = 0x002711254F61DB67, .input = "\"a\"" },
        .{ .h32 = 0x25B2819C, .h64 = 0x002706EA4E06819C, .input = "\"\"a" },
        .{ .h32 = 0xC29A9CB3, .h64 = 0x00001A20C29A9CB3, .input = "\\\"" },
        .{ .h32 = 0xE12D9BF0, .h64 = 0x0000099AE12D9BF0, .input = "\"\\" },
        .{ .h32 = 0x9850F8D1, .h64 = 0x006807C10A4A78D1, .input = "\\\"\"" },
        .{ .h32 = 0xA7F6C1F3, .h64 = 0x002717EAD032C1F3, .input = "\"\\\"" },
        .{ .h32 = 0x7D90B157, .h64 = 0x002706EAA5E4B157, .input = "\"\"\\" },
        .{ .h32 = 0x474D80BA, .h64 = 0x002717E86F9180BA, .input = "\"\\\\" },
        .{ .h32 = 0x2C67F8B4, .h64 = 0x006937F52A9F78B4, .input = "\\\\\"" },
        .{ .h32 = 0x34B52ADF, .h64 = 0x00E2112312E0FEE7, .input = "\\\\\"\\\\" },
        .{ .h32 = 0x4A8D0D02, .h64 = 0xE3B50EA40A5EC800, .input = "\"abc\"def\"" },
        .{ .h32 = 0x68D71EE7, .h64 = 0xDD9988FF5D883453, .input = "abc\"def\"" },
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "\x00\x01\x02\x03" },
        .{ .h32 = 0x4699DE71, .h64 = 0x00024BF54719DE71, .input = "\x02\x03\x01\x00" },
        .{ .h32 = 0x36E36DC6, .h64 = 0x0000000036E36DC6, .input = "\x03\x00\x02\x01" },
    };
    const string_rows = [_]Row{
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "" },
        .{ .h32 = 0xDC085FA0, .h64 = 0xC414713540F6DDA0, .input = "DAWG" },
        .{ .h32 = 0xDC085FA0, .h64 = 0xC414713540F6DDA0, .input = "dawg" },
        .{ .h32 = 0xDC085FA0, .h64 = 0xC414713540F6DDA0, .input = "DaWg" },
        .{ .h32 = 0x29B8DFB0, .h64 = 0x0038346DD7D2DFB0, .input = "123" },
        .{ .h32 = 0x0B0CFF96, .h64 = 0xDD685A339297A796, .input = "1aW2" },
        .{ .h32 = 0x877AF062, .h64 = 0xC35D8A2DF224D662, .input = "d12G" },
        .{ .h32 = 0x048FEB7D, .h64 = 0xDD685E3B089A037D, .input = "1a2g" },
        .{ .h32 = 0xA59277C0, .h64 = 0xC35E72ED854F59C0, .input = "d1W2" },
        .{ .h32 = 0x2B627739, .h64 = 0x820B49D5A9CE0091, .input = "D_A_W_G" },
        .{ .h32 = 0x81806B65, .h64 = 0x73562E373C88C805, .input = "_D_A_W_G_" },
        .{ .h32 = 0x6B2DB840, .h64 = 0x33A82986ECDF8593, .input = "d/a/w/g" },
        .{ .h32 = 0x2F112FBB, .h64 = 0xC7E8361C3A1E8BF0, .input = "/d/a/w/g/" },
        .{ .h32 = 0x6B2DB840, .h64 = 0x33A82986ECDF8593, .input = "D\\a\\W\\g" },
        .{ .h32 = 0x2F112FBB, .h64 = 0xC7E8361C3A1E8BF0, .input = "\\D\\a\\W\\g\\" },
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "\"" },
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "\"\"" },
        .{ .h32 = 0xB91E4E22, .h64 = 0x00000906B91E4E22, .input = " \"" },
        .{ .h32 = 0x49DD93B2, .h64 = 0x0000000249DD93B2, .input = "\" " },
        .{ .h32 = 0x49DD93B2, .h64 = 0x0000000249DD93B2, .input = "\" \"" },
        .{ .h32 = 0x1942C51A, .h64 = 0x00001B5B1942C51A, .input = "a\"" },
        .{ .h32 = 0xCA2E9442, .h64 = 0x00000006CA2E9442, .input = "\"a" },
        .{ .h32 = 0xB7D775C8, .h64 = 0x006CE4C582BB75C8, .input = "a\"\"" },
        .{ .h32 = 0xCA2E9442, .h64 = 0x00000006CA2E9442, .input = "\"a\"" },
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "\"\"a" },
        .{ .h32 = 0x0DE56663, .h64 = 0x00000D5A0DE56663, .input = "\\\"" },
        .{ .h32 = 0x5A873501, .h64 = 0x000000035A873501, .input = "\"\\" },
        .{ .h32 = 0x1C7132CD, .h64 = 0x0035BDA993E2B2CD, .input = "\\\"\"" },
        .{ .h32 = 0x5A873501, .h64 = 0x000000035A873501, .input = "\"\\\"" },
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "\"\"\\" },
        .{ .h32 = 0x59EFFE87, .h64 = 0x00000D5659EFFE87, .input = "\"\\\\" },
        .{ .h32 = 0x3CB6F900, .h64 = 0x0035BD0BB5C07900, .input = "\\\\\"" },
        .{ .h32 = 0xAA4E1859, .h64 = 0xD9C1E139D63B3FE1, .input = "\\\\\"\\\\" },
        .{ .h32 = 0xED131F5B, .h64 = 0x006CF406B6071F5B, .input = "\"abc\"def\"" },
        .{ .h32 = 0x68D71EE7, .h64 = 0xDD9988FF5D883453, .input = "abc\"def\"" },
        .{ .h32 = 0x00000000, .h64 = 0x0000000000000000, .input = "\x00\x01\x02\x03" },
        .{ .h32 = 0x4699DE71, .h64 = 0x00024BF54719DE71, .input = "\x02\x03\x01\x00" },
        .{ .h32 = 0x36E36DC6, .h64 = 0x0000000036E36DC6, .input = "\x03\x00\x02\x01" },
    };
    const literal_salted_rows = [_]Row{
        .{ .h32 = 0x144D9288, .h64 = 0x01EFCF7B8490297C, .input = "\\\\\"\\\\" },
        .{ .h32 = 0xB4A1EFAC, .h64 = 0xAB30F824C6DFBE00, .input = "\"abc\"def\"" },
        .{ .h32 = 0xC78D5D7E, .h64 = 0x471D0585074B120B, .input = "abc\"def\"" },
        .{ .h32 = 0x6E89B511, .h64 = 0x7657DBFDC929B511, .input = "\x00\x01\x02\x03" },
        .{ .h32 = 0xC38CD734, .h64 = 0x03B0EFFC59845734, .input = "\x03\x00\x02\x01" },
    };
    const string_salted_rows = [_]Row{
        .{ .h32 = 0xEE2162D1, .h64 = 0x3C630FCDBEE1141C, .input = "\\\\\"\\\\" },
        .{ .h32 = 0x6BC9DC0C, .h64 = 0x0FB1FE05C7ED9FF4, .input = "\"abc\"def\"" },
        .{ .h32 = 0xC78D5D7E, .h64 = 0x471D0585074B120B, .input = "abc\"def\"" },
        .{ .h32 = 0x6E89B511, .h64 = 0x7657DBFDC929B511, .input = "\x00\x01\x02\x03" },
        .{ .h32 = 0xC38CD734, .h64 = 0x03B0EFFC59845734, .input = "\x03\x00\x02\x01" },
    };

    // Copies `input` into `buf` so the hash functions see a runtime-known slice and cannot fold.
    fn runtimeCopy(buf: *[64]u8, input: []const u8) []const u8 {
        const s = buf[0..input.len];
        @memcpy(s, input);
        return s;
    }

    fn mismatch(comptime name: []const u8, comptime input: []const u8) []const u8 {
        return std.fmt.comptimePrint(name ++ " comptime mismatch for \"{f}\"", .{std.zig.fmtString(input)});
    }
};

test "atLiteralStringHash vectors" {
    comptime {
        @setEvalBranchQuota(1_000_000);
        for (test_vectors.literal_rows) |r| {
            if (atLiteralStringHash(u32, r.input) != r.h32 or atLiteralStringHash(u64, r.input) != r.h64)
                @compileError(test_vectors.mismatch("atLiteralStringHash", r.input));
        }
    }
    for (test_vectors.literal_rows) |r| {
        var buf: [64]u8 = undefined;
        const s = test_vectors.runtimeCopy(&buf, r.input);
        try std.testing.expectEqual(r.h32, atLiteralStringHash(u32, s));
        try std.testing.expectEqual(r.h64, atLiteralStringHash(u64, s));
    }
}

test "atStringHash vectors" {
    comptime {
        @setEvalBranchQuota(1_000_000);
        for (test_vectors.string_rows) |r| {
            if (atStringHash(u32, r.input) != r.h32 or atStringHash(u64, r.input) != r.h64)
                @compileError(test_vectors.mismatch("atStringHash", r.input));
        }
    }
    for (test_vectors.string_rows) |r| {
        var buf: [64]u8 = undefined;
        const s = test_vectors.runtimeCopy(&buf, r.input);
        try std.testing.expectEqual(r.h32, atStringHash(u32, s));
        try std.testing.expectEqual(r.h64, atStringHash(u64, s));
    }
}

test "atLiteralStringHashWithSalt vectors" {
    comptime {
        @setEvalBranchQuota(1_000_000);
        for (test_vectors.literal_salted_rows) |r| {
            if (atLiteralStringHashWithSalt(u32, test_vectors.salt32, r.input) != r.h32 or
                atLiteralStringHashWithSalt(u64, test_vectors.salt64, r.input) != r.h64)
                @compileError(test_vectors.mismatch("atLiteralStringHashWithSalt", r.input));
        }
    }
    for (test_vectors.literal_salted_rows) |r| {
        var buf: [64]u8 = undefined;
        const s = test_vectors.runtimeCopy(&buf, r.input);
        try std.testing.expectEqual(r.h32, atLiteralStringHashWithSalt(u32, test_vectors.salt32, s));
        try std.testing.expectEqual(r.h64, atLiteralStringHashWithSalt(u64, test_vectors.salt64, s));
    }
}

test "atStringHashWithSalt vectors" {
    comptime {
        @setEvalBranchQuota(1_000_000);
        for (test_vectors.string_salted_rows) |r| {
            if (atStringHashWithSalt(u32, test_vectors.salt32, r.input) != r.h32 or
                atStringHashWithSalt(u64, test_vectors.salt64, r.input) != r.h64)
                @compileError(test_vectors.mismatch("atStringHashWithSalt", r.input));
        }
    }
    for (test_vectors.string_salted_rows) |r| {
        var buf: [64]u8 = undefined;
        const s = test_vectors.runtimeCopy(&buf, r.input);
        try std.testing.expectEqual(r.h32, atStringHashWithSalt(u32, test_vectors.salt32, s));
        try std.testing.expectEqual(r.h64, atStringHashWithSalt(u64, test_vectors.salt64, s));
    }
}

test "comptime hash of a long string stays within the branch quota" {
    const long = "a" ** 10_000;
    const h = comptime atStringHash(u32, long);
    var buf: [10_000]u8 = undefined;
    @memset(&buf, 'a');
    try std.testing.expectEqual(h, atStringHash(u32, &buf));
}

test "joaat" {
    std.testing.refAllDecls(@This());
}
