const std = @import("std");
const builtin = @import("builtin");
const com = @import("com");
const abi = @import("abi.zig");
const common = @import("common.zig");
const files = @import("files.zig");
const model = @import("model.zig");
const project = @import("project.zig");
const lp = @import("lp_text.zig");
const json = @import("json.zig");

//----------------------------------------------------------------------------------------------------------------------
const HR = com.HRESULT;
const call = com.abi.calling_convention;
const Slice = abi.StrSlice;
const LegacyOut = abi.Out(abi.ILpProject);
const EnhancedOut = abi.Out(abi.ILpProofreadProject);
// A host may unload and reload the library. Avoid DLL-local caches of freed allocation slabs.
const allocator = if (builtin.is_test) std.testing.allocator else std.heap.c_allocator;

//======================================================================================================================
// Zig 0.17.1 cannot resolve stack symbols on Windows ARM64 due to an ntdll function pointer alignment error.
//======================================================================================================================
pub const debug = if (builtin.os.tag == .windows and builtin.cpu.arch == .aarch64) struct {
    pub const SelfInfo = void;
} else struct {};

//======================================================================================================================
// Constructors validate the input before writing to the caller's output
//======================================================================================================================
fn Factory(comptime enhanced: bool) type {
    return struct {
        const Out = abi.Out(project.Interface(enhanced));
        const Handle = project.Handle(enhanced);

        fn create(out: Out) HR {
            const data = model.Project.createDefault(allocator) catch return com.E_OUTOFMEMORY;
            return Handle.take(data, out);
        }

        fn parse(comptime format: type, bytes: []const u8, out: Out) HR {
            const data = if (format == lp)
                lp.parse(allocator, bytes) catch |err| return common.status(err)
            else
                json.parse(allocator, bytes, enhanced) catch |err| return common.status(err);
            return Handle.take(data, out);
        }

        fn fromText(comptime format: type, input: Slice, out: Out) HR {
            const bytes = input.bytes() catch |err| return common.status(err);
            return parse(format, bytes, out);
        }

        fn fromFile(comptime format: type, path: Slice, out: Out) HR {
            const filename = path.path() catch |err| return common.status(err);
            const bytes = files.read(allocator, filename) catch return common.io_error;
            defer allocator.free(bytes);
            return parse(format, bytes, out);
        }
    };
}

//======================================================================================================================
// Public C entry points
//======================================================================================================================
export fn lp_string_create(input: Slice, out: common.StringOut) callconv(call) HR {
    const bytes = input.bytes() catch |err| return common.status(err);
    return common.String.copy(allocator, out, bytes);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_project_create(out: LegacyOut) callconv(call) HR {
    return Factory(false).create(out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_project_import_lp_text(input: Slice, out: LegacyOut) callconv(call) HR {
    return Factory(false).fromText(lp, input, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_project_import_lp_file(path: Slice, out: LegacyOut) callconv(call) HR {
    return Factory(false).fromFile(lp, path, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_project_load_json(input: Slice, out: LegacyOut) callconv(call) HR {
    return Factory(false).fromText(json, input, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_project_load_json_file(path: Slice, out: LegacyOut) callconv(call) HR {
    return Factory(false).fromFile(json, path, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_proofread_project_create(out: EnhancedOut) callconv(call) HR {
    return Factory(true).create(out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_proofread_project_import_lp_text(input: Slice, out: EnhancedOut) callconv(call) HR {
    return Factory(true).fromText(lp, input, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_proofread_project_import_lp_file(path: Slice, out: EnhancedOut) callconv(call) HR {
    return Factory(true).fromFile(lp, path, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_proofread_project_load_json(input: Slice, out: EnhancedOut) callconv(call) HR {
    return Factory(true).fromText(json, input, out);
}

//----------------------------------------------------------------------------------------------------------------------
export fn lp_proofread_project_load_json_file(path: Slice, out: EnhancedOut) callconv(call) HR {
    return Factory(true).fromFile(json, path, out);
}

//======================================================================================================================
// Tests
//======================================================================================================================
test {
    _ = @import("model_tests.zig");
    _ = @import("handle_tests.zig");
    _ = json;
    _ = lp;
}
