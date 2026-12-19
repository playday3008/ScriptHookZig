//! Win32 declarations for the bindings: re-exports from `std.os.windows` and the kernel32 functions and types that std does not provide.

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

    // Predefined types: the `RT_*` constants (winuser.h).
    pub const cursor: ResourceType = .int(1);
    pub const bitmap: ResourceType = .int(2);
    pub const icon: ResourceType = .int(3);
    pub const menu: ResourceType = .int(4);
    pub const dialog: ResourceType = .int(5);
    pub const string: ResourceType = .int(6);
    pub const font_dir: ResourceType = .int(7);
    pub const font: ResourceType = .int(8);
    pub const accelerator: ResourceType = .int(9);
    pub const rc_data: ResourceType = .int(10);
    pub const message_table: ResourceType = .int(11);
    pub const group_cursor: ResourceType = .int(12);
    pub const group_icon: ResourceType = .int(14);
    pub const version: ResourceType = .int(16);
    pub const dlg_include: ResourceType = .int(17);
    pub const plug_play: ResourceType = .int(19);
    pub const vxd: ResourceType = .int(20);
    pub const ani_cursor: ResourceType = .int(21);
    pub const ani_icon: ResourceType = .int(22);
    pub const html: ResourceType = .int(23);
    pub const manifest: ResourceType = .int(24);
};

/// A resource name as the resource functions take it: an integer ID (`MAKEINTRESOURCE`) or a NUL-terminated wide string.
/// An extern struct around one pointer, so it is passed exactly like the `LPCWSTR` parameter it stands for, and comptime-known strings stay comptime-known.
pub const ResourceName = extern struct {
    raw: ResourceRaw,

    pub const int = ResourceConstructors(ResourceName).int;
    pub const name = ResourceConstructors(ResourceName).name;

    /// `VS_VERSION_INFO` (verrsrc.h), the name of a module's `.version` resource.
    pub const version_info: ResourceName = .int(1);

    // Names of `.manifest` resources (winuser.h).

    /// `CREATEPROCESS_MANIFEST_RESOURCE_ID`
    pub const create_process_manifest: ResourceName = .int(1);
    /// `ISOLATIONAWARE_MANIFEST_RESOURCE_ID`
    pub const isolation_aware_manifest: ResourceName = .int(2);
    /// `ISOLATIONAWARE_NOSTATICIMPORT_MANIFEST_RESOURCE_ID`
    pub const isolation_aware_no_static_import_manifest: ResourceName = .int(3);
    /// `ISOLATIONPOLICY_MANIFEST_RESOURCE_ID`
    pub const isolation_policy_manifest: ResourceName = .int(4);
    /// `ISOLATIONPOLICY_BROWSER_MANIFEST_RESOURCE_ID`
    pub const isolation_policy_browser_manifest: ResourceName = .int(5);
    /// `MINIMUM_RESERVED_MANIFEST_RESOURCE_ID`: the lowest manifest ID reserved by the system, inclusive.
    pub const min_reserved_manifest: ResourceName = .int(1);
    /// `MAXIMUM_RESERVED_MANIFEST_RESOURCE_ID`: the highest manifest ID reserved by the system, inclusive.
    pub const max_reserved_manifest: ResourceName = .int(16);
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
