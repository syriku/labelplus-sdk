const std = @import("std");
const com = @import("com");
const abi = @import("abi.zig");
const lp = @import("lp_text.zig");

//----------------------------------------------------------------------------------------------------------------------
const Allocator = std.mem.Allocator;
const HR = com.HRESULT;
pub const StringOut = abi.Out(abi.ILpString);

//======================================================================================================================
// SDK-specific status codes and input validation
//======================================================================================================================
pub const bounds = com.fromCode(0x8000000B);

//----------------------------------------------------------------------------------------------------------------------
pub const not_found = com.fromCode(0x80070490);

//----------------------------------------------------------------------------------------------------------------------
pub const already_exists = com.fromCode(0x800700B7);

//----------------------------------------------------------------------------------------------------------------------
pub const invalid_format = com.fromCode(0x80041001);

//----------------------------------------------------------------------------------------------------------------------
pub const io_error = com.fromCode(0x80041002);

//----------------------------------------------------------------------------------------------------------------------
pub const mode_active = com.fromCode(0x80041003);

//----------------------------------------------------------------------------------------------------------------------
pub const mode_inactive = com.fromCode(0x80041004);

//----------------------------------------------------------------------------------------------------------------------
pub fn status(err: anyerror) HR {
    return switch (err) {
        error.NullPointer => com.E_POINTER,
        error.InvalidArgument => com.E_INVALIDARG,
        error.Io => io_error,
        error.OutOfMemory => com.E_OUTOFMEMORY,
        else => invalid_format,
    };
}

//----------------------------------------------------------------------------------------------------------------------
pub fn pageName(name: abi.StrSlice) ![]const u8 {
    const text = try name.bytes();
    if (lp.trim(text).len == 0) return error.InvalidArgument;
    return text;
}

//----------------------------------------------------------------------------------------------------------------------
pub fn move(list: anytype, from: u32, to: u32) HR {
    if (from >= list.items.len or to >= list.items.len) return bounds;
    if (from != to) {
        const item = list.orderedRemove(from);
        list.insertAssumeCapacity(to, item);
    }
    return com.S_OK;
}

//======================================================================================================================
// Immutable strings own their bytes independently of all model and caller lifetimes
//======================================================================================================================
pub const String = struct {
    allocator: Allocator,
    data: []const u8,

    pub fn copy(allocator: Allocator, out: StringOut, text: []const u8) HR {
        if (out == null) return com.E_POINTER;
        const owned = allocator.dupe(u8, text) catch return com.E_OUTOFMEMORY;
        return take(allocator, out, owned);
    }

    /// Consumes the allocation even when the output pointer or COM allocation fails.
    pub fn take(allocator: Allocator, out: StringOut, owned: []u8) HR {
        const dest = out orelse {
            allocator.free(owned);
            return com.E_POINTER;
        };
        const Object = com.Implement(String, abi.ILpString);
        const obj = Object.create(allocator, .{ .allocator = allocator, .data = owned }) catch {
            allocator.free(owned);
            return com.E_OUTOFMEMORY;
        };
        dest.* = obj.asInterface(abi.ILpString).raw;
        return com.S_OK;
    }

    pub fn deinit(self: *String) void {
        self.allocator.free(self.data);
    }

    pub fn byte_len(self: *const String) usize {
        return self.data.len;
    }

    pub fn as_ptr(self: *const String) [*]const u8 {
        return self.data.ptr;
    }

    pub fn as_bytes(self: *const String, ptr: ?*?[*]const u8, len: ?*usize) HR {
        if (ptr == null or len == null) return com.E_POINTER;
        ptr.?.* = self.data.ptr;
        len.?.* = self.data.len;
        return com.S_OK;
    }
};
