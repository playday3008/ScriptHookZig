//! Win32 declarations used by the bindings: re-exports from `std.os.windows`
//! and the kernel32 functions and types that std does not provide.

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

/// A resource name or type as `FindResourceW` takes it: a wide string or a `makeIntResourceW` integer ID.
/// Same as `LPCWSTR` but 1-byte aligned, because odd IDs such as 1 are not valid 2-byte-aligned pointers.
pub const LPCWSTR_RESOURCE = [*:0]align(1) const WCHAR;

pub fn makeIntResourceW(comptime id: u16) LPCWSTR_RESOURCE {
    return @ptrFromInt(id);
}

pub const VS_VERSION_INFO = 1;
pub const RT_VERSION = makeIntResourceW(16);

pub extern "kernel32" fn FindResourceW(
    hModule: ?HMODULE,
    lpName: LPCWSTR_RESOURCE,
    lpType: LPCWSTR_RESOURCE,
) callconv(.winapi) ?HRSRC;

test "FindResourceW takes both integer IDs and strings" {
    const by_id: LPCWSTR_RESOURCE = makeIntResourceW(VS_VERSION_INFO);
    const by_name: LPCWSTR_RESOURCE = std.unicode.utf8ToUtf16LeStringLiteral("VERSION");
    _ = FindResourceW(null, by_id, RT_VERSION);
    _ = FindResourceW(null, by_name, by_name);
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
