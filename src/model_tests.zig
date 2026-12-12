const std = @import("std");
const model = @import("model.zig");

//----------------------------------------------------------------------------------------------------------------------
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const expectText = testing.expectEqualStrings;

//======================================================================================================================
// Project-wide mode transition
//======================================================================================================================
fn enableAcrossPages(allocator: std.mem.Allocator) !void {
    const project = try model.Project.createDefault(allocator);
    defer project.release();
    const first = try project.addPage("first");
    const original = try first.addLabel(false, 0.25, 0.5, 1, "original");
    const draft = (try first.addLabel(true, 0, 0, 0, "draft")).retain();
    defer draft.release();

    const initialized = try project.addPage("initialized");
    _ = try initialized.addLabel(false, 1, 1, 0, "translation");
    try initialized.initialize();
    const saved = initialized.proofread_labels.items[0];
    saved.proofread_confirmed = true;

    const last = try project.addPage("last");
    _ = try last.addLabel(false, 2, 3, 0, "one");
    _ = try last.addLabel(false, 4, 5, 1, "two");

    project.enableProofreading() catch |err| {
        // Even an allocation failure on the very last label must leave earlier pages untouched.
        try expect(!project.proofread_mode);
        try expect(!first.proofread_initialized and !last.proofread_initialized);
        try expectEqual(1, first.proofread_labels.items.len);
        try expect(first.proofread_labels.items[0] == draft);
        try expect(first.labels.items[0] == original);
        try expect(initialized.proofread_initialized and initialized.proofread_labels.items[0] == saved);
        try expectEqual(0, last.proofread_labels.items.len);
        return err;
    };

    try expect(project.proofread_mode and first.proofread_initialized and last.proofread_initialized);
    try expectText("draft", draft.text);
    const copied = first.proofread_labels.items[0];
    try expect(copied != original and copied.origin == original);
    try expectText("original", copied.text);
    try expectEqual(original.x, copied.x);
    try expectEqual(original.y, copied.y);
    try expectEqual(original.category_index, copied.category_index);
    try expect(initialized.proofread_labels.items[0] == saved and saved.proofread_confirmed);
    try expectEqual(2, last.proofread_labels.items.len);
    for (last.labels.items, last.proofread_labels.items) |label, proof| try expect(proof.origin == label);

    copied.deleted = true;
    try first.initialize();
    try project.enableProofreading();
    try expect(first.proofread_labels.items[0] == copied and copied.deleted);
}

//----------------------------------------------------------------------------------------------------------------------
test "enabling proofreading is atomic, idempotent, and leak-free at every allocation failure" {
    try testing.checkAllAllocationFailures(testing.allocator, enableAcrossPages, .{});
}

//======================================================================================================================
// Independent ownership of pages, labels and origins
//======================================================================================================================
test "retained pages and proofread labels survive removing their owners" {
    const detached = page: {
        const project = try model.Project.create(testing.allocator);
        defer project.release();
        const first = try project.addPage("kept");
        _ = try first.addLabel(false, 0, 0, 0, "source");
        _ = try first.addLabel(false, 0, 1, 1, "other");
        try first.initialize();
        _ = try project.addPage("discarded");

        const retained = first.retain();
        model.clearNodes(&project.pages);
        break :page retained;
    };

    const removed = label: {
        defer detached.release();
        try expectText("kept", detached.name);
        const added = try detached.addLabel(true, 0, 0, 0, "added");
        const proofs = detached.proofread_labels.items;
        std.mem.swap(*model.Label, &proofs[0], &proofs[1]);
        const retained = proofs[1].retain();
        errdefer retained.release();
        detached.removeTranslation(0);
        try expectEqual(1, detached.labels.items.len);
        try expectEqual(2, detached.proofread_labels.items.len);
        try expect(detached.proofread_labels.items[0].origin == detached.labels.items[0]);
        try expectText("other", detached.labels.items[0].text);

        detached.clearLayer(false);
        try expectEqual(0, detached.labels.items.len);
        try expectEqual(1, detached.proofread_labels.items.len);
        try expect(detached.proofread_labels.items[0] == added);
        break :label retained;
    };
    defer removed.release();
    try expectText("source", removed.text);
    try expectText("source", removed.origin.?.text);
    try model.replace(testing.allocator, &removed.text, "revised");
    try expectText("source", removed.origin.?.text);
}

//----------------------------------------------------------------------------------------------------------------------
test "clearing proofs drops added nodes and preserves derived labels for category remapping" {
    const project = try model.Project.createDefault(testing.allocator);
    defer project.release();
    try project.addCategory("third");
    const page = try project.addPage("a");
    const first = try page.addLabel(false, 0, 0, 1, "first");
    const second = try page.addLabel(false, 0, 1, 2, "second");
    try project.enableProofreading();
    const added = (try page.addLabel(true, 0, 0, 2, "new")).retain();
    defer added.release();
    _ = try page.addLabel(true, 0, 0, 2, "another");
    const before = page.proofread_labels.items;
    std.mem.swap(*model.Label, &before[0], &before[2]);

    page.clearLayer(true);
    const proofs = page.proofread_labels.items;
    try expectEqual(2, proofs.len);
    try expect(proofs[0].origin == second and proofs[1].origin == first);
    try expect(proofs[0].deleted and proofs[1].deleted);
    try expect(!added.deleted and added.origin == null);
    try expectText("new", added.text);

    project.remapCategories(1);
    try expectEqual(0, first.category_index);
    try expectEqual(0, proofs[1].category_index);
    try expectEqual(1, second.category_index);
    try expectEqual(1, proofs[0].category_index);
    project.remapCategories(null);
    try expectEqual(0, second.category_index);
    try expectEqual(0, proofs[0].category_index);
    try expectEqual(2, added.category_index);
}
