const std = @import("std");
const com = @import("com");
const abi = @import("abi.zig");
const common = @import("common.zig");
const model = @import("model.zig");
const page = @import("page.zig");
const label = @import("label.zig");

//----------------------------------------------------------------------------------------------------------------------
const Allocator = std.mem.Allocator;
const HR = com.HRESULT;
const Page = abi.ILpProofreadPage;
const Translation = abi.ILpTranslationLabel;
const Proof = abi.ILpProofreadLabel;

//======================================================================================================================
// Build a detached page before committing anything to the destination project.
//======================================================================================================================
pub fn snapshot(
    allocator: Allocator,
    source: Page,
    target_proofread: bool,
    mode: abi.PageImportMode,
    out: **model.Page,
) HR {
    var reader: Reader = .{ .source = source };
    const copy = reader.read(allocator, target_proofread, mode) catch |err| return switch (err) {
        error.SourceFailed => reader.failure,
        error.ModeInactive => common.mode_inactive,
        else => common.status(err),
    };
    // As in schema 2 loading, existing proofs take precedence over a missing initialization flag.
    if (target_proofread and copy.proofread_labels.items.len == 0) copy.initialize() catch {
        copy.release();
        return com.E_OUTOFMEMORY;
    };
    out.* = copy;
    return com.S_OK;
}

//----------------------------------------------------------------------------------------------------------------------
const Layers = enum {
    both,
    translations,
    flattened,

    fn select(source_proofread: bool, target_proofread: bool, mode: abi.PageImportMode) !Layers {
        if (!source_proofread or target_proofread) return .both;
        return switch (mode) {
            .strict => error.ModeInactive,
            .translation_only => .translations,
            .flatten_proofread => .flattened,
            _ => error.InvalidArgument,
        };
    }
};

//======================================================================================================================
// Local pages can be read under one source lock, including the initialized flag of an inactive, empty layer.
//======================================================================================================================
fn copyLocal(allocator: Allocator, source: *const model.Page, layers: Layers) !*model.Page {
    const name = try common.pageName(.{ .ptr = source.name.ptr, .len = source.name.len });
    const copy = try model.Page.create(allocator, name);
    errdefer copy.release();
    if (layers == .flattened) {
        for (source.proofread_labels.items) |item| {
            if (!item.deleted) _ = try copy.addLabel(false, item.x, item.y, item.category_index, item.text);
        }
        return copy;
    }

    var origins: std.AutoHashMapUnmanaged(*model.Label, *model.Label) = .empty;
    defer origins.deinit(allocator);
    for (source.labels.items) |item| {
        const dest = try copy.addLabel(false, item.x, item.y, item.category_index, item.text);
        if (layers == .both and source.proofread_labels.items.len != 0) try origins.put(allocator, item, dest);
    }
    if (layers == .both) {
        copy.proofread_initialized = source.proofread_initialized;
        for (source.proofread_labels.items) |item| {
            const dest = try copy.addLabel(true, item.x, item.y, item.category_index, item.text);
            dest.proofread_confirmed = item.proofread_confirmed;
            dest.deleted = item.deleted;
            if (item.origin) |origin| {
                dest.origin = (origins.get(origin) orelse return error.InvalidFormat).retain();
            }
        }
    }
    return copy;
}

//======================================================================================================================
// COM sources. Keep each canonical IUnknown alive until all origin lookups are complete.
//======================================================================================================================
const Origin = struct {
    owner: com.IUnknown,
    copy: ?*model.Label,

    fn key(owner: com.IUnknown) *anyopaque {
        // A foreign page may also return SDK label handles. Each getter wraps the same node in a fresh handle.
        const Object = com.Implement(label.Label, Translation);
        if (Object.tryFromInterface(com.IUnknown, owner)) |obj| return obj.impl.data;
        return owner.asRaw();
    }
};

//----------------------------------------------------------------------------------------------------------------------
const Reader = struct {
    const Origins = std.AutoHashMapUnmanaged(*anyopaque, Origin);

    source: Page,
    failure: HR = com.S_OK,

    fn check(self: *Reader, hr: HR) !void {
        if (com.failed(hr)) {
            self.failure = hr;
            return error.SourceFailed;
        }
    }

    fn get(self: *Reader, comptime I: type, object: anytype, comptime method: anytype, args: anytype) !I {
        var raw: ?*I.Raw = null;
        try self.check(object.call(method, args ++ .{&raw}));
        return I.fromRawTyped(raw orelse return error.InvalidFormat);
    }

    fn bytes(self: *Reader, string: abi.ILpString) !abi.StrSlice {
        var result: abi.StrSlice = .{ .ptr = null, .len = 0 };
        try self.check(string.call(.as_bytes, .{ &result.ptr, &result.len }));
        return result;
    }

    fn identity(self: *Reader, item: Translation) !com.IUnknown {
        var raw: ?*anyopaque = null;
        try self.check(item.queryInterfaceRaw(&com.IUnknown.IID, &raw));
        return com.IUnknown.fromRaw(raw orelse return error.InvalidFormat);
    }

    fn copyLabel(self: *Reader, copy: *model.Page, item: anytype, proofread: bool) !*model.Label {
        const x = item.call(.get_x, .{});
        const y = item.call(.get_y, .{});
        if (!std.math.isFinite(x) or !std.math.isFinite(y)) return error.InvalidArgument;
        const text = try self.get(abi.ILpString, item, .get_text, .{});
        defer text.release();
        const data = try self.bytes(text);
        return copy.addLabel(proofread, x, y, item.call(.get_category_index, .{}), try data.bytes());
    }

    fn read(self: *Reader, allocator: Allocator, target_proofread: bool, mode: abi.PageImportMode) !*model.Page {
        const Object = com.Implement(page.Page, Page);
        if (Object.tryFromInterface(Page, self.source)) |obj| {
            const project = obj.impl.project;
            project.lock();
            defer project.unlock();
            const layers = try Layers.select(project.proofread_mode, target_proofread, mode);
            return copyLocal(allocator, obj.impl.data, layers);
        }

        const proofread = self.source.call(.is_proofread_mode, .{});
        const layers = try Layers.select(proofread, target_proofread, mode);
        const name = try self.get(abi.ILpString, self.source, .get_name, .{});
        defer name.release();
        const page_name = try common.pageName(try self.bytes(name));
        const copy = try model.Page.create(allocator, page_name);
        errdefer copy.release();

        var origins: Origins = .empty;
        defer {
            var it = origins.valueIterator();
            while (it.next()) |entry| entry.owner.release();
            origins.deinit(allocator);
        }
        const proofs = if (layers == .translations) 0 else self.source.call(.proofread_label_count, .{});
        if (layers != .flattened) {
            try self.copyTranslations(copy, if (proofs == 0) null else &origins);
        }
        try self.copyProofs(copy, proofs, if (layers == .flattened) null else &origins);
        copy.proofread_initialized = layers == .both and (proofread or proofs != 0);
        return copy;
    }

    fn copyTranslations(self: *Reader, copy: *model.Page, origins: ?*Origins) !void {
        for (0..self.source.call(.translation_label_count, .{})) |i| {
            const index: u32 = @intCast(i);
            const item = try self.get(Translation, self.source, .get_translation_label, .{index});
            defer item.release();
            const dest = try self.copyLabel(copy, item, false);
            const map = origins orelse continue;
            const owner = try self.identity(item);
            errdefer owner.release();
            const entry = try map.getOrPut(copy.allocator, Origin.key(owner));
            if (entry.found_existing) return error.InvalidFormat;
            entry.value_ptr.* = .{ .owner = owner, .copy = dest };
        }
    }

    fn copyProofs(self: *Reader, copy: *model.Page, count: u32, origins: ?*Origins) !void {
        for (0..count) |i| {
            const index: u32 = @intCast(i);
            const item = try self.get(Proof, self.source, .get_proofread_label, .{index});
            defer item.release();
            const deleted = item.call(.is_deleted, .{});
            const map = origins orelse {
                if (!deleted) _ = try self.copyLabel(copy, item, false);
                continue;
            };

            const dest = try self.copyLabel(copy, item, true);
            dest.proofread_confirmed = item.call(.is_proofread_confirmed, .{});
            dest.deleted = deleted;
            if (item.call(.is_added, .{})) {
                if (deleted) return error.InvalidFormat;
                continue;
            }
            const origin = try self.get(Translation, item, .get_origin_translation_label, .{});
            defer origin.release();
            const owner = try self.identity(origin);
            defer owner.release();
            const entry = map.getPtr(Origin.key(owner)) orelse return error.InvalidFormat;
            dest.origin = (entry.copy orelse return error.InvalidFormat).retain();
            entry.copy = null;
        }
    }
};
