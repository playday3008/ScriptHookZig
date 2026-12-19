//! Win32 declarations used by the bindings: re-exports from `std.os.windows` and the kernel32 functions and types that std does not provide.

const std = @import("std");
const w = std.os.windows;

pub const BOOL = w.BOOL;
pub const BYTE = w.BYTE;
pub const WORD = w.WORD;
pub const DWORD = w.DWORD;
pub const CHAR = w.CHAR;
pub const WCHAR = w.WCHAR;

pub const LPVOID = w.LPVOID;
pub const HANDLE = w.HANDLE;
pub const HMODULE = w.HMODULE;
pub const HINSTANCE = w.HINSTANCE;
pub const FARPROC = w.FARPROC;

pub const LPSTR = w.LPSTR;
pub const LPCSTR = w.LPCSTR;
pub const LPWSTR = w.LPWSTR;
pub const LPCWSTR = w.LPCWSTR;

pub const MAX_PATH = w.MAX_PATH;

pub const GetLastError = w.GetLastError;
pub const unexpectedError = w.unexpectedError;

pub extern "kernel32" fn GetModuleHandleW(
    lpModuleName: ?LPCWSTR,
) callconv(.winapi) ?HMODULE;

pub extern "kernel32" fn LoadLibraryW(
    lpLibFileName: LPCWSTR,
) callconv(.winapi) ?HMODULE;

pub extern "kernel32" fn GetProcAddress(
    hModule: HMODULE,
    lpProcName: LPCSTR,
) callconv(.winapi) ?FARPROC;

pub extern "kernel32" fn GetModuleFileNameW(
    hModule: ?HMODULE,
    lpFilename: LPWSTR,
    nSize: DWORD,
) callconv(.winapi) DWORD;

pub extern "kernel32" fn GetLongPathNameW(
    lpszShortPath: LPCWSTR,
    lpszLongPath: ?LPWSTR,
    cchBuffer: DWORD,
) callconv(.winapi) DWORD;

pub const HRSRC = *opaque {};
pub const HGLOBAL = w.HANDLE;

/// `MAKEINTRESOURCE(id)` or a pointer to the string. Integer IDs are not valid `WCHAR` pointers, hence `align(1)`.
const ResourceRaw = ?[*:0]align(1) const WCHAR;

/// The constructors `ResourceType` and `ResourceName` share. Each aliases them as its own declarations, so decl literals such as `.int(1)` work.
fn ResourceConstructors(comptime T: type) type {
    return struct {
        /// An integer ID, as `MAKEINTRESOURCE(id)`.
        pub fn int(id: u16) T {
            return .{ .raw = @ptrFromInt(id) };
        }

        /// A NUL-terminated wide string.
        pub fn name(s: LPCWSTR) T {
            return .{ .raw = s };
        }
    };
}

/// A resource type as the resource functions take it: an integer ID (`MAKEINTRESOURCE`) or a NUL-terminated wide string.
/// An extern struct around one pointer, so it is passed exactly like the `LPCWSTR` parameter it stands for, and comptime-known strings stay comptime-known.
pub const ResourceType = extern struct {
    raw: ResourceRaw,

    pub const int = ResourceConstructors(ResourceType).int;
    pub const name = ResourceConstructors(ResourceType).name;

    /// `RT_VERSION` (winuser.h).
    pub const version: ResourceType = .int(16);
};

/// A resource name as the resource functions take it: an integer ID (`MAKEINTRESOURCE`) or a NUL-terminated wide string.
/// An extern struct around one pointer, so it is passed exactly like the `LPCWSTR` parameter it stands for, and comptime-known strings stay comptime-known.
pub const ResourceName = extern struct {
    raw: ResourceRaw,

    pub const int = ResourceConstructors(ResourceName).int;
    pub const name = ResourceConstructors(ResourceName).name;

    /// `VS_VERSION_INFO` (verrsrc.h), the name of a module's `.version` resource.
    pub const version_info: ResourceName = .int(1);
};

pub extern "kernel32" fn FindResourceW(
    hModule: ?HMODULE,
    lpName: ResourceName,
    lpType: ResourceType,
) callconv(.winapi) ?HRSRC;

test "FindResourceW takes both integer IDs and strings" {
    const version = std.unicode.utf8ToUtf16LeStringLiteral("VERSION");
    _ = FindResourceW(null, .version_info, .version);
    _ = FindResourceW(null, .name(version), .name(version));
}

test "string names and types are comptime-known" {
    const name: ResourceName = comptime .name(std.unicode.utf8ToUtf16LeStringLiteral("VERSION"));
    const @"type": ResourceType = comptime .name(std.unicode.utf8ToUtf16LeStringLiteral("CUSTOM"));
    _ = FindResourceW(null, name, @"type");
}

pub extern "kernel32" fn LoadResource(
    hModule: ?HMODULE,
    hResInfo: HRSRC,
) callconv(.winapi) ?HGLOBAL;

pub extern "kernel32" fn LockResource(
    hResData: HGLOBAL,
) callconv(.winapi) ?LPVOID;

pub extern "kernel32" fn SizeofResource(
    hModule: ?HMODULE,
    hResInfo: HRSRC,
) callconv(.winapi) DWORD;

test "win32" {
    std.testing.refAllDecls(@This());
}
