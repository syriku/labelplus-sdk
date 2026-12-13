const std = @import("std");

//----------------------------------------------------------------------------------------------------------------------
const Allocator = std.mem.Allocator;
const Labels = std.ArrayList(*Label);

//======================================================================================================================
// Shared storage. Lists, origins and live COM handles each own one reference.
//======================================================================================================================
const RefCount = struct {
    count: std.atomic.Value(usize) = .init(1),

    fn retain(self: *RefCount) void {
        const previous = self.count.fetchAdd(1, .monotonic);
        std.debug.assert(previous > 0 and previous < std.math.maxInt(usize));
    }

    fn release(self: *RefCount) bool {
        const previous = self.count.fetchSub(1, .acq_rel);
        std.debug.assert(previous > 0);
        return previous == 1;
    }
};

//----------------------------------------------------------------------------------------------------------------------
pub fn replace(allocator: Allocator, dest: *[]const u8, text: []const u8) !void {
    const copy = try allocator.dupe(u8, text);
    allocator.free(dest.*);
    dest.* = copy;
}

//----------------------------------------------------------------------------------------------------------------------
pub fn clearNodes(list: anytype) void {
    for (list.items) |item| item.release();
    list.clearRetainingCapacity();
}

//----------------------------------------------------------------------------------------------------------------------
fn freeLabels(allocator: Allocator, labels: *Labels) void {
    clearNodes(labels);
    labels.deinit(allocator);
}

//======================================================================================================================
// Labels and their optional link to the original translation
//======================================================================================================================
pub const Label = struct {
    allocator: Allocator,
    refs: RefCount = .{},
    x: f64,
    y: f64,
    category_index: u32,
    text: []const u8,
    proofread_text: []const u8 = "",
    proofread_confirmed: bool = false,
    deleted: bool = false,
    origin: ?*Label = null,

    pub fn create(allocator: Allocator, x: f64, y: f64, category_index: u32, text: []const u8) !*Label {
        const label = try allocator.create(Label);
        errdefer allocator.destroy(label);
        label.* = .{
            .allocator = allocator,
            .x = x,
            .y = y,
            .category_index = category_index,
            .text = try allocator.dupe(u8, text),
        };
        return label;
    }

    pub fn retain(self: *Label) *Label {
        self.refs.retain();
        return self;
    }

    pub fn release(self: *Label) void {
        if (!self.refs.release()) return;
        if (self.origin) |origin| origin.release();
        self.allocator.free(self.text);
        self.allocator.free(self.proofread_text);
        self.allocator.destroy(self);
    }

    pub fn effectiveText(self: *const Label) []const u8 {
        return if (self.proofread_confirmed) self.proofread_text else self.text;
    }
};

//======================================================================================================================
// Pages own independent translation and proofreading lists
//======================================================================================================================
pub const Page = struct {
    allocator: Allocator,
    refs: RefCount = .{},
    name: []const u8,
    labels: Labels = .empty,
    proofread_labels: Labels = .empty,
    proofread_initialized: bool = false,

    pub fn create(allocator: Allocator, name: []const u8) !*Page {
        const page = try allocator.create(Page);
        errdefer allocator.destroy(page);
        page.* = .{ .allocator = allocator, .name = try allocator.dupe(u8, name) };
        return page;
    }

    pub fn retain(self: *Page) *Page {
        self.refs.retain();
        return self;
    }

    pub fn release(self: *Page) void {
        if (!self.refs.release()) return;
        self.allocator.free(self.name);
        freeLabels(self.allocator, &self.labels);
        freeLabels(self.allocator, &self.proofread_labels);
        self.allocator.destroy(self);
    }

    pub fn addLabel(
        self: *Page,
        proofread: bool,
        x: f64,
        y: f64,
        category_index: u32,
        text: []const u8,
    ) !*Label {
        const list = if (proofread) &self.proofread_labels else &self.labels;
        try list.ensureUnusedCapacity(self.allocator, 1);
        const label = try Label.create(self.allocator, x, y, category_index, text);
        list.appendAssumeCapacity(label);
        return label;
    }

    fn copyTranslations(self: *Page) !Labels {
        var copies = try Labels.initCapacity(self.allocator, self.labels.items.len);
        errdefer freeLabels(self.allocator, &copies);
        for (self.labels.items) |src| {
            const copy = try Label.create(self.allocator, src.x, src.y, src.category_index, src.text);
            copy.origin = src.retain();
            copies.appendAssumeCapacity(copy);
        }
        return copies;
    }

    fn installProofreading(self: *Page, labels: Labels) void {
        freeLabels(self.allocator, &self.proofread_labels);
        self.proofread_labels = labels;
        self.proofread_initialized = true;
    }

    pub fn initialize(self: *Page) !void {
        if (!self.proofread_initialized) self.installProofreading(try self.copyTranslations());
    }

    pub fn applyCategoryMap(self: *Page, mapping: []const u32) void {
        if (mapping.len == 0) return;
        for ([_]Labels{ self.labels, self.proofread_labels }) |list| {
            for (list.items) |label| {
                const index = label.category_index;
                if (index < mapping.len) label.category_index = mapping[index];
            }
        }
    }

    pub fn removeTranslation(self: *Page, index: usize) void {
        const removed = self.labels.orderedRemove(index);
        defer removed.release();
        for (self.proofread_labels.items, 0..) |label, i| {
            if (label.origin == removed) {
                self.proofread_labels.orderedRemove(i).release();
                break;
            }
        }
    }

    pub fn clearLayer(self: *Page, proofread: bool) void {
        if (!proofread) clearNodes(&self.labels);
        var kept: usize = 0;
        for (self.proofread_labels.items) |label| {
            if ((label.origin != null) == proofread) {
                if (proofread) label.deleted = true;
                self.proofread_labels.items[kept] = label;
                kept += 1;
            } else label.release();
        }
        self.proofread_labels.items.len = kept;
    }
};

//======================================================================================================================
// All handles from the same project synchronize edits and snapshots on this lock
//======================================================================================================================
pub const Project = struct {
    allocator: Allocator,
    refs: RefCount = .{},
    mutex: std.Io.Mutex = .init,
    lp_version: [2]u32 = .{ 1, 0 },
    name: []const u8 = "",
    categories: std.ArrayList([]const u8) = .empty,
    comment: []const u8 = "",
    pages: std.ArrayList(*Page) = .empty,
    proofread_mode: bool = false,

    pub fn create(allocator: Allocator) !*Project {
        const project = try allocator.create(Project);
        project.* = .{ .allocator = allocator };
        return project;
    }

    pub fn createDefault(allocator: Allocator) !*Project {
        const project = try create(allocator);
        errdefer project.release();
        try project.addCategory("框内");
        try project.addCategory("框外");
        return project;
    }

    pub fn retain(self: *Project) *Project {
        self.refs.retain();
        return self;
    }

    pub fn release(self: *Project) void {
        if (!self.refs.release()) return;
        self.allocator.free(self.name);
        self.allocator.free(self.comment);
        self.clearCategories();
        self.categories.deinit(self.allocator);
        clearNodes(&self.pages);
        self.pages.deinit(self.allocator);
        self.allocator.destroy(self);
    }

    pub fn lock(self: *Project) void {
        self.mutex.lockUncancelable(std.Io.Threaded.global_single_threaded.io());
    }

    pub fn unlock(self: *Project) void {
        self.mutex.unlock(std.Io.Threaded.global_single_threaded.io());
    }

    pub fn addCategory(self: *Project, text: []const u8) !void {
        try self.categories.ensureUnusedCapacity(self.allocator, 1);
        self.categories.appendAssumeCapacity(try self.allocator.dupe(u8, text));
    }

    pub fn clearCategories(self: *Project) void {
        for (self.categories.items) |name| self.allocator.free(name);
        self.categories.clearRetainingCapacity();
    }

    pub fn remapCategories(self: *Project, removed: ?u32) void {
        for (self.pages.items) |page| {
            for ([_]Labels{ page.labels, page.proofread_labels }) |list| {
                for (list.items) |label| {
                    if (removed == null or label.category_index == removed.?) {
                        label.category_index = 0;
                    } else if (label.category_index > removed.?) {
                        label.category_index -= 1;
                    }
                }
            }
        }
    }

    pub fn addPage(self: *Project, name: []const u8) !*Page {
        try self.pages.ensureUnusedCapacity(self.allocator, 1);
        const page = try Page.create(self.allocator, name);
        self.pages.appendAssumeCapacity(page);
        return page;
    }

    pub fn enableProofreading(self: *Project) !void {
        if (self.proofread_mode) return;

        // No page becomes visible in the new mode until every copy has succeeded.
        const pending = try self.allocator.alloc(Labels, self.pages.items.len);
        defer self.allocator.free(pending);
        var ready: usize = 0;
        errdefer for (pending[0..ready]) |*list| freeLabels(self.allocator, list);
        for (self.pages.items, pending) |page, *list| {
            list.* = if (page.proofread_initialized) .empty else try page.copyTranslations();
            ready += 1;
        }
        for (self.pages.items, pending) |page, list| {
            if (!page.proofread_initialized) page.installProofreading(list);
        }
        self.proofread_mode = true;
    }
};
