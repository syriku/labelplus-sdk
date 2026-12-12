const std = @import("std");
const builtin = @import("builtin");

//----------------------------------------------------------------------------------------------------------------------
const Allocator = std.mem.Allocator;
const File = std.Io.File;

//======================================================================================================================
// Synchronous file access from host threads
//======================================================================================================================
pub fn read(allocator: Allocator, path: []const u8) ![]u8 {
    const io = std.Io.Threaded.global_single_threaded.io();
    const file = if (builtin.os.tag == .windows)
        try openWindows(allocator, path, false)
    else
        try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);

    var reader = file.reader(io, &.{});
    const bytes = try reader.interface.allocRemaining(allocator, .unlimited);
    errdefer allocator.free(bytes);
    if (!std.unicode.utf8ValidateSlice(bytes)) return error.InvalidUtf8;
    return bytes;
}

//----------------------------------------------------------------------------------------------------------------------
pub fn write(allocator: Allocator, path: []const u8, bytes: []const u8) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    const file = if (builtin.os.tag == .windows)
        try openWindows(allocator, path, true)
    else
        try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    try file.writeStreamingAll(io, bytes);
}

//----------------------------------------------------------------------------------------------------------------------
// Zig 0.17.1's debug Windows path conversion can exceed a host's 1 MiB thread stack.
// Keep both the UTF-16 path and the normalized NT name on the heap.
fn openWindows(allocator: Allocator, path: []const u8, writing: bool) !File {
    const w = std.os.windows;
    const wide = try std.unicode.utf8ToUtf16LeAllocZ(allocator, path);
    defer allocator.free(wide);
    var name = w.UNICODE_STRING.empty;
    if (!w.ntdll.RtlDosPathNameToNtPathName_U(wide.ptr, &name, null, null).toBool()) return error.BadPathName;
    defer w.ntdll.RtlFreeUnicodeString(&name);

    var handle: w.HANDLE = undefined;
    var result: w.IO_STATUS_BLOCK = undefined;
    const status = w.ntdll.NtCreateFile(
        &handle,
        .{
            .STANDARD = .{ .SYNCHRONIZE = true },
            .GENERIC = .{ .READ = !writing, .WRITE = writing },
        },
        &.{ .ObjectName = &name },
        &result,
        null,
        .{ .NORMAL = true },
        .VALID_FLAGS,
        if (writing) .OVERWRITE_IF else .OPEN,
        .{ .NON_DIRECTORY_FILE = true, .IO = .SYNCHRONOUS_NONALERT },
        null,
        0,
    );
    if (status != .SUCCESS) return error.OpenFailed;
    return .{ .handle = handle, .flags = .{ .nonblocking = false } };
}
