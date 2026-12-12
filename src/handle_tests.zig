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
    var ptr: ?*Project.Raw = null;
    try com.check(project.Handle(true).take(try model.Project.createDefault(allocator), &ptr));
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
