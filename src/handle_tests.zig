const std = @import("std");
const com = @import("com");
const abi = @import("abi.zig");
const model = @import("model.zig");
const project = @import("project.zig");
const common = @import("common.zig");

//----------------------------------------------------------------------------------------------------------------------
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const Project = abi.ILpProofreadProject;
const Page = abi.ILpProofreadPage;
const Translation = abi.ILpTranslationLabel;
const Proof = abi.ILpProofreadLabel;
const String = abi.ILpString;

//======================================================================================================================
// Exercise the actual COM thunks with a leak-tracking allocator
//======================================================================================================================
fn slice(bytes: []const u8) abi.StrSlice {
    return .{ .ptr = bytes.ptr, .len = bytes.len };
}

//----------------------------------------------------------------------------------------------------------------------
fn create(allocator: std.mem.Allocator) !Project {
    return takeProject(try model.Project.createDefault(allocator));
}

//----------------------------------------------------------------------------------------------------------------------
fn takeProject(data: *model.Project) !Project {
    var ptr: ?*Project.Raw = null;
    try com.check(project.Handle(true).take(data, &ptr));
    return Project.fromRawTyped(ptr.?);
}

//----------------------------------------------------------------------------------------------------------------------
fn exerciseHandles(allocator: std.mem.Allocator) !void {
    const root = try create(allocator);
    defer root.release();
    const base = try root.queryInterface(abi.ILpProjectBase);
    defer base.release();

    try com.check(root.call(.set_name, .{slice("project")}));
    var name_ptr: ?*String.Raw = null;
    try com.check(root.call(.get_name, .{&name_ptr}));
    String.fromRawTyped(name_ptr.?).release();

    var page_ptr: ?*Page.Raw = null;
    com.check(root.call(.add_page, .{ slice("a.png"), &page_ptr })) catch |err| {
        try expect(page_ptr == null);
        try expectEqual(0, base.call(.page_count, .{}));
        return err;
    };
    const page = Page.fromRawTyped(page_ptr.?);
    defer page.release();

    var original_ptr: ?*Translation.Raw = null;
    const add = page.call(.add_translation_label, .{ 0.5, 0.25, 1, slice("original"), &original_ptr });
    com.check(add) catch |err| {
        try expect(original_ptr == null);
        try expectEqual(0, page.call(.translation_label_count, .{}));
        return err;
    };
    const original = Translation.fromRawTyped(original_ptr.?);
    defer original.release();

    var text_ptr: ?*String.Raw = null;
    try com.check(original.call(.get_text, .{&text_ptr}));
    const text = String.fromRawTyped(text_ptr.?);
    defer text.release();
    try com.check(original.call(.set_text, .{slice("replacement")}));
    try com.check(root.call(.enable_proofread_mode, .{}));

    var proof_ptr: ?*Proof.Raw = null;
    try com.check(page.call(.get_proofread_label, .{ 0, &proof_ptr }));
    const proof = Proof.fromRawTyped(proof_ptr.?);
    defer proof.release();

    var result_ptr: ?*String.Raw = null;
    try com.check(root.call(.export_json, .{&result_ptr}));
    String.fromRawTyped(result_ptr.?).release();
    try com.check(root.call(.export_lp_text, .{&result_ptr}));
    String.fromRawTyped(result_ptr.?).release();
    try com.check(root.call(.clear_pages, .{}));
    try com.check(page.call(.clear_proofread_labels, .{}));

    var origin_ptr: ?*Translation.Raw = null;
    try com.check(proof.call(.get_origin_translation_label, .{&origin_ptr}));
    const source = Translation.fromRawTyped(origin_ptr.?);
    defer source.release();
    try expectEqual(common.mode_active, source.call(.set_text, .{slice("late edit")}));
    try expect(proof.call(.is_deleted, .{}));
    const bytes = text.call(.as_ptr, .{})[0..text.call(.byte_len, .{})];
    try std.testing.expectEqualStrings("original", bytes);
}

//----------------------------------------------------------------------------------------------------------------------
test "COM handles, string snapshots and optional outputs unwind on each allocation failure" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, exerciseHandles, .{});
}

//======================================================================================================================
// Cross-project page imports
//======================================================================================================================
fn importSource(allocator: std.mem.Allocator, proofread: bool) !Page {
    const root = try create(allocator);
    defer root.release();
    var ptr: ?*Page.Raw = null;
    try com.check(root.call(.add_page, .{ slice("B.png"), &ptr }));
    const page = Page.fromRawTyped(ptr.?);
    errdefer page.release();
    // Identical translations make the reordered origins impossible to infer from label values.
    for (0..2) |_| {
        try com.check(page.call(.add_translation_label, .{ 0.5, 0.25, 1, slice("a\x00b"), null }));
    }
    if (!proofread) return page;

    try com.check(root.call(.enable_proofread_mode, .{}));
    try com.check(page.call(.move_proofread_label, .{ 1, 0 }));
    try com.check(page.call(.remove_proofread_label, .{1}));
    try com.check(page.call(.add_proofread_label, .{ 1, 0, 2, slice("new"), null }));
    var edited_ptr: ?*Proof.Raw = null;
    try com.check(page.call(.get_proofread_label, .{ 0, &edited_ptr }));
    const edited = Proof.fromRawTyped(edited_ptr.?);
    defer edited.release();
    try com.check(edited.call(.set_text, .{slice("edited")}));
    try com.check(edited.call(.set_position, .{ 0.75, 0.125 }));
    try com.check(edited.call(.set_category_index, .{7}));
    try com.check(edited.call(.set_proofread_confirmed, .{true}));
    return page;
}

//----------------------------------------------------------------------------------------------------------------------
fn importIntoProofreading(allocator: std.mem.Allocator, proofread: bool) !void {
    const source = try importSource(allocator, proofread);
    defer source.release();
    const data = try model.Project.createDefault(allocator);
    defer data.release();
    const target = try takeProject(data.retain());
    defer target.release();
    try com.check(target.call(.enable_proofread_mode, .{}));

    var ptr: ?*Page.Raw = null;
    const mode: abi.PageImportMode = if (proofread) .flatten_proofread else .strict;
    const map = [_]u32{ 1, 0, 7, 3, 4, 5, 6, 2 };
    com.check(target.call(.import_page, .{ source.raw, 0, mode, &map, map.len, &ptr })) catch |err| {
        try expect(ptr == null and data.proofread_mode);
        try expectEqual(0, data.pages.items.len);
        return err;
    };
    const imported = Page.fromRawTyped(ptr.?);
    defer imported.release();
    try expect(imported.call(.is_proofread_mode, .{}));
    try expectEqual(common.mode_active, imported.call(.clear_translation_labels, .{}));
    try com.check(source.call(.set_name, .{slice("changed")}));
    // Import again without a map to verify that neither source layer was modified.
    try com.check(target.call(.import_page, .{ source.raw, 1, .strict, null, 0, null }));
    const unmapped = data.pages.items[1];
    try expectEqual(1, unmapped.labels.items[0].category_index);
    if (proofread) {
        try expectEqual(7, unmapped.proofread_labels.items[0].category_index);
        try com.check(source.call(.clear_proofread_labels, .{}));
    } else {
        try com.check(source.call(.clear_translation_labels, .{}));
    }

    const copy = data.pages.items[0];
    try std.testing.expectEqualStrings("B.png", copy.name);
    try expect(copy.proofread_initialized);
    const labels = copy.labels.items;
    const proofs = copy.proofread_labels.items;
    try expectEqual(2, labels.len);
    for (labels) |label| try expectEqual(0, label.category_index);
    try std.testing.expectEqualStrings("a\x00b", labels[0].text);
    if (proofread) {
        try expectEqual(3, proofs.len);
        try expectEqual(2, proofs[0].category_index);
        try expectEqual(0, proofs[1].category_index);
        try expectEqual(7, proofs[2].category_index);
        try expect(proofs[0].origin == labels[1]);
        try expect(proofs[0].proofread_confirmed and !proofs[0].deleted);
        try std.testing.expectEqualStrings("edited", proofs[0].text);
        try expect(proofs[1].origin == labels[0] and proofs[1].deleted);
        try expect(proofs[2].origin == null);
        try com.check(imported.call(.restore_proofread_label, .{1}));
        try expect(!proofs[1].deleted);
    } else {
        try expectEqual(2, proofs.len);
        for (proofs, labels) |proof, label| {
            try expect(proof != label and proof.origin == label and !proof.proofread_confirmed);
            try expectEqual(label.category_index, proof.category_index);
            try std.testing.expectEqualStrings(label.text, proof.text);
        }
    }
}

//----------------------------------------------------------------------------------------------------------------------
test "imports into proofreading remap both layers and preserve origins atomically at every allocation failure" {
    inline for (.{ false, true }) |proofread| {
        try std.testing.checkAllAllocationFailures(
            std.testing.allocator,
            importIntoProofreading,
            .{proofread},
        );
    }
}

//----------------------------------------------------------------------------------------------------------------------
test "translation imports honor final indices, reject duplicate names and apply the requested downgrade" {
    const source = try importSource(std.testing.allocator, true);
    defer source.release();
    const data = try model.Project.createDefault(std.testing.allocator);
    defer data.release();
    const target = try takeProject(data.retain());
    defer target.release();
    const first = try data.addPage("A.png");
    const last = try data.addPage("C.png");
    try expectEqual(com.E_POINTER, target.call(.import_page, .{ null, 0, .strict, null, 0, null }));
    try expectEqual(com.E_POINTER, target.call(.import_page, .{ source.raw, 1, .translation_only, null, 1, null }));
    try expectEqual(common.mode_inactive, target.call(.import_page, .{ source.raw, 1, .strict, null, 0, null }));
    const out_of_bounds = target.call(.import_page, .{ source.raw, 3, .translation_only, null, 0, null });
    try expectEqual(common.bounds, out_of_bounds);
    try expectEqual(2, data.pages.items.len);

    // The edited proof's index equals the map length and must survive flattening unchanged.
    const map = [_]u32{ 1, 0, 4, 3, 2, 5, 6 };
    try com.check(target.call(.import_page, .{ source.raw, 1, .translation_only, &map, map.len, null }));
    const copy = data.pages.items[1];
    try expect(data.pages.items[0] == first and data.pages.items[2] == last);
    try expect(!copy.proofread_initialized and copy.proofread_labels.items.len == 0);
    try expectEqual(2, copy.labels.items.len);
    try expectEqual(0, copy.labels.items[0].category_index);
    try std.testing.expectEqualStrings("a\x00b", copy.labels.items[0].text);
    const duplicate = target.call(.import_page, .{ source.raw, 0, .translation_only, null, 0, null });
    try expectEqual(common.already_exists, duplicate);
    try com.check(source.call(.set_name, .{slice("b.PNG")}));
    const case_variant = target.call(.import_page, .{ source.raw, 3, .flatten_proofread, null, 0, null });
    try expectEqual(common.already_exists, case_variant);
    try expectEqual(3, data.pages.items.len);

    try com.check(source.call(.set_name, .{slice("D.png")}));
    try com.check(target.call(.import_page, .{ source.raw, 3, .flatten_proofread, &map, map.len, null }));
    const flat = data.pages.items[3];
    try expect(!data.proofread_mode and !flat.proofread_initialized);
    try expectEqual(0, flat.proofread_labels.items.len);
    try expectEqual(2, flat.labels.items.len);
    const edited = flat.labels.items[0];
    try std.testing.expectEqualStrings("edited", edited.text);
    try expect(edited.x == 0.75 and edited.y == 0.125 and edited.category_index == 7);
    try std.testing.expectEqualStrings("new", flat.labels.items[1].text);
    try expectEqual(4, flat.labels.items[1].category_index);

    const translation = try importSource(std.testing.allocator, false);
    defer translation.release();
    try com.check(translation.call(.set_name, .{slice("E.png")}));
    try com.check(target.call(.import_page, .{ translation.raw, 0, .flatten_proofread, &map, 0, null }));
    try expectEqual(2, data.pages.items[0].labels.items.len);
    try expectEqual(1, data.pages.items[0].labels.items[0].category_index);
    try expect(data.pages.items[1] == first);
}

//======================================================================================================================
// Concurrent callers share a project lock across distinct COM handles
//======================================================================================================================
const Worker = struct {
    page: Page,
    label: Translation,
    failed: std.atomic.Value(bool) = .init(false),

    fn run(self: *Worker) void {
        for (0..250) |i| {
            self.page.addRef();
            defer self.page.release();
            var ptr: ?*Translation.Raw = null;
            self.check(self.page.call(.get_translation_label, .{ 0, &ptr }));
            const current = Translation.fromRawTyped(ptr orelse return);
            defer current.release();
            const x: f64 = @floatFromInt(i);
            const hr = current.call(.set_position, .{ x, -x });
            if (hr != common.mode_active) self.check(hr);
            if (self.page.call(.is_proofread_mode, .{})) {
                if (self.label.call(.set_category_index, .{10}) != common.mode_active) {
                    self.failed.store(true, .release);
                }
            }
        }
    }

    fn check(self: *Worker, hr: com.HRESULT) void {
        if (com.failed(hr)) self.failed.store(true, .release);
    }
};

//----------------------------------------------------------------------------------------------------------------------
test "mode changes serialize with writes from old handles and concurrent releases" {
    const root = try create(std.testing.allocator);
    defer root.release();
    var page_ptr: ?*Page.Raw = null;
    try com.check(root.call(.add_page, .{ slice("page"), &page_ptr }));
    const page = Page.fromRawTyped(page_ptr.?);
    defer page.release();
    var ptr: ?*Translation.Raw = null;
    try com.check(page.call(.add_translation_label, .{ 0, 0, 0, slice("x"), &ptr }));
    const label = Translation.fromRawTyped(ptr.?);
    defer label.release();

    var worker: Worker = .{ .page = page, .label = label };
    {
        var threads: [4]std.Thread = undefined;
        var started: usize = 0;
        defer for (threads[0..started]) |thread| thread.join();
        for (&threads) |*thread| {
            thread.* = try std.Thread.spawn(.{}, Worker.run, .{&worker});
            started += 1;
        }
        try com.check(root.call(.enable_proofread_mode, .{}));
    }
    try expect(!worker.failed.load(.acquire));
    var proof_ptr: ?*Proof.Raw = null;
    try com.check(page.call(.get_proofread_label, .{ 0, &proof_ptr }));
    const proof = Proof.fromRawTyped(proof_ptr.?);
    defer proof.release();
    try expectEqual(label.call(.get_x, .{}), proof.call(.get_x, .{}));
    try expectEqual(-proof.call(.get_x, .{}), proof.call(.get_y, .{}));
    try expectEqual(0, label.call(.get_category_index, .{}));
}
